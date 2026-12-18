#!/usr/bin/env python3
"""Actual email/password recovery and invalid-link rehearsal, isolated CI only."""
import json
import os
import re
import subprocess
import time
from html.parser import HTMLParser
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links = []

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            self.links.extend(v for k, v in attrs if k == "href" and v)

def check(condition, label):
    if not condition:
        raise AssertionError(label)

def local(url):
    p = urlsplit(url)
    return p.scheme == "http" and p.hostname in ("127.0.0.1", "localhost") and not p.username and not p.password

def main():
    check(os.environ.get("GITHUB_ACTIONS") == "true", "CI only")
    status = json.loads(subprocess.check_output(["supabase", "status", "-o", "json"], stderr=subprocess.DEVNULL))
    api = status["API_URL"].rstrip("/")
    mail = (status.get("MAILPIT_URL") or status.get("INBUCKET_URL") or "http://127.0.0.1:54324").rstrip("/")
    key = status.get("ANON_KEY") or status["PUBLISHABLE_KEY"]
    check(local(api) and local(mail), "loopback endpoints only")
    redirect = "http://127.0.0.1:3000/auth/reset-password"
    opener = build_opener(NoRedirect())

    def request(url, body=None, jwt=None, method=None):
        check(local(url), "nonlocal request refused")
        headers = {}
        if urlsplit(url).port == urlsplit(api).port:
            headers["apikey"] = key
        if body is not None:
            headers["Content-Type"] = "application/json"
        if jwt:
            headers["Authorization"] = "Bearer " + jwt
        req = Request(url, data=None if body is None else json.dumps(body).encode(), headers=headers, method=method)
        try:
            response = opener.open(req, timeout=20)
        except HTTPError as exc:
            response = exc
        with response:
            return response.code, response.headers.get("Location", ""), response.read()

    def auth(path, body, jwt=None, method=None):
        code, _, raw = request(api + "/auth/v1/" + path, body, jwt, method)
        return code, json.loads(raw or b"{}")

    old = "ci-local-recovery-Old-9z!"
    new = "ci-local-recovery-New-8z!"

    def signup(email):
        code, data = auth("signup", {"email": email, "password": old})
        check(code == 200, "synthetic signup")
        actor = (data.get("user") or data).get("id")
        check(bool(actor and re.fullmatch(r"[a-f0-9-]{36}", actor)), "synthetic actor")
        return actor

    def login(email, password):
        return auth("token?grant_type=password", {"email": email, "password": password})

    def recovery_link(email):
        code, _ = auth("recover?" + urlencode({"redirect_to": redirect}), {"email": email})
        check(code == 200, "recovery request")
        for _ in range(30):
            code, _, raw = request(mail + "/api/v1/search?" + urlencode({"query": "to:" + email, "limit": 5}))
            check(code == 200, "local mail search")
            for item in json.loads(raw).get("messages") or []:
                code, _, raw = request(mail + "/api/v1/message/" + item["ID"])
                check(code == 200, "local email retrieval")
                detail = json.loads(raw)
                check(any(r.get("Address") == email for r in detail.get("To", [])), "synthetic recipient")
                parser = Links()
                parser.feed(detail.get("HTML") or "")
                for link in parser.links:
                    p = urlsplit(link)
                    if p.path == "/auth/v1/verify" and parse_qs(p.query).get("type") == ["recovery"]:
                        check(local(link) and p.port == urlsplit(api).port, "local recovery link only")
                        check(parse_qs(p.query).get("redirect_to") == [redirect], "application recovery redirect")
                        return link
            time.sleep(1)
        raise AssertionError("recovery email not captured")

    def follow(link, success):
        code, location, _ = request(link)
        check(code in (302, 303, 307), "verification redirect response")
        check(local(location), "verification local redirect")
        p = urlsplit(location)
        check(p.path == "/auth/reset-password" and p.port == 3000, "reset route redirect")
        values = parse_qs(p.query)
        values.update(parse_qs(p.fragment))
        if success:
            check(values.get("type") == ["recovery"] and bool(values.get("access_token")), "recovery session issued")
            return values["access_token"][0]
        check(not values.get("access_token") and bool(values.get("error") or values.get("error_code")), "invalid link rejected")

    email = "ci-recovery-success@lablogic.test"
    actor = signup(email)
    link = recovery_link(email)
    jwt = follow(link, True)
    code, user = auth("user", {"password": new}, jwt, "PUT")
    check(code == 200 and user.get("id") == actor, "password updated for recovery actor")
    code, data = login(email, old)
    check(code == 400 and not data.get("access_token"), "old password refused")
    code, data = login(email, new)
    check(code == 200 and data.get("user", {}).get("id") == actor and bool(data.get("access_token")), "new password signs in")
    follow(link, False)

    expired_email = "ci-recovery-expired@lablogic.test"
    expired_actor = signup(expired_email)
    expired_link = recovery_link(expired_email)
    with open("supabase/config.toml") as config:
        project = re.search(r'^project_id = "([a-zA-Z0-9_-]+)"$', config.read(), re.M)
    check(project is not None, "local database container")
    container = "supabase_db_" + project.group(1)
    # Age only the synthetic, freshly issued token; never alter global auth policy.
    sql = ("UPDATE auth.users SET recovery_sent_at=now()-interval '2 days' "
           "WHERE id='" + expired_actor + "' AND email='" + expired_email + "' "
           "AND recovery_token IS NOT NULL AND recovery_token<>'' RETURNING id;")
    result = subprocess.check_output(
        ["docker", "exec", "-i", container, "sh", "-c",
         'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', "sh",
         "psql", "-X", "-w", "-h", "/var/run/postgresql", "-U", "supabase_admin",
         "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-qAt", "-c", sql],
        stderr=subprocess.DEVNULL, text=True)
    check(result.strip() == expired_actor, "synthetic recovery token aged")
    follow(expired_link, False)
    code, data = login(expired_email, old)
    check(code == 200 and data.get("user", {}).get("id") == expired_actor, "expired link did not change credentials")
    print("Local recovery email captured, reset route and actor verified, new password accepted, old password and reused/expired links refused.")

if __name__ == "__main__":
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except Exception as exc:
        raise SystemExit("Local recovery verification failed: " + type(exc).__name__)
