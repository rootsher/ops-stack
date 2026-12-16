#!/usr/bin/env python3
"""Checks a fake-server state dump against specs/9-app-template (FR-007, FR-011, data-model.md) and
specs/4-postgres-backups (FR-014, FR-017, contracts/database-setup.md).
usage: verify.py check STATE APP IP [once]   -> prints one line per problem
       verify.py summary STATE APP           -> canonical state without ids and secrets (to compare runs)
`once` also checks the write log of a single clean run: each resource created exactly once, in a safe order."""
import base64, json, re, subprocess, sys
from urllib.parse import urlparse

cmd, path, app = sys.argv[1:4]
S = json.load(open(path))
name = f"app-{app}"
domain = f"{app}-app.example.com"
repo = f"example-owner/{name}"
bad = []
HOST = "/opt/app-backup/mount"
CONF = ["listen_addresses = '*'", "archive_mode = on", "archive_timeout = 60", """archive_command = '/opt/app-backup/archive-wal "%p"'""", "shared_preload_libraries = 'pg_stat_statements'"]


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
    ok(r.get("template_repository", {}).get("full_name") == "example-owner/app-template", "repository not from the template")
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
    ok(ap.get("git_branch") == "main", "branch")
    # Docker Compose (specs/11-app-services): one file in the repository, the address on the service web, port 3000
    ok(ap.get("build_pack") == "dockercompose" and ap.get("docker_compose_location") == "/docker-compose.yml",
       f"build pack {ap.get('build_pack')} or compose file {ap.get('docker_compose_location')}")
    doms = json.loads(ap.get("docker_compose_domains") or "{}")
    ok(list(doms) == ["web"] and doms["web"].get("domain") == f"https://{domain}", f"compose addresses {doms}")
    ok(ap.get("_domain_port_overrides") == {f"https://{domain}": 3000}, f"the port of web is not 3000: {ap.get('_domain_port_overrides')}")
    ok((ap.get("_settings") or {}).get("connect_to_docker_network") is True, "the services are not connected to the network of the database")
    ok(ap.get("fqdn") in (None, f"https://{domain}"), f"top-level address {ap.get('fqdn')}")  # a switched app keeps its old one, which Coolify ignores
    ok(ap.get("private_key_uuid") == k.get("uuid"), "app does not use its deploy key")
    ok(bool(ap.get("_docker_compose_raw")), "Coolify never read the compose file (no deployment after the switch)")
    ok(db.get("is_public") is False, "database is public")
    ok(db.get("started_at") and "running" in db.get("status", ""), "database not running")
    pw = db.get("postgres_password", "")
    ok(len(pw) >= 24 and pw == db.get("pw_effective"), "superuser password is short or changed after the first start")
    ok(db.get("postgres_user") == "postgres" and db.get("postgres_db") == "app", f"database user/name {db.get('postgres_user')}/{db.get('postgres_db')}")
    ok(sorted(db.get("postgres_conf", "").split("\n")) == sorted(CONF + [""]) or sorted(db.get("postgres_conf", "").split("\n")) == sorted(CONF),
       f"postgres_conf is not the contract's: {db.get('postgres_conf')!r}")
    # storages: the data volume Coolify makes, plus exactly the two of the contract
    stor = S["dbstor"].get(db.get("uuid"), {"persistent": [], "file": []})
    ok(len(stor["persistent"]) == 1, f"persistent storages: {len(stor['persistent'])}, expected only Coolify's data volume")
    files = sorted((f["mount_path"], f["fs_path"], f["is_directory"], f["is_host_file"], f.get("content")) for f in stor["file"])
    ok(files == [("/docker-entrypoint-initdb.d/10-app-role.sh", HOST + "/init-app-role.sh", False, True, None),
                 ("/opt/app-backup", HOST, True, False, None)], f"database file storages: {files}")
    # variables: only APP_DB_PASSWORD on the database; the app role's password is not the superuser's (FR-017)
    denv = S["dbenvs"].get(db.get("uuid"), [])
    ok([e["key"] for e in denv] == ["APP_DB_PASSWORD"], f"database variables: {[e['key'] for e in denv]}")
    apw = (denv[0].get("value") if denv else None) or ""
    ok(len(apw) >= 24 and re.fullmatch(r"[A-Za-z0-9._~-]+", apw) is not None, "APP_DB_PASSWORD is short or not safe in a URL")
    ok(apw != pw, "the app role has the superuser's password")
    aenvs = S["envs"].get(ap.get("uuid"), [])
    ok(pw and not any(pw in str(e.get("value")) for e in aenvs + denv), "the superuser password is in a variable")
    ok(sorted(e["key"] for e in aenvs) == ["DATABASE_URL"], f"application variables: {[e['key'] for e in aenvs]}")
    e = one([e for e in aenvs if e["key"] == "DATABASE_URL"], "DATABASE_URL")
    ok(e.get("value") == f"postgres://app:{apw}@{db.get('uuid')}:5432/app", "DATABASE_URL is not postgres://app:<APP_DB_PASSWORD>@<database uuid>:5432/app")
    ok(e.get("is_runtime") is True and e.get("is_buildtime") is False, "DATABASE_URL is not runtime-only")
    # everything was in place when the database first started (the init script runs only then)
    meta = S["dbmeta"].get(db.get("uuid"), {})
    ok(bool(meta), "the database never started")
    ok(meta.get("backup_mount") is not None and meta.get("init_script") is not None, "backup directory or init script not mounted at the first start")
    ok(meta.get("app_role_password") == apw and apw, "the password the app role got at the first start differs from APP_DB_PASSWORD")
    ok(sorted((meta.get("conf") or "").split("\n")) == sorted(db.get("postgres_conf", "").split("\n")) and meta.get("conf"), "postgres_conf changed after the first start")
    ok((meta.get("user"), meta.get("db")) == ("postgres", "app"), "database user/name changed after the first start")
    # the tool never sets the superuser password, and no secret travels in a URL or a query
    for x in S["log"]:
        if x["write"] and isinstance(x["body"], dict) and "postgres_password" in x["body"]:
            ok(False, f"{x['method']} {x['path']} sent postgres_password")
        ok(not (apw and apw in x["path"]) and not (pw and pw in x["path"]), "a password is in a request path")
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
        for what, svc, mth, rx in (("repo", "gh", "POST", "repos/example-owner/app-template/generate"), ("dns", "cf", "POST", "/zones/zone1/dns_records"),
                                   ("project", "coolify", "POST", "/projects"), ("key", "coolify", "POST", "/security/keys"),
                                   ("github key", "gh", "POST", f"repos/{repo}/keys"), ("app", "coolify", "POST", "/applications/private-deploy-key"),
                                   ("db", "coolify", "POST", "/databases/postgresql"), ("env", "coolify", "POST", r"/applications/[\w-]+/envs"),
                                   ("db start", "coolify", "POST", "/deploy#db"), ("hook", "gh", "POST", f"repos/{repo}/hooks"),
                                   ("deploy", "coolify", "POST", "/deploy")):
            ok(len(idx(svc, mth, rx)) == 1, f"{what} written {len(idx(svc, mth, rx))} times")
        env_i, start_i = idx("coolify", "POST", r"/applications/[\w-]+/envs"), idx("coolify", "POST", "/deploy#db")
        stor_i, denv_i = idx("coolify", "POST", r"/databases/[\w-]+/storages"), idx("coolify", "POST", r"/databases/[\w-]+/envs")
        ok(len(stor_i) == 2, f"database storages written {len(stor_i)} times, expected 2")
        ok(len(denv_i) == 1, f"database variable written {len(denv_i)} times, expected 1")
        ok(not idx("coolify", "PATCH", r"/databases/[\w-]+(/.*)?") and not idx("coolify", "DELETE", ".*"), "a clean run changed or deleted something it had written")
        ok(env_i and start_i and stor_i and denv_i and max(env_i + stor_i + denv_i) < min(start_i),
           "DATABASE_URL, APP_DB_PASSWORD and the storages must be stored before the database starts")
        db_i = idx("coolify", "POST", "/databases/postgresql")
        ok(db_i and stor_i and denv_i and max(db_i) < min(stor_i + denv_i), "storages and variable must be written after the database is created")
        ok(any(x["svc"] == "coolify" and x["path"] == "/databases/postgresql" and x["body"].get("postgres_conf")
               and base64.b64decode(x["body"]["postgres_conf"]).decode().split("\n")[0] == CONF[0] for x in L),
           "postgres_conf was not written base64 encoded with the database")
        sec_i = [i for i in idx("coolify", "PATCH", r"/applications/[\w-]+") if "manual_webhook_secret_github" in (L[i]["body"] or {})]
        hook_i = idx("gh", "POST", f"repos/{repo}/hooks")
        ok(sec_i and hook_i and min(sec_i) < min(hook_i), "webhook secret must be set in Coolify before the GitHub hook")
        ok(L and L[-1]["path"] == "/deploy", "the deployment must be the last write")
        ok(all(not x["path"].startswith("repos/") or x["path"].startswith(f"repos/{repo}/") or x["path"] == "repos/example-owner/app-template/generate"
               for x in L), "write to another repository")


def summary():
    r, rec, pr, key, a, d = facts()
    ap, db = (a or [{}])[0], (d or [{}])[0]
    sec = ("manual_webhook_secret_github", "uuid", "project_uuid", "server_uuid", "private_key_uuid", "polls")
    out = {"repos": sorted(k for k in S["repos"] if k != "example-owner/app-template"),
           "records": sorted((x["type"], x["name"], x["content"], x["proxied"], x.get("comment")) for x in S["records"]),
           "projects": sorted(x["name"] for x in S["projects"]), "keys": sorted(x["name"] for x in S["keys"]),
           "apps": [{k: v for k, v in x.items() if k not in sec} for x in S["apps"]],
           "dbs": [{k: v for k, v in x.items() if k not in sec + ("postgres_password", "pw_effective")} for x in S["dbs"]],
           "db_files": sorted((f["mount_path"], f["fs_path"], f["is_directory"], f["is_host_file"]) for l in S["dbstor"].values() for f in l["file"]),
           "db_volumes": sorted(f["mount_path"] for l in S["dbstor"].values() for f in l["persistent"]),
           "db_envs": sorted(e["key"] for l in S["dbenvs"].values() for e in l),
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
