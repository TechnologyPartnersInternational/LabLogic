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
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for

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

    def request(url, body=None, jwt=None, method=None, extra_headers=None):
        check(local(url), "nonlocal request refused")
        headers = dict(extra_headers or {})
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
    new = "Rcv-Only-9z!123"  # Exact 15-character positive boundary.

    def signup(email):
        code, data = auth("signup", {"email": email, "password": old})
        check(code == 200, "synthetic signup")
        actor = (data.get("user") or data).get("id")
        check(bool(actor and re.fullmatch(r"[a-f0-9-]{36}", actor)), "synthetic actor")
        return actor

    def login(email, password):
        return auth("token?grant_type=password", {"email": email, "password": password})

    def recovery_link(email, request_email=True):
        if request_email:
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
    with Browser() as browser:
        # AUTH-07: start in the actual public form; no injected auth state.
        browser.go(ORIGIN + "/auth?reset=1")
        print("Browser reset request page loaded.", flush=True)
        browser.fill("#reset-email", email)
        browser.button("Send Reset Link")
        browser.expect_text("Check your email")
        link = recovery_link(email, request_email=False)
        browser.go(link)
        print("Browser navigated to captured recovery link.", flush=True)
        for weak in ("password", "12345678", "Abcd-23456789!"):
            browser.fill("#new-password", weak)
            browser.fill("#confirm-password", weak)
            browser.button("Update Password")
            browser.expect_text("Password must be at least 15 characters" if len(weak) == 14 else "Choose a less common password")
        # Recovery remains available after a local refusal; the eventual
        # successful update and login below verify the intended account.
        browser.fill("#new-password", new)
        browser.fill("#confirm-password", new)
        browser.button("Update Password")
        browser.expect_text("Password Updated")
        browser.button("Continue to Sign In")
        browser.expect_sign_in()
        code, data = login(email, old)
        check(code == 400 and not data.get("access_token"), "old password refused")
        code, data = login(email, new)
        check(code == 200 and data.get("user", {}).get("id") == actor and bool(data.get("access_token")), "new password signs in")
        # AUTH-08: the same real link must reach the invalid-link UI.
        browser.go(link)
        browser.expect_text("Invalid or expired reset link")
        browser.button("Request a new reset link")
        browser.element("#reset-email")
        follow(link, False)
        print("Browser requested actual recovery email, rendered reset form, updated the intended account, returned to sign-in and rejected the reused link.", flush=True)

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
    with Browser() as browser:
        browser.go(expired_link)
        browser.expect_text("Invalid or expired reset link")
        browser.button("Request a new reset link")
        browser.element("#reset-email")
    follow(expired_link, False)
    code, data = login(expired_email, old)
    check(code == 200 and data.get("user", {}).get("id") == expired_actor, "expired link did not change credentials")
    print("Local recovery email captured, reset route and actor verified, new password accepted, old password and reused/expired links refused.", flush=True)

    # AUTH-09: populate a private project using the authenticated local admin
    # registered by the immediately preceding isolated registration rehearsal.
    admin_email = os.environ.get("TEST_EMAIL")
    check(admin_email == "ci-admin@lablogic.test", "synthetic administrator only")
    admin_password = os.environ["TEST_PASSWORD"]
    code, admin = login(admin_email, admin_password)
    check(code == 200 and bool(admin.get("access_token")), "synthetic administrator sign-in")
    admin_actor, admin_jwt = admin["user"]["id"], admin["access_token"]
    def rest(path, body=None, method=None):
        status, _, raw = request(api + "/rest/v1/" + path, body, admin_jwt, method,
                                 {"Prefer": "return=representation"})
        check(status in (200, 201), "authenticated synthetic fixture: " + path.split("?")[0])
        return json.loads(raw)
    profile = rest("profiles?select=id,organization_id&id=eq." + admin_actor)
    check(len(profile) == 1 and bool(profile[0]["organization_id"]), "synthetic workspace")
    lab = profile[0]["organization_id"]
    # Suppress the unrelated onboarding tour for this synthetic existing user.
    rest("profiles?id=eq." + admin_actor, {"has_completed_tour": True}, "PATCH")
    client = rest("clients", {"name": "CI Browser Private Client", "organization_id": lab})[0]
    private_marker = "CI Browser Confidential Project"
    rest("projects", {"code": "CI-BROWSER-AUTH09", "title": private_marker,
                      "client_id": client["id"], "organization_id": lab, "created_by": admin_actor})
    with Browser() as browser:
        browser.go(ORIGIN + "/auth")
        browser.fill("#login-email", admin_email)
        browser.fill("#login-password", admin_password)
        browser.button("Sign In")
        browser.element("#nav-projects")
        browser.click("#nav-projects")
        browser.expect_text(private_marker)
        browser.click("#nav-samples")
        wait_for(lambda: browser.path() == "/samples", "samples navigation")
        browser.click("#user-menu-btn")
        browser.click("//*[@role='menuitem' and normalize-space(.)='Sign Out']", "xpath")
        browser.expect_sign_in(private_marker)
        browser.back()
        browser.expect_sign_in(private_marker)
        browser.go(ORIGIN + "/projects")
        browser.expect_sign_in(private_marker)
        print("Actual authenticated workspace, private project, sign-out, browser Back and pasted protected address verified.", flush=True)

    # AUTH-10: dedicated recovered synthetic actor; no shared admin credential changes.
    code, profile_auth = login(email, new)
    check(code == 200 and profile_auth.get("user", {}).get("id") == actor, "profile fixture identity")
    jwt = profile_auth["access_token"]
    registration = {"_user_id": actor, "_org_name": "CI Profile Laboratory",
                    "_org_slug": "ci-profile-laboratory", "_packs": ["environmental"],
                    "_departments": [{"name": "Wet Chemistry", "slug": "wet-chemistry",
                                      "icon": "beaker", "analyte_groups": [{"key": "physico_chemical", "label": "Physico-Chemical"}]}]}
    code, _, raw = request(api + "/rest/v1/rpc/register_laboratory_workspace", registration, jwt)
    check(code == 200 and bool(re.fullmatch(r"[a-f0-9-]{36}", json.loads(raw))), "profile fixture laboratory")
    code, _, _ = request(api + "/rest/v1/profiles?id=eq." + actor, {"has_completed_tour": True}, jwt, "PATCH")
    check(code in (200, 204), "profile fixture tour")
    replacement = "CI-Profile-New-7x!"
    with Browser() as browser:
        browser.go(ORIGIN + "/auth")
        browser.fill("#login-email", email)
        browser.fill("#login-password", new)
        browser.button("Sign In")
        browser.element("#nav-projects")
        browser.go(ORIGIN + "/settings/profile")
        browser.element("#newPassword")
        for weak in ("password", "Abcd-23456789!"):
            browser.fill("#newPassword", weak)
            browser.fill("#confirmPassword", weak)
            browser.button("Update Password")
            browser.expect_text("Password must be at least 15 characters" if len(weak) == 14 else "Choose a less common password")
        # Age only the isolated synthetic actor's sessions, never change global policy.
        sql = ("UPDATE auth.sessions SET created_at=now()-interval '2 days' "
               "WHERE user_id='" + actor + "' AND EXISTS (SELECT 1 FROM auth.users "
               "WHERE id='" + actor + "' AND email='ci-recovery-success@lablogic.test') RETURNING id;")
        aged = subprocess.check_output(
            ["docker", "exec", "-i", container, "sh", "-c",
             'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', "sh",
             "psql", "-X", "-w", "-h", "/var/run/postgresql", "-U", "supabase_admin",
             "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-qAt", "-c", sql],
            stderr=subprocess.DEVNULL, text=True)
        check(bool(aged.strip()), "isolated profile sessions aged")
        code, denied = auth("user", {"password": replacement}, jwt, "PUT")
        check(code >= 400 and (denied.get("error_code") or denied.get("code")) == "reauthentication_needed",
              "provider itself refuses stale-session password change")
        browser.fill("#newPassword", replacement)
        browser.fill("#confirmPassword", replacement)
        browser.button("Update Password")
        browser.expect_text("Verify your identity before changing your password.")
        browser.button("Send verification code")
        browser.expect_text("Verification code sent")
        nonce = None
        for _ in range(30):
            code, _, raw = request(mail + "/api/v1/search?" + urlencode({"query": "to:" + email, "limit": 10}))
            check(code == 200, "local reauthentication mail search")
            for item in json.loads(raw).get("messages") or []:
                code, _, raw = request(mail + "/api/v1/message/" + item["ID"])
                check(code == 200, "local reauthentication mail read")
                detail = json.loads(raw)
                if "reauthentication" not in (detail.get("Subject") or "").lower():
                    continue
                check(any(r.get("Address") == email for r in detail.get("To", [])), "synthetic verification recipient")
                tokens = set(re.findall(r"\b[0-9]{6}\b", detail.get("Text") or detail.get("HTML") or ""))
                if len(tokens) == 1:
                    nonce = tokens.pop()
                    break
            if nonce:
                break
            time.sleep(1)
        check(bool(nonce), "local reauthentication nonce captured")
        browser.fill("#password-verification-code", "000000" if nonce != "000000" else "111111")
        browser.button("Update Password")
        browser.expect_text("The verification code is invalid or expired.")
        browser.fill("#password-verification-code", nonce)
        browser.button("Update Password")
        browser.expect_text("Password updated successfully")
        code, data = login(email, new)
        check(code == 400 and not data.get("access_token"), "previous profile password refused")
        code, data = login(email, replacement)
        check(code == 200 and data.get("user", {}).get("id") == actor, "verified profile change preserves identity")
        print("Profile password boundary and provider-backed stale-session email verification rehearsed in isolated browser.", flush=True)

if __name__ == "__main__":
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit("Local browser verification failed: " + str(exc) + " at " + exc.operation + (" (" + exc.hint + ")" if exc.hint else ""))
    except Exception as exc:
        raise SystemExit("Local recovery verification failed: " + type(exc).__name__)
