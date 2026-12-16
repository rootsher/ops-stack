#!/usr/bin/env python3
"""Offline fakes for tests/new-app.sh: Coolify 4.7 API, Cloudflare DNS API, GitHub (behind the `gh`
shim) and the app's ready URL, in one loopback server so there is one state and one write counter.

Shapes follow Coolify 4.7.10 (app/Http/Controllers/Api): the token has only read, write, deploy,
so secrets are never returned (webhook secrets, database passwords, private keys, env values), and
unknown request fields are rejected with 422 like Coolify does (field lists in coolify-fields.json).
Test-only endpoints: /__state /__ctl /__seed /__reset.
usage: server.py PORT_FILE COOLIFY_TOKEN CLOUDFLARE_TOKEN TMPDIR
"""
import base64, json, os, re, secrets, string, subprocess, sys, threading, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

PORT_FILE, CTOK, FTOK, TMPD = sys.argv[1:5]
FIELDS = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "coolify-fields.json")))
LOCK = threading.RLock()
PW_BAD = re.compile(r"[`$;|&<>\\'\"\s\x00-\x1f]")


def uid():
    return uuid.uuid4().hex[:16]


CLOCK = [0]


def ts():  # Laravel's timestamp format; strictly increasing, so order is what Coolify's created_at would show
    CLOCK[0] += 1
    return f"2026-10-08T10:{CLOCK[0] // 60 % 60:02d}:{CLOCK[0] % 60:02d}.000000Z" if CLOCK[0] < 3600 else f"2026-10-08T11:00:00.{CLOCK[0]:06d}Z"


TEMPLATE_COMPOSE = """services:
  web:
    build: .
    healthcheck:
      test: ["CMD", "wget", "-q", "-O", "/dev/null", "http://127.0.0.1:3000/api/health"]
  worker:
    build: .
    command: node worker.js
"""


def fresh():
    srv = lambda n, ip: {"name": n, "uuid": "srv-" + n, "ip": ip, "reachable": True, "usable": True}
    return {
        "ctl": {"fail_at": 0, "mode": "before", "coolify_reject": 0, "cf_reject": 0, "gh_auth": True, "gh_template": True,
                "gh_template_visible": True, "deploy_result": "finished", "db_healthy": True, "ready": 200, "zone": True},
        "writes": 0, "log": [], "argv": [], "ready_hits": 0,
        "servers": [srv("alpha", "192.0.2.10"), srv("beta", "192.0.2.11")],
        "records": [], "repos": {"example-owner/app-template": {"full_name": "example-owner/app-template", "is_template": True,
                                                             "private": False, "default_branch": "main",
                                                             "_files": {"docker-compose.yml": TEMPLATE_COMPOSE}}},
        "redirects": {}, "gh_keys": {}, "hooks": {},
        "projects": [], "keys": [], "apps": [], "dbs": [], "envs": {}, "deps": [],
        "dbstor": {}, "dbenvs": {}, "dbmeta": {},  # per database uuid: storages, env variables, what the first start saw
    }


S = fresh()


class Err(Exception):
    def __init__(self, code, body):
        self.code, self.body = code, body


def need_fields(body, allowed, required=()):
    if not isinstance(body, dict):
        raise Err(422, {"message": "Validation failed.", "errors": {"body": "invalid"}})
    errs = {f: "This field is not allowed." for f in body if f not in allowed}
    errs.update({f: "The field is required." for f in required if body.get(f) in (None, "")})
    if errs:
        raise Err(422, {"message": "Validation failed.", "errors": errs})


def want_types(body, ints=(), bools=(), strs=()):
    errs = {}
    for f in ints:
        if f in body and (isinstance(body[f], bool) or not isinstance(body[f], int)):
            errs[f] = "must be an integer"
    for f in bools:
        if f in body and not isinstance(body[f], bool):
            errs[f] = "must be true or false"
    for f in strs:
        if f in body and not isinstance(body[f], str):
            errs[f] = "must be a string"
    if errs:
        raise Err(422, {"message": "Validation failed.", "errors": errs})


def pub(o, hide=()):
    return {k: v for k, v in o.items() if k not in hide and not k.startswith("_")}


# ---------------------------------------------------------------- Coolify
APP_HIDE = ("manual_webhook_secret_github", "private_key_id")
DB_HIDE = ("postgres_password", "pw_effective", "postgres_conf", "internal_db_url", "external_db_url", "polls")


def find(lst, u, what):
    for x in lst:
        if x["uuid"] == u:
            return x
    raise Err(404, {"message": what + " not found."})


def coolify(m, p, body, query):
    st = S
    if st["ctl"]["coolify_reject"]:
        raise Err(401, {"message": "Unauthenticated."})
    if m == "GET" and p == "/servers":
        return 200, [{"name": s["name"], "uuid": s["uuid"], "ip": s["ip"], "user": "root", "port": 22,
                      "is_reachable": s["reachable"], "is_usable": s["usable"],
                      "settings": {"is_reachable": s["reachable"], "is_usable": s["usable"]}} for s in st["servers"]]
    r = re.fullmatch(r"/servers/([\w-]+)/resources", p)
    if m == "GET" and r:
        find([{"uuid": s["uuid"]} for s in st["servers"]], r.group(1), "Server")
        return 200, [{"uuid": x["uuid"], "name": x["name"], "type": t, "status": x.get("status", "exited")}
                     for t, l in (("application", st["apps"]), ("standalone-postgresql", st["dbs"]))
                     for x in l if x["server_uuid"] == r.group(1)]
    if p == "/projects":
        if m == "GET":
            return 200, [{"uuid": x["uuid"], "name": x["name"], "description": x.get("description")} for x in st["projects"]]
        need_fields(body, FIELDS["project"], ["name"])
        x = {"uuid": uid(), "name": body["name"], "description": body.get("description")}
        st["projects"].append(x)
        return 201, {"uuid": x["uuid"]}
    r = re.fullmatch(r"/projects/([\w-]+)/([\w-]+)", p)
    if m == "GET" and r:
        find(st["projects"], r.group(1), "Project")
        if r.group(2) != "production":
            raise Err(404, {"message": "Environment not found."})
        mine = lambda l: [{"uuid": x["uuid"], "name": x["name"]} for x in l if x["project_uuid"] == r.group(1)]
        return 200, {"name": "production", "applications": mine(st["apps"]), "postgresqls": mine(st["dbs"])}
    if p == "/security/keys":
        if m == "GET":
            return 200, [pub(k, ("private_key",)) for k in st["keys"]]
        need_fields({}, [], [])
        if not isinstance(body, dict) or not isinstance(body.get("private_key"), str) or not body.get("name"):
            raise Err(422, {"message": "Validation failed.", "errors": {"private_key": "required"}})
        if not body["private_key"].startswith("-----BEGIN"):
            raise Err(422, {"message": "Invalid private key."})
        kf = os.path.join(TMPD, "fake-key-" + uid())
        with open(os.open(kf, os.O_WRONLY | os.O_CREAT, 0o600), "w") as f:
            f.write(body["private_key"] if body["private_key"].endswith("\n") else body["private_key"] + "\n")
        try:
            out = subprocess.run(["ssh-keygen", "-y", "-f", kf], capture_output=True, text=True)
        finally:
            os.unlink(kf)
        if out.returncode:
            raise Err(422, {"message": "Invalid private key."})
        x = {"uuid": uid(), "name": body["name"], "description": body.get("description"),
             "public_key": out.stdout.strip() + " " + body["name"], "private_key": body["private_key"]}
        st["keys"].append(x)
        return 201, {"uuid": x["uuid"]}
    r = re.fullmatch(r"/security/keys/([\w-]+)", p)
    if m == "GET" and r:
        return 200, pub(find(st["keys"], r.group(1), "Private Key"), ("private_key",))
    if p == "/applications" and m == "GET":
        return 200, [pub(a, APP_HIDE) for a in st["apps"]]
    if p == "/applications/private-deploy-key" and m == "POST":
        return 201, create_app(body)
    r = re.fullmatch(r"/applications/([\w-]+)", p)
    if m == "PATCH" and r:
        a = find(st["apps"], r.group(1), "Application")
        need_fields(body, FIELDS["app_update"])
        check_app_types(body)
        update_app(a, body)
        return 200, {"uuid": a["uuid"]}
    r = re.fullmatch(r"/applications/([\w-]+)/envs", p)
    if r:
        a = find(st["apps"], r.group(1), "Application")
        envs = st["envs"].setdefault(a["uuid"], [])
        if m == "GET":
            return 200, [pub(e, ("value", "real_value")) for e in envs]
        need_fields(body, FIELDS["app_env"], ["key"])
        want_types(body, bools=["is_preview", "is_literal", "is_multiline", "is_shown_once", "is_runtime", "is_buildtime"],
                   strs=["key", "value"])
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_.-]*", body["key"]):
            raise Err(422, {"message": "Validation failed.", "errors": {"key": "invalid"}})
        if m == "PATCH":  # 201 and 404 as in ApplicationsController::update_env_by_uuid
            e = next((e for e in envs if e["key"] == body["key"] and e.get("is_preview", False) == body.get("is_preview", False)), None)
            if not e:
                raise Err(404, {"message": "Environment variable not found."})
            e.update({k: v for k, v in body.items() if k not in ("key", "is_preview")})
            return 201, pub(e, ("value", "real_value"))
        if m != "POST":
            raise Err(404, {"message": "Not found."})
        if any(e["key"] == body["key"] and e.get("is_preview", False) == body.get("is_preview", False) for e in envs):
            raise Err(409, {"message": "Environment variable already exists. Use PATCH request to update it."})
        e = dict(body, uuid=uid())
        e.setdefault("is_runtime", True)
        e.setdefault("is_buildtime", True)
        envs.append(e)
        return 201, {"uuid": e["uuid"]}
    r = re.fullmatch(r"/applications/([\w-]+)/envs/([\w-]+)", p)
    if m == "DELETE" and r:
        envs = st["envs"].get(find(st["apps"], r.group(1), "Application")["uuid"], [])
        e = find(envs, r.group(2), "Environment variable")
        envs.remove(e)
        return 200, {"message": "Environment variable deleted."}
    r = re.fullmatch(r"/databases/([\w-]+)/(storages|envs)(?:/([\w-]+))?", p)
    if r:
        return db_sub(m, find(st["dbs"], r.group(1), "Database"), r.group(2), r.group(3), body)
    if p == "/databases" and m == "GET":
        return 200, [pub(d, DB_HIDE) for d in st["dbs"]]
    if p == "/databases/postgresql" and m == "POST":
        return 201, create_db(body)
    r = re.fullmatch(r"/databases/([\w-]+)", p)
    if r:
        d = find(st["dbs"], r.group(1), "Database")
        if m == "GET":
            if d.get("polls", 0) == 0 and "starting" in d["status"]:
                d["polls"] = 1
                d["status"] = "running:healthy" if st["ctl"]["db_healthy"] else "running:unhealthy"
            return 200, pub(d, DB_HIDE)
        need_fields(body, FIELDS["pg_update"])
        want_types(body, bools=["is_public", "instant_deploy"])
        pw_check(body)
        id_check(body)
        d.update(body, **({"postgres_conf": conf_decode(body["postgres_conf"])} if "postgres_conf" in body else {}))
        return 200, {"message": "Database updated."}
    r = re.fullmatch(r"/databases/([\w-]+)/start", p)
    if m == "POST" and r:
        start_db(find(st["dbs"], r.group(1), "Database"))  # the real /start leaves started_at null
        return 200, {"message": "Database starting."}
    if p == "/deploy" and m == "POST":
        db = next((x for x in st["dbs"] if isinstance(body, dict) and x["uuid"] == body.get("uuid")), None)
        if db:
            start_db(db)
            db["started_at"] = db.get("started_at") or "2026-10-08T10:00:00Z"
            return 200, {"deployments": [{"message": f"Database {db['name']} started.", "resource_uuid": db["uuid"], "deployment_uuid": None}]}
        a = find(st["apps"], body.get("uuid", ""), "Application") if isinstance(body, dict) else None
        x = {"deployment_uuid": uid(), "application_uuid": a["uuid"], "status": "queued", "polls": 0, "created_at": ts()}
        load_compose(a, x)
        st["deps"].append(x)
        return 200, {"deployments": [{"message": f"Application {a['name']} deployment queued.",
                                      "resource_uuid": a["uuid"], "deployment_uuid": x["deployment_uuid"]}]}
    r = re.fullmatch(r"/deployments/applications/([\w-]+)", p)
    if m == "GET" and r:
        find(st["apps"], r.group(1), "Application")
        l = [pub(d, ("polls",)) for d in reversed(st["deps"]) if d["application_uuid"] == r.group(1)]
        return 200, {"count": len(l), "deployments": l[: int(query.get("take", ["10"])[0])]}
    r = re.fullmatch(r"/deployments/([\w-]+)", p)
    if m == "GET" and r:
        d = find([dict(x, uuid=x["deployment_uuid"]) for x in st["deps"]], r.group(1), "Deployment")
        d = next(x for x in st["deps"] if x["deployment_uuid"] == r.group(1))
        if d["status"] == "queued":
            d["status"] = "in_progress"
        elif d["status"] == "in_progress":
            d["status"] = d.get("_result") or st["ctl"]["deploy_result"]
        return 200, pub(d, ("polls",))
    raise Err(404, {"message": "Not found."})


def start_db(d):
    if d["uuid"] not in S["dbmeta"]:  # only the first start initialises the data directory and runs /docker-entrypoint-initdb.d
        stor = dbstor(d)
        envs = {e["key"]: e.get("value") for e in S["dbenvs"].get(d["uuid"], [])}
        mounts = {f["mount_path"]: f for f in stor["file"]}
        init = mounts.get("/docker-entrypoint-initdb.d/10-app-role.sh")
        S["dbmeta"][d["uuid"]] = {"envs": envs, "conf": d.get("postgres_conf"), "user": d.get("postgres_user"), "db": d.get("postgres_db"),
                                  "mounts": sorted(mounts), "backup_mount": mounts.get("/opt/app-backup"), "init_script": init,
                                  # what init-app-role.sh would have done: the role gets the password the variable had right then
                                  "app_role_password": envs.get("APP_DB_PASSWORD") if init else None}
    d.setdefault("pw_effective", d["postgres_password"])
    d.update(status="starting:unhealthy", polls=0)


def pw_check(body):
    pw = body.get("postgres_password")
    if pw is not None and (not isinstance(pw, str) or not pw or len(pw) > 128 or PW_BAD.search(pw)):
        raise Err(422, {"message": "Validation failed.", "errors": {"postgres_password": "unsafe characters"}})


def id_check(body):  # ValidationPatterns::databaseIdentifierRules
    for f in ("postgres_user", "postgres_db"):
        v = body.get(f)
        if v is not None and (not isinstance(v, str) or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]{0,62}", v)):
            raise Err(422, {"message": "Validation failed.", "errors": {f: "invalid database identifier"}})


def conf_decode(v):  # isBase64Encoded() + UTF-8 check; the stored value is the decoded text
    try:
        raw = base64.b64decode(v, validate=True) if isinstance(v, str) else None
        if raw is None or base64.b64encode(raw).decode() != v:
            raise ValueError
        return raw.decode("utf-8")
    except ValueError:
        raise Err(422, {"message": "Validation failed.", "errors": {"postgres_conf": "The postgres_conf should be base64 encoded."}})


def dbstor(d):  # creating a PostgreSQL database in Coolify also creates its data volume (image postgres:18 -> /var/lib/postgresql)
    return S["dbstor"].setdefault(d["uuid"], {"persistent": [
        {"uuid": uid(), "name": "postgres-data-" + d["uuid"], "mount_path": "/var/lib/postgresql", "host_path": None,
         "resource_type": "App\\Models\\StandalonePostgresql"}], "file": []})


def host_path(p, ctx, directory=False, host_file=False):  # LocalFileVolume::resolveHostPath / validateHostFileMountPath
    bad = re.search(r"[`|&;<>\n\r\t\\\x00]|\$[({]", p)
    if bad:
        raise Err(422, {"message": "Validation failed.", "errors": {"fs_path" if not host_file else "mount_path": f"Invalid {ctx}: forbidden character"}})
    p = p.strip()
    if p.startswith("~") or (host_file and not p.startswith("/")):
        raise Err(422, {"message": "Validation failed.", "errors": {"fs_path": f"Invalid {ctx}: must be an absolute path"}})
    if not p.startswith("/"):
        p = "/data/coolify/databases/x/" + p  # relative: inside the resource directory
    if any(x in (".", "..") for x in p.split("/")):
        raise Err(422, {"message": "Validation failed.", "errors": {"fs_path": f"Invalid {ctx}: '.' and '..' segments are not allowed"}})
    p = re.sub(r"/+", "/", p)
    if p == "/" or (host_file and p.endswith("/")):
        raise Err(422, {"message": "Validation failed.", "errors": {"fs_path": f"Invalid {ctx}"}})
    return p.rstrip("/") if directory else p


def db_sub(m, d, what, sub, body):  # /databases/<uuid>/storages and /databases/<uuid>/envs
    if what == "storages":
        stor = dbstor(d)
        if m == "GET":  # file content stays hidden without read:sensitive
            return 200, {"persistent_storages": stor["persistent"], "file_storages": [pub(f, ("content",)) for f in stor["file"]]}
        if m != "POST":
            raise Err(404, {"message": "Not found."})
        need_fields(body, ["type", "name", "mount_path", "content", "is_directory", "is_host_file", "fs_path"], ["type", "mount_path"])
        want_types(body, bools=["is_directory", "is_host_file"], strs=["type", "name", "mount_path", "content", "fs_path"])
        errs = {}
        if body["type"] not in ("persistent", "file"):
            errs["type"] = "must be persistent or file"
        if "name" in body and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", body["name"]):
            errs["name"] = "invalid"
        if errs:
            raise Err(422, {"message": "Validation failed.", "errors": errs})
        mount = re.sub(r"/+", "/", "/" + body["mount_path"].strip())
        if any(x in (".", "..") for x in mount.split("/")):
            raise Err(422, {"message": "Validation failed.", "errors": {"mount_path": "relative path segments are not allowed"}})
        if body["type"] == "persistent":
            if not body.get("name"):
                raise Err(422, {"message": "Validation failed.", "errors": {"name": "The name field is required for persistent storages."}})
            bad = {f: f"Field '{f}' is not valid for type 'persistent'." for f in ("content", "is_directory", "is_host_file", "fs_path") if f in body}
            if bad:
                raise Err(422, {"message": "Validation failed.", "errors": bad})
            x = {"uuid": uid(), "name": d["uuid"] + "-" + body["name"], "mount_path": body["mount_path"], "host_path": None}
            stor["persistent"].append(x)
            return 201, x
        if "name" in body:
            raise Err(422, {"message": "Validation failed.", "errors": {"name": "Field 'name' is not valid for type 'file'."}})
        isdir, ishf = body.get("is_directory", False), body.get("is_host_file", False)
        if isdir and ishf:
            raise Err(422, {"message": "Validation failed.", "errors": {"is_host_file": "Host file mounts cannot also be directory mounts."}})
        if (isdir or ishf) and not body.get("fs_path"):
            raise Err(422, {"message": "Validation failed.", "errors": {"fs_path": "The fs_path field is required for directory and host file mounts."}})
        if ishf and body.get("content"):
            raise Err(422, {"message": "Validation failed.", "errors": {"content": "Content is not valid for host file mounts."}})
        # directory/file mounts outside the resource directory need the deploy ability: this fake's token has it (read, write, deploy)
        fs = host_path(body["fs_path"], "storage source path", isdir, ishf) if body.get("fs_path") else "/data/coolify/databases/" + d["uuid"] + mount
        x = {"uuid": uid(), "fs_path": fs, "mount_path": mount, "is_directory": bool(isdir), "is_host_file": bool(ishf),
             "content": body.get("content"), "resource_type": "App\\Models\\StandalonePostgresql"}
        stor["file"].append(x)
        return 201, pub(x, ("content",))
    envs = S["dbenvs"].setdefault(d["uuid"], [])
    if m == "GET":
        return 200, [pub(e, ("value", "real_value")) for e in envs]
    if m == "DELETE":
        e = find(envs, sub or "", "Environment variable")
        envs.remove(e)
        return 200, {"message": "Environment variable deleted."}
    if m not in ("POST", "PATCH"):
        raise Err(404, {"message": "Not found."})
    # DatabasesController::create_env / update_env_by_uuid check only these fields and ignore any others (no 422 for unknown ones)
    want_types(body if isinstance(body, dict) else {}, bools=["is_literal", "is_multiline", "is_shown_once"], strs=["key", "value", "comment"])
    if not isinstance(body, dict) or not isinstance(body.get("key"), str) or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_.-]*", body["key"].strip().replace(" ", "_")):
        raise Err(422, {"message": "Validation failed.", "errors": {"key": "invalid"}})
    key = body["key"].strip().replace(" ", "_")
    e = next((e for e in envs if e["key"] == key), None)
    keep = {k: v for k, v in body.items() if k in ("value", "is_literal", "is_multiline", "is_shown_once", "comment")}
    if m == "POST":
        if e:
            raise Err(409, {"message": "Environment variable already exists. Use PATCH request to update it."})
        e = dict({"is_literal": False, "is_multiline": False, "is_shown_once": False, "comment": None}, key=key, uuid=uid(), **keep)
        envs.append(e)
        return 201, pub(e, ("value", "real_value"))
    if not e:
        raise Err(404, {"message": "Environment variable not found."})
    e.update(keep)
    return 201, pub(e, ("value", "real_value"))


def check_app_types(b):
    want_types(b, ints=["health_check_port", "health_check_return_code", "health_check_start_period", "health_check_interval",
                        "health_check_retries", "health_check_timeout"],
               bools=["is_auto_deploy_enabled", "instant_deploy", "health_check_enabled", "autogenerate_domain", "connect_to_docker_network"],
               strs=["name", "git_repository", "git_branch", "domains", "ports_exposes", "health_check_path",
                     "health_check_host", "health_check_method", "health_check_scheme", "health_check_type",
                     "manual_webhook_secret_github", "build_pack", "docker_compose_location"])
    if "build_pack" in b and b["build_pack"] not in ("nixpacks", "static", "dockerfile", "dockercompose"):
        raise Err(422, {"message": "Validation failed.", "errors": {"build_pack": "invalid"}})
    if "ports_exposes" in b and not re.fullmatch(r"\d+(,\d+)*", b["ports_exposes"]):
        raise Err(422, {"message": "Validation failed.", "errors": {"ports_exposes": "invalid"}})


def domain_conflict(urls, own):
    for a in S["apps"]:
        if a["uuid"] == own:
            continue
        used = (a.get("fqdn") or "").split(",") + [e.get("domain", "") for e in json.loads(a.get("docker_compose_domains") or "{}").values()]
        for u in urls:
            if u in used:
                raise Err(409, {"message": "Domain conflicts.", "warning": "used by " + a["name"]})


def php_json(obj):
    """json_encode as Coolify (PHP) writes it: no spaces and every slash escaped ("https:\\/\\/...")."""
    return json.dumps(obj, separators=(",", ":")).replace("/", "\\/")


def compose_domains(items, own):
    """docker_compose_domains as the controller validates and stores it: a JSON text keyed by service, without ports
    (a port goes to domain_port_overrides, which the API does not show)."""
    if items is None:
        return None, {}
    if not isinstance(items, list):
        raise Err(422, {"message": "Validation failed.", "errors": {"docker_compose_domains": "must be an array"}})
    out, over, urls = {}, {}, []
    for it in items:
        if not isinstance(it, dict) or set(it) - {"name", "domain", "redirect"}:
            raise Err(422, {"message": "Validation failed.", "errors": {"docker_compose_domains": "An item in the docker_compose_domains array has invalid fields. Only name, domain, and redirect fields are supported."}})
        if not isinstance(it.get("name"), str) or not it["name"]:
            raise Err(422, {"message": "Validation failed.", "errors": {"docker_compose_domains.*.name": "required"}})
        if not isinstance(it.get("domain"), str) or not re.fullmatch(r"https?://[A-Za-z0-9.-]+(:\d+)?(/\S*)?", it["domain"]):
            raise Err(422, {"message": "Validation failed.", "errors": {"docker_compose_domains.*.domain": "invalid"}})
        if it.get("redirect") not in (None, "www", "non-www", "both"):
            raise Err(422, {"message": "Validation failed.", "errors": {"docker_compose_domains.*.redirect": "invalid"}})
        m = re.fullmatch(r"(https?://[A-Za-z0-9.-]+)(?::(\d+))?(/\S*)?", it["domain"])
        plain = m.group(1) + (m.group(3) or "")
        if m.group(2):
            over[plain] = int(m.group(2))
        urls.append(plain)
        e = {"domain": plain}
        if it.get("redirect"):
            e["redirect"] = it["redirect"]
        out[it["name"]] = e
    if len(set(urls)) != len(urls):
        raise Err(422, {"message": "Validation failed.", "errors": {"docker_compose_domains": "conflicting URLs"}})
    domain_conflict(urls, own)
    return php_json(out), over


def compose_services(a):
    import yaml  # PyYAML comes with ansible
    return list((yaml.safe_load(a["_docker_compose_raw"]) or {}).get("services") or {}) if a.get("_docker_compose_raw") else []


def update_app(a, b):
    """PATCH /applications/{uuid} (update_by_uuid): the checks that matter for the switch to Docker Compose."""
    if a.get("build_pack") == "dockercompose" and "domains" in b:
        raise Err(422, {"message": "Validation failed.", "errors": {"domains": "The domains field cannot be used for dockercompose applications. Use docker_compose_domains instead to set domains for individual services."}})
    b = dict(b)
    cd = None
    if "docker_compose_domains" in b:
        if not a.get("_docker_compose_raw"):  # the compose file is read at deploy time only
            raise Err(422, {"message": "Validation failed.", "errors": {"docker_compose_domains": "Cannot set docker_compose_domains without docker_compose_raw. Reload the compose file from the git repository first."}})
        cd = compose_domains(b.pop("docker_compose_domains"), a["uuid"])
    if "connect_to_docker_network" in b:
        a.setdefault("_settings", {})["connect_to_docker_network"] = b.pop("connect_to_docker_network")
    if "domains" in b:
        b["fqdn"] = b.pop("domains")
    if b.get("build_pack") and b["build_pack"] != a.get("build_pack"):
        if a.get("build_pack") == "dockercompose":
            a["docker_compose_domains"], a["_docker_compose_raw"] = None, None
        if b["build_pack"] == "dockercompose":
            a.setdefault("docker_compose_location", "/docker-compose.yaml")
    a.update(b)
    if cd and cd[0]:  # only services of the compose file are kept
        kept = {k: v for k, v in json.loads(cd[0]).items() if k in compose_services(a)}
        if kept:
            a["docker_compose_domains"], a["_domain_port_overrides"] = php_json(kept), cd[1]


def load_compose(a, dep):
    """Coolify reads the compose file from the repository when it deploys; a missing file fails the deployment."""
    if a.get("build_pack") != "dockercompose":
        return
    m = re.search(r"[:/]([\w.-]+/[\w.-]+?)(?:\.git)?$", a.get("git_repository", ""))
    repo = S["repos"].get(m.group(1) if m else "", {})
    f = repo.get("_files", {}).get(a.get("docker_compose_location", "/docker-compose.yaml").lstrip("/"))
    if f is None:
        dep["_result"] = "failed"
        return
    a["_docker_compose_raw"] = f
    if a.get("docker_compose_domains"):  # reconcileDockerComposeDomains: addresses of services that do not exist are dropped
        d = {k: v for k, v in json.loads(a["docker_compose_domains"]).items() if k in compose_services(a)}
        a["docker_compose_domains"] = php_json(d) if d else None


def create_app(b):
    st = S
    need_fields(b, FIELDS["app_create"], ["project_uuid", "server_uuid", "private_key_uuid", "git_repository", "git_branch", "build_pack"])
    check_app_types(b)
    if not re.fullmatch(r"(git@[\w.-]+:[\w.-]+/[\w.-]+|https://\S+)", b["git_repository"]):
        raise Err(422, {"message": "Validation failed.", "errors": {"git_repository": "invalid"}})
    if not (b.get("environment_name") or b.get("environment_uuid")):
        raise Err(422, {"message": "Validation failed.", "errors": {"environment_name": "required"}})
    find(st["projects"], b["project_uuid"], "Project")
    if b.get("environment_name", "production") != "production":
        raise Err(404, {"message": "Environment not found."})
    find([{"uuid": s["uuid"]} for s in st["servers"]], b["server_uuid"], "Server")
    find(st["keys"], b["private_key_uuid"], "Private Key")
    compose = b["build_pack"] == "dockercompose"
    if compose and "domains" in b:  # ApplicationsController: top-level domains are never routed for compose
        raise Err(422, {"message": "Validation failed.", "errors": {"domains": "The domains field cannot be used for dockercompose applications. Use docker_compose_domains instead to set domains for individual services."}})
    if b.get("domains"):
        domain_conflict(b["domains"].split(","), None)
    a = dict(b, uuid=uid(), fqdn=b.get("domains"), status="exited")
    a.pop("domains", None)
    a.pop("connect_to_docker_network", None)
    a["_settings"] = {"connect_to_docker_network": b.get("connect_to_docker_network", False)}
    if compose:
        a["ports_exposes"] = "80"  # set by the controller for compose
        a.setdefault("docker_compose_location", "/docker-compose.yaml")
        a.pop("docker_compose_domains", None)
        a["docker_compose_domains"], a["_domain_port_overrides"] = compose_domains(b.get("docker_compose_domains"), None)
        a["_docker_compose_raw"] = None  # read from the repository by the first deployment
    st["apps"].append(a)
    st["envs"][a["uuid"]] = []
    if b.get("instant_deploy"):
        st["deps"].append({"deployment_uuid": uid(), "application_uuid": a["uuid"], "status": "queued", "polls": 0, "created_at": ts()})
    return {"uuid": a["uuid"], "domains": a["fqdn"]}


def create_db(b):
    st = S
    need_fields(b, FIELDS["pg_create"], ["server_uuid", "project_uuid"])
    want_types(b, bools=["is_public", "instant_deploy"], strs=["name", "image", "postgres_user", "postgres_db"])
    pw_check(b)
    id_check(b)
    if "postgres_conf" in b:
        conf_decode(b["postgres_conf"])
    find(st["projects"], b["project_uuid"], "Project")
    find([{"uuid": s["uuid"]} for s in st["servers"]], b["server_uuid"], "Server")
    d = {k: v for k, v in b.items() if k not in ("environment_name", "tags")}
    d.update(uuid=uid(), status="exited:unhealthy", started_at=None, polls=0, is_public=b.get("is_public", False), created_at=ts())
    if "postgres_conf" in b:
        d["postgres_conf"] = conf_decode(b["postgres_conf"])
    d.setdefault("image", "postgres:18-alpine")
    # Coolify makes a 64 character password when none is given (create_standalone_postgresql)
    d.setdefault("postgres_password", "".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(64)))
    d.setdefault("postgres_user", "postgres")
    d.setdefault("postgres_db", d["postgres_user"])
    st["dbs"].append(d)
    dbstor(d)
    return {"uuid": d["uuid"]}  # internal_db_url etc. only with read:sensitive


# ---------------------------------------------------------------- Cloudflare
def cloudflare(m, p, body, query):
    st = S
    if st["ctl"]["cf_reject"]:
        raise Err(403, {"success": False, "errors": [{"code": 9109, "message": "Invalid access token"}], "result": None})
    if m == "GET" and p == "/zones":
        z = [{"id": "zone1", "name": "example.com"}] if st["ctl"]["zone"] else []
        return 200, {"success": True, "errors": [], "result": [x for x in z if x["name"] == query.get("name", [""])[0]]}
    r = re.fullmatch(r"/zones/zone1/dns_records(?:/([\w-]+))?", p)
    if not r:
        raise Err(404, {"success": False, "errors": [{"code": 7000, "message": "No route"}]})
    rid = r.group(1)
    allowed = ["type", "name", "content", "proxied", "ttl", "comment", "tags", "priority"]
    if m == "GET" and not rid:
        n = query.get("name", [None])[0]
        return 200, {"success": True, "errors": [], "result": [x for x in st["records"] if n in (None, x["name"])]}
    if m == "POST" and not rid:
        need_fields(body, allowed, ["type", "name", "content"])
        want_types(body, bools=["proxied"])
        if not body["name"].endswith(".example.com"):
            raise Err(400, {"success": False, "errors": [{"code": 9005, "message": "name outside zone"}]})
        x = dict(body, id=uid(), proxied=body.get("proxied", False))
        st["records"].append(x)
        return 200, {"success": True, "errors": [], "result": x}
    if m == "PATCH" and rid:
        need_fields(body, allowed)
        x = next((x for x in st["records"] if x["id"] == rid), None)
        if not x:
            raise Err(404, {"success": False, "errors": [{"code": 81044, "message": "Record does not exist"}]})
        x.update(body)
        return 200, {"success": True, "errors": [], "result": x}
    raise Err(404, {"success": False, "errors": [{"code": 7000, "message": "No route"}]})


# ---------------------------------------------------------------- GitHub (through the gh shim)
class GhFail(Exception):
    def __init__(self, code, msg=None):
        self.code, self.msg = code, msg or {404: "Not Found", 422: "Validation Failed", 500: "Server Error"}.get(code, "Error")


def repo_of(o, n, must=True):
    k = f"{o}/{n}"
    for name, r in S["repos"].items():
        if name.lower() == k.lower():
            return name, r
    if not must:
        return None, None
    raise GhFail(404)


def gh_api(path, method, body):
    st = S
    path, _, qs = path.partition("?")
    query = parse_qs(qs)
    parts = path.split("/")
    if parts[0] != "repos" or len(parts) < 3:
        raise GhFail(404)
    o, n, rest = parts[1], parts[2], parts[3:]
    if (o, n) == ("example-owner", "app-template") and rest == ["generate"]:
        if method != "POST":
            raise GhFail(404)
        need_gh(body, ["owner", "name", "description", "include_all_branches", "private"], ["name"])
        if body.get("owner", "example-owner") != "example-owner":
            raise GhFail(404)
        if not st["ctl"]["gh_template"]:
            raise GhFail(422, "not a template")
        if repo_of("example-owner", body["name"], False)[0]:
            raise GhFail(422, "name already exists on this account")
        full = "example-owner/" + body["name"]
        st["repos"][full] = {"full_name": full, "private": bool(body.get("private", False)), "default_branch": "main",
                             "template_repository": {"full_name": "example-owner/app-template"},
                             "_files": dict(st["repos"]["example-owner/app-template"].get("_files", {}))}
        return st["repos"][full]
    if (o, n) == ("example-owner", "app-template") and not st["ctl"]["gh_template_visible"]:
        raise GhFail(404)
    full, r = repo_of(o, n, False)
    if not r:
        red = st["redirects"].get(f"{o}/{n}".lower())
        if red and not rest and method == "GET":
            return st["repos"][red]  # GitHub follows the old name of a renamed repository
        raise GhFail(404)
    if not rest:
        if method != "GET":
            raise GhFail(404)
        r = dict(r, temp_clone_token="dummyclonetoken")  # GitHub returns one for private repositories
        return pub(r, ("is_template",)) if full != "example-owner/app-template" else pub(dict(r, is_template=st["ctl"]["gh_template"]))
    if rest[:1] == ["contents"] and method == "GET":  # GET /repos/{o}/{r}/contents/{path}?ref=: base64 in 60 character lines, like GitHub
        ref = (query.get("ref") or [r["default_branch"]])[0]
        fpath = "/".join(rest[1:])
        if ref != r["default_branch"] or fpath not in r.get("_files", {}):
            raise GhFail(404)
        data = r["_files"][fpath].encode()
        b64 = base64.b64encode(data).decode()
        return {"type": "file", "encoding": "base64", "name": fpath.split("/")[-1], "path": fpath, "size": len(data),
                "sha": "0" * 40, "content": "".join(b64[i:i + 60] + "\n" for i in range(0, len(b64), 60))}
    keys = st["gh_keys"].setdefault(full, [])
    hooks = st["hooks"].setdefault(full, [])
    if rest == ["keys"]:
        if method == "GET":
            return keys
        need_gh(body, ["title", "key", "read_only"], ["key"])
        k = " ".join(body["key"].split()[:2])
        if any(" ".join(x["key"].split()[:2]) == k for l in st["gh_keys"].values() for x in l):
            raise GhFail(422, "key is already in use")
        x = {"id": len(keys) + 1 + len(st["gh_keys"]) * 1000, "key": body["key"], "title": body.get("title", ""),
             "read_only": bool(body.get("read_only", False))}
        keys.append(x)
        return x
    if rest == ["hooks"] and method == "GET":
        return [hook_view(h) for h in hooks]
    if rest == ["hooks"] and method == "POST":
        need_gh(body, ["name", "config", "events", "active"], ["config"])
        if body.get("name", "web") != "web" or not (body["config"] or {}).get("url"):
            raise GhFail(422)
        need_gh(body["config"], ["url", "content_type", "secret", "insecure_ssl"])
        h = {"id": 100 + sum(len(v) for v in st["hooks"].values()), "name": "web", "active": body.get("active", True),
             "events": body.get("events", ["push"]), "config": dict(body["config"])}
        hooks.append(h)
        return hook_view(h)
    if len(rest) == 2 and rest[0] == "hooks" and method == "PATCH":
        h = next((h for h in hooks if str(h["id"]) == rest[1]), None)
        if not h:
            raise GhFail(404)
        need_gh(body, ["config", "events", "active", "add_events", "remove_events"])
        if "config" in body:
            need_gh(body["config"], ["url", "content_type", "secret", "insecure_ssl"])
            h["config"].update(body["config"])
        h.update({k: v for k, v in body.items() if k in ("events", "active")})
        return hook_view(h)
    raise GhFail(404)


def hook_view(h):
    c = dict(h["config"])
    if "secret" in c:
        c["secret"] = "********"
    return dict(h, config=c)


def need_gh(body, allowed, required=()):
    # GitHub ignores properties it does not know (only missing or malformed required ones give 422)
    if not isinstance(body, dict) or any(body.get(k) in (None, "") for k in required):
        raise GhFail(422)


def gh(argv, stdin):
    st = S
    st["argv"].append(argv)
    if argv[:2] == ["auth", "status"]:
        return (0, "", "") if st["ctl"]["gh_auth"] else (1, "", "You are not logged into any GitHub hosts. To log in, run: gh auth login\n")
    if len(argv) < 2 or argv[0] != "api":
        return 2, "", "fake gh: unsupported command\n"
    path, method, i, has_input = argv[1], None, 2, False
    while i < len(argv):
        if argv[i] == "--method" and i + 1 < len(argv):
            method, i = argv[i + 1], i + 2
        elif argv[i] == "--input" and i + 1 < len(argv) and argv[i + 1] == "-":
            has_input, i = True, i + 2
        else:
            return 2, "", f"fake gh: unsupported flag {argv[i]}\n"
    body = json.loads(stdin) if has_input and stdin.strip() else None
    method = method or ("POST" if has_input else "GET")
    write = method != "GET"
    entry = {"svc": "gh", "method": method, "path": path, "body": body, "write": write}
    st["log"].append(entry)
    if write:
        st["writes"] += 1
        entry["n"] = st["writes"]
        if st["ctl"]["fail_at"] == st["writes"] and st["ctl"]["mode"] == "before":
            return 1, "", "gh: Server Error (HTTP 500)\n"
    try:
        out = gh_api(path, method, body)
    except GhFail as e:
        return 1, json.dumps({"message": e.msg}), f"gh: {e.msg} (HTTP {e.code})\n"
    if write and st["ctl"]["fail_at"] == st["writes"] and st["ctl"]["mode"] == "after":
        return 1, "", "gh: Server Error (HTTP 500)\n"
    return 0, json.dumps(out), ""


# ---------------------------------------------------------------- HTTP plumbing
class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def reply(self, code, obj):
        b = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def serve(self, m):
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n).decode() if n else ""
        u = urlparse(self.path)
        p, query = u.path, parse_qs(u.query)
        with LOCK:
            if p.startswith("/__"):
                return self.reply(*control(p, raw))
            if p == "/ready":
                S["ready_hits"] += 1
                return self.reply(S["ctl"]["ready"], {"status": "ok" if S["ctl"]["ready"] == 200 else "unavailable"})
            if p == "/gh":
                rq = json.loads(raw)
                rc, out, err = gh(rq["argv"], rq.get("stdin", ""))
                return self.reply(200, {"rc": rc, "stdout": out, "stderr": err})
            svc, tok, fn, pre = (("coolify", CTOK, coolify, "/coolify/api/v1") if p.startswith("/coolify/")
                                 else ("cf", FTOK, cloudflare, "/cf/client/v4"))
            if not p.startswith(pre):
                return self.reply(404, {"message": "Not found."})
            p = p[len(pre):]
            try:
                body = json.loads(raw) if raw else {}
            except ValueError:
                return self.reply(400, {"message": "bad json"})
            entry = {"svc": svc, "method": m, "path": p + (("?" + u.query) if u.query else ""), "body": body, "write": m != "GET"}
            S["log"].append(entry)
            if self.headers.get("Authorization") != "Bearer " + tok:
                return self.reply(401 if svc == "coolify" else 403, {"message": "Unauthenticated.", "success": False,
                                                                     "errors": [{"message": "Invalid access token"}]})
            write = m != "GET"
            if write:
                S["writes"] += 1
                entry["n"] = S["writes"]
                if S["ctl"]["fail_at"] == S["writes"] and S["ctl"]["mode"] == "before":
                    return self.reply(500, {"message": "injected failure"})
            try:
                code, obj = fn(m, p, body, query)
            except Err as e:
                return self.reply(e.code, e.body)
            if write and S["ctl"]["fail_at"] == S["writes"] and S["ctl"]["mode"] == "after":
                return self.reply(500, {"message": "injected failure after the change"})
            return self.reply(code, obj)

    def do_GET(self): self.serve("GET")
    def do_POST(self): self.serve("POST")
    def do_PATCH(self): self.serve("PATCH")
    def do_PUT(self): self.serve("PUT")
    def do_DELETE(self): self.serve("DELETE")


def control(p, raw):
    global S
    if p == "/__state":
        return 200, S
    if p == "/__reset":
        S = fresh()
        return 200, {}
    d = json.loads(raw or "{}")
    if p == "/__ctl":
        S["ctl"].update(d)
    elif p == "/__seed":
        S.update(d)
    return 200, {}


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
    srv.daemon_threads = True
    with open(PORT_FILE + ".tmp", "w") as f:
        f.write(str(srv.server_address[1]))
    os.rename(PORT_FILE + ".tmp", PORT_FILE)
    srv.serve_forever()
