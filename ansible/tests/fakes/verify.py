#!/usr/bin/env python3
"""Checks a fake-server state dump against specs/9-app-template (FR-007, FR-011, data-model.md).
usage: verify.py check STATE APP IP [once]   -> prints one line per problem
       verify.py summary STATE APP           -> canonical state without ids and secrets (to compare runs)
`once` also checks the write log of a single clean run: each resource created exactly once, in a safe order."""
import json, re, subprocess, sys
from urllib.parse import urlparse

cmd, path, app = sys.argv[1:4]
S = json.load(open(path))
name = f"app-{app}"
domain = f"{app}-app.example.com"
repo = f"rootsher/{name}"
bad = []


def ok(cond, msg):
    if not cond:
        bad.append(msg)


def one(lst, what, **kw):
    m = [x for x in lst if all(x.get(k) == v for k, v in kw.items())]
    ok(len(m) == 1, f"{what}: {len(m)} found, expected 1")
    return m[0] if m else {}


def facts():
    r = S["repos"].get(repo, {})
    rec = [x for x in S["records"] if x["name"] == domain]
    pr = [x for x in S["projects"] if x["name"] == name]
    key = [x for x in S["keys"] if x["name"] == name + "-deploy"]
    a = [x for x in S["apps"] if x["name"] == name]
    d = [x for x in S["dbs"] if x["name"] == name + "-db"]
    return r, rec, pr, key, a, d


def check(ip, once):
    r, rec, pr, key, a, d = facts()
    ok(r.get("private") is True, "repository is not private")
    ok(r.get("template_repository", {}).get("full_name") == "rootsher/app-template", "repository not from the template")
    rc = one(rec, "dns record")
    ok(rc.get("type") == "A" and rc.get("content") == ip and rc.get("proxied") is True, f"dns record wrong: {rc}")
    ok(rc.get("comment") == "managed by ops-stack", "dns record comment")
    p = one(pr, "project")
    k = one(key, "deploy key")
    ok("PRIVATE KEY" in k.get("private_key", ""), "deploy key has no private key")
    ap = one(a, "application")
    db = one(d, "database")
    sv = next((s["uuid"] for s in S["servers"] if s["name"] == app), None)
    ok(ap.get("project_uuid") == p.get("uuid") and db.get("project_uuid") == p.get("uuid"), "resources are not in the project")
    ok(ap.get("server_uuid") == sv and db.get("server_uuid") == sv, "resources are not on the app's server")
    ok(ap.get("git_repository") in (f"git@github.com:{repo}.git", f"git@github.com:{repo}"), f"git_repository {ap.get('git_repository')}")
    ok(ap.get("git_branch") == "main" and str(ap.get("ports_exposes")) == "3000", "branch or port")
    ok(ap.get("fqdn") == f"https://{domain}", f"fqdn {ap.get('fqdn')}")
    ok(ap.get("private_key_uuid") == k.get("uuid"), "app does not use its deploy key")
    ok(ap.get("health_check_path") == "/api/health" and ap.get("build_pack") == "dockerfile", "health path or build pack")
    ok(db.get("is_public") is False, "database is public")
    ok(db.get("started_at") and "running" in db.get("status", ""), "database not running")
    pw = db.get("postgres_password", "")
    ok(len(pw) >= 24 and pw == db.get("pw_effective"), "database password is short or changed after the first start")
    envs = [e for e in S["envs"].get(ap.get("uuid"), []) if e["key"] == "DATABASE_URL"]
    e = one(envs, "DATABASE_URL")
    m = re.fullmatch(r"postgres(?:ql)?://([^:]+):([^@]+)@([^/:]+):5432/(.+)", e.get("value", ""))
    ok(bool(m) and m.group(1) == db.get("postgres_user") and m.group(4) == db.get("postgres_db"), "DATABASE_URL user/database")
    ok(bool(m) and m.group(2) == pw, "DATABASE_URL password differs from the database password")
    ok(e.get("is_runtime") is True and e.get("is_buildtime") is False, "DATABASE_URL is not runtime-only")
    ks = S["gh_keys"].get(repo, [])
    kk = one(ks, "github deploy key")
    ok(kk.get("read_only") is True, "github deploy key is not read-only")
    ok(" ".join(kk.get("key", "").split()[:2]) == " ".join(k.get("public_key", "").split()[:2]), "github key is not the coolify key")
    hk = [h for h in S["hooks"].get(repo, []) if urlparse(h["config"].get("url", "")).hostname == "hooks.example.com"]
    h = one(hk, "webhook")
    ok(h.get("events") == ["push"] and h.get("active") is True, f"webhook events/active {h.get('events')} {h.get('active')}")
    ok(h.get("config", {}).get("content_type") == "json", "webhook is not JSON")
    ok(urlparse(h.get("config", {}).get("url", "")).scheme == "https", "webhook url is not https")
    sec = h.get("config", {}).get("secret", "")
    ok(len(sec) >= 24 and sec == ap.get("manual_webhook_secret_github"), "webhook secret differs between GitHub and Coolify")
    ok(any(x["application_uuid"] == ap.get("uuid") and x["status"] == "finished" for x in S["deps"]), "no finished deployment")
    if once:
        L = [x for x in S["log"] if x["write"]]
        for x in L:  # /deploy starts applications and databases: tell them apart
            if x["path"] == "/deploy" and (x["body"] or {}).get("uuid") == db.get("uuid"):
                x["path"] = "/deploy#db"
        def idx(svc, method, rx):
            return [i for i, x in enumerate(L) if x["svc"] == svc and x["method"] == method and re.fullmatch(rx, x["path"])]
        for what, svc, mth, rx in (("repo", "gh", "POST", "repos/rootsher/app-template/generate"), ("dns", "cf", "POST", "/zones/zone1/dns_records"),
                                   ("project", "coolify", "POST", "/projects"), ("key", "coolify", "POST", "/security/keys"),
                                   ("github key", "gh", "POST", f"repos/{repo}/keys"), ("app", "coolify", "POST", "/applications/private-deploy-key"),
                                   ("db", "coolify", "POST", "/databases/postgresql"), ("env", "coolify", "POST", r"/applications/[\w-]+/envs"),
                                   ("db start", "coolify", "POST", "/deploy#db"), ("hook", "gh", "POST", f"repos/{repo}/hooks"),
                                   ("deploy", "coolify", "POST", "/deploy")):
            ok(len(idx(svc, mth, rx)) == 1, f"{what} written {len(idx(svc, mth, rx))} times")
        env_i, start_i = idx("coolify", "POST", r"/applications/[\w-]+/envs"), idx("coolify", "POST", "/deploy#db")
        pw_i = idx("coolify", "PATCH", r"/databases/[\w-]+")
        ok(env_i and start_i and pw_i and max(env_i + pw_i) < min(start_i), "DATABASE_URL and password must be stored before the database starts")
        sec_i = [i for i in idx("coolify", "PATCH", r"/applications/[\w-]+") if "manual_webhook_secret_github" in (L[i]["body"] or {})]
        hook_i = idx("gh", "POST", f"repos/{repo}/hooks")
        ok(sec_i and hook_i and min(sec_i) < min(hook_i), "webhook secret must be set in Coolify before the GitHub hook")
        ok(L and L[-1]["path"] == "/deploy", "the deployment must be the last write")
        ok(all(not x["path"].startswith("repos/") or x["path"].startswith(f"repos/{repo}/") or x["path"] == "repos/rootsher/app-template/generate"
               for x in L), "write to another repository")


def summary():
    r, rec, pr, key, a, d = facts()
    ap, db = (a or [{}])[0], (d or [{}])[0]
    sec = ("manual_webhook_secret_github", "uuid", "project_uuid", "server_uuid", "private_key_uuid", "polls")
    out = {"repos": sorted(k for k in S["repos"] if k != "rootsher/app-template"),
           "records": sorted((x["type"], x["name"], x["content"], x["proxied"], x.get("comment")) for x in S["records"]),
           "projects": sorted(x["name"] for x in S["projects"]), "keys": sorted(x["name"] for x in S["keys"]),
           "apps": [{k: v for k, v in x.items() if k not in sec} for x in S["apps"]],
           "dbs": [{k: v for k, v in x.items() if k not in sec + ("postgres_password", "pw_effective")} for x in S["dbs"]],
           "env_flags": sorted((e["key"], e["is_runtime"], e["is_buildtime"]) for l in S["envs"].values() for e in l),
           "gh_keys": {k: [(x["title"], x["read_only"]) for x in v] for k, v in S["gh_keys"].items()},
           "hooks": {k: [(h["events"], h["active"], h["config"]["url"]) for h in v] for k, v in S["hooks"].items()},
           "deps": sorted(x["status"] for x in S["deps"])}
    print(json.dumps(out, sort_keys=True))


if cmd == "check":
    check(sys.argv[4], len(sys.argv) > 5)
    if bad:
        print("\n".join(bad))
else:
    summary()
