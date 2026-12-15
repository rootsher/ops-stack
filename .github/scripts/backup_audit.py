#!/usr/bin/env python3
# /// script
# requires-python = ">=3.12"
# dependencies = ["b2sdk==2.13.6"]
# ///
"""Backup audit: checks every app backup bucket from outside, away from the VPS and from the `ops-stack` machine.

The VPS key can hide or overwrite files (never delete them), and B2 deletes hidden files 14 days later. Nothing on a
compromised VPS can be trusted to report that, so this runs on GitHub Actions with a list-only key and fails when:
  - a file was hidden earlier than the bucket's lifecycle rules would hide it,
  - a file was overwritten with different content (a new version of another size),
  - a file sits outside pitr/ and ltr/,
  - the lifecycle rules differ from terraform/modules/app-backup/main.tf,
  - the newest base backup or dump is too old (the VPS stopped backing up, or lies about it),
  - there is no app bucket at all.
Usage: B2_AUDIT_KEY_ID=... B2_AUDIT_KEY=... B2_BUCKET_PREFIX=... uv run .github/scripts/backup_audit.py
On GitHub Actions (public logs) buckets are shown by a short hash, never by name; run it locally to see names.
"""
from __future__ import annotations

import hashlib
import os
import re
import sys
import time
from dataclasses import dataclass

# Same values as terraform/modules/app-backup/main.tf.
VISIBLE_DAYS = {"pitr/": 16, "ltr/": 365}
HIDDEN_TO_DELETE_DAYS = 14
# Same thresholds as `app-backup status` (contracts/app-backup-cli.md).
MAX_BASE_AGE_H = 26
MAX_DUMP_AGE_H = 192
DAY = 86400

BASE_RE = re.compile(r"^pitr/\d+/basebackups_005/base_[0-9A-F]{24}_backup_stop_sentinel\.json$")
DUMP_RE = re.compile(r"^ltr/\d+/\d{4}-\d{2}-\d{2}T\d{6}Z\.dump(\.[a-z0-9]+)?$")


@dataclass(frozen=True)
class Version:
    name: str
    action: str  # upload, hide, start, folder
    ts: float  # seconds since the epoch
    size: int


def clean(s: str) -> str:
    """Names come from a bucket an attacker could write to: only plain characters reach the log."""
    return re.sub(r"[^0-9A-Za-z_./:+-]", "?", s)[:200]


def check_rules(rules: list[dict]) -> list[str]:
    want = {(p, d, HIDDEN_TO_DELETE_DAYS) for p, d in VISIBLE_DAYS.items()}
    got = {(r.get("fileNamePrefix"), r.get("daysFromUploadingToHiding"), r.get("daysFromHidingToDeleting")) for r in rules}
    if got != want:
        return [f"lifecycle rules changed: {sorted(map(str, got))}, expected {sorted(map(str, want))}"]
    return []


def audit_bucket(rules: list[dict], versions: list[Version], now: float) -> tuple[list[str], dict]:
    problems = check_rules(rules)
    by_name: dict[str, list[Version]] = {}
    for v in versions:
        if v.action in ("upload", "hide"):
            by_name.setdefault(v.name, []).append(v)

    newest_base = newest_dump = None
    for name, vs in by_name.items():
        vs.sort(key=lambda v: v.ts)  # oldest first
        prefix = next((p for p in VISIBLE_DAYS if name.startswith(p)), None)
        if prefix is None:
            problems.append(f"file outside pitr/ and ltr/: {clean(name)}")
            continue
        uploads = [v for v in vs if v.action == "upload"]
        if len({v.size for v in uploads}) > 1:
            problems.append(f"overwritten with different content ({len(uploads)} versions): {clean(name)}")
        for i, v in enumerate(vs):
            if v.action != "hide":
                continue
            before = [u for u in vs[:i] if u.action == "upload"]
            if not before:
                problems.append(f"hide marker without a file: {clean(name)}")
            elif v.ts - before[-1].ts < VISIBLE_DAYS[prefix] * DAY - 3600:
                days = (v.ts - before[-1].ts) / DAY
                problems.append(f"hidden after {days:.1f} days, rules hide after {VISIBLE_DAYS[prefix]}: {clean(name)}")
        last = vs[-1]
        if last.action != "upload":
            continue
        if BASE_RE.match(name) and (newest_base is None or last.ts > newest_base):
            newest_base = last.ts
        if DUMP_RE.match(name) and (newest_dump is None or last.ts > newest_dump):
            newest_dump = last.ts

    ages = {}
    for what, ts, limit in (("base", newest_base, MAX_BASE_AGE_H), ("dump", newest_dump, MAX_DUMP_AGE_H)):
        if ts is None:
            problems.append(f"no {what} backup")
            ages[what] = None
            continue
        ages[what] = (now - ts) / 3600
        if ages[what] > limit:
            problems.append(f"newest {what} backup is {ages[what]:.0f} h old (limit {limit} h)")
    return problems, ages


def label(bucket: str) -> str:
    if os.environ.get("GITHUB_ACTIONS") == "true":
        return "bucket " + hashlib.sha256(bucket.encode()).hexdigest()[:8]
    return bucket


def main() -> int:
    from b2sdk.v2 import B2Api, InMemoryAccountInfo

    prefix = os.environ["B2_BUCKET_PREFIX"] + "-app-"

    api = B2Api(InMemoryAccountInfo())
    api.authorize_account("production", os.environ["B2_AUDIT_KEY_ID"], os.environ["B2_AUDIT_KEY"])
    buckets = [b for b in api.list_buckets() if b.name.startswith(prefix)]
    now = time.time()
    report, failed = [], False
    if not buckets:
        report.append("FAIL no app bucket with the configured prefix")
        failed = True
    for b in sorted(buckets, key=lambda b: b.name):
        versions = [
            Version(fv.file_name, fv.action, fv.upload_timestamp / 1000, fv.size or 0)
            for fv, _ in b.ls(recursive=True, latest_only=False)
        ]
        problems, ages = audit_bucket(b.lifecycle_rules or [], versions, now)
        age = ", ".join(f"{k} {'none' if v is None else f'{v:.0f} h'}" for k, v in ages.items())
        if problems:
            failed = True
            report.append(f"FAIL {label(b.name)} ({len(versions)} versions; newest {age})")
            report += [f"  - {p}" for p in problems[:50]]
            if len(problems) > 50:
                report.append(f"  - ... and {len(problems) - 50} more")
        else:
            report.append(f"ok   {label(b.name)} ({len(versions)} versions; newest {age})")
    text = "\n".join(report)
    print(text)
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a") as f:
            f.write("## Backup audit\n\n```text\n" + text + "\n```\n")
    if failed:
        print("::error::backup audit failed: see the report above. Hidden files can be recovered for "
              f"{HIDDEN_TO_DELETE_DAYS} days (SETUP.md, 'Compromised VPS').")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
