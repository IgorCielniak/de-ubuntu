#!/usr/bin/env python3
"""Import GitHub repos into Forgejo. Usage: migrate.py repos.json  (GitHub token on stdin)
repos.json: [{"owner": "IgorCielniak", "name": "...", "private": true, "description": "..."}]
GitHub owner IgorCielniak -> Forgejo user igor; organisations keep their name."""
import json, sys, time, urllib.request, urllib.error

API = "http://192.168.1.206:3000/api/v1"
TOKEN = open("/root/.forgejo-token").read().strip()
GH_TOKEN = sys.stdin.read().strip()
OWNER_MAP = {"IgorCielniak": "igor"}

def call(method, path, body=None, timeout=60):
    req = urllib.request.Request(API + path, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": "token " + TOKEN, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode(errors="replace")[:300]

repos = json.load(open(sys.argv[1]))
ok = fail = skip = 0
for r in repos:
    owner = OWNER_MAP.get(r["owner"], r["owner"])
    if owner != "igor" and call("GET", f"/orgs/{owner}")[0] == 404:
        call("POST", "/orgs", {"username": owner, "visibility": "private"})
    if call("GET", f"/repos/{owner}/{r['name']}")[0] == 200:
        print(f"  skip  {owner}/{r['name']} (exists)"); skip += 1; continue
    t = time.time()
    st, res = call("POST", "/repos/migrate", {
        "clone_addr": f"https://github.com/{r['owner']}/{r['name']}.git", "service": "github",
        "auth_token": GH_TOKEN, "repo_owner": owner, "repo_name": r["name"],
        "private": r["private"], "description": r.get("description") or "",
        "issues": True, "pull_requests": True, "releases": True, "labels": True,
        "milestones": True, "wiki": True, "lfs": True, "mirror": False}, timeout=1800)
    if st in (200, 201):
        print(f"  ok    {owner}/{r['name']}  ({time.time()-t:.0f}s)"); ok += 1
    elif "empty" in str(res).lower():
        # GitHub repo without commits: create it empty instead
        path = "/user/repos" if owner == "igor" else f"/orgs/{owner}/repos"
        st2, _ = call("POST", path, {"name": r["name"], "private": r["private"], "description": r.get("description") or ""})
        print(f"  empty {owner}/{r['name']} (created empty: {st2})"); ok += 1
    else:
        print(f"  FAIL  {owner}/{r['name']}: {st} {res}"); fail += 1
print(f"done: {ok} imported, {skip} already there, {fail} failed")
