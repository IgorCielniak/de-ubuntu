#!/usr/bin/env python3
"""Forgejo -> GitHub push mirrors (SSH, one key per repo).
  mirror.py create <forgejo-owner/repo> <github-owner/repo>   -> prints the mirror's public key
  mirror.py sync   <forgejo-owner/repo>
  mirror.py status <forgejo-owner/repo>"""
import json, sys, time, urllib.request, urllib.error
API = "http://192.168.1.206:3000/api/v1"; T = open("/root/.forgejo-token").read().strip()
def call(m, p, body=None):
    req = urllib.request.Request(API + p, method=m, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "token " + T, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=120) as r: return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, e.read().decode(errors="replace")[:300]
cmd, repo = sys.argv[1], sys.argv[2]
if cmd == "create":
    st, existing = call("GET", f"/repos/{repo}/push_mirrors")
    target = f"git@github.com:{sys.argv[3]}.git"
    m = next((x for x in (existing or []) if x["remote_address"] == target), None)
    if not m:
        st, m = call("POST", f"/repos/{repo}/push_mirrors", {"remote_address": target, "use_ssh": True,
                                                              "sync_on_commit": True, "interval": "8h0m0s"})
        if st not in (200, 201): sys.exit(f"create failed: {st} {m}")
    print(m["public_key"].strip())
elif cmd == "sync":
    print(call("POST", f"/repos/{repo}/push_mirrors-sync")[0])
elif cmd == "status":
    st, ms = call("GET", f"/repos/{repo}/push_mirrors")
    for x in ms: print(x["remote_address"], "| last update:", x["last_update"], "| error:", x["last_error"] or "none")
