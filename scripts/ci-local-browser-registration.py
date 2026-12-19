#!/usr/bin/env python3
"""Browser registration and duplicate-slug recovery on the disposable CI stack."""
import json
import os
import re
import subprocess
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, ProxyHandler
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for


def check(condition, label):
    if not condition:
        raise AssertionError(label)


def main():
    check(os.environ.get("GITHUB_ACTIONS") == "true", "CI only")
    status = json.loads(subprocess.check_output(["supabase", "status", "-o", "json"], stderr=subprocess.DEVNULL))
    api = status["API_URL"].rstrip("/")
    parsed = urlsplit(api)
    check(parsed.scheme == "http" and parsed.hostname in ("127.0.0.1", "localhost")
          and not parsed.username and not parsed.password and parsed.port, "local API only")
    key = status.get("ANON_KEY") or status["PUBLISHABLE_KEY"]
    opener = build_opener(ProxyHandler({}))
    password = "ci-browser-registration-Only-9z!"
    email = "ci-browser-founder@lablogic.test"
    second = "ci-browser-duplicate@lablogic.test"
    with open("supabase/config.toml") as config:
        project = re.search(r'^project_id = "([a-zA-Z0-9_-]+)"$', config.read(), re.M)
    check(project is not None, "local database container")
    container = "supabase_db_" + project.group(1)

    def account_count(address):
        check(address in (email, second), "synthetic address only")
        sql = "SELECT count(*) FROM auth.users WHERE email='" + address + "';"
        return subprocess.check_output(
            ["docker", "exec", "-i", container, "sh", "-c",
             'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', "sh",
             "psql", "-X", "-w", "-h", "/var/run/postgresql", "-U", "supabase_admin",
             "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-qAt", "-c", sql],
            stderr=subprocess.DEVNULL, text=True).strip()

    def request(path, body=None, jwt=None):
        headers = {"apikey": key, "Content-Type": "application/json"}
        if jwt:
            headers["Authorization"] = "Bearer " + jwt
        req = Request(api + path, data=None if body is None else json.dumps(body).encode(), headers=headers)
        try:
            response = opener.open(req, timeout=20)
        except HTTPError as exc:
            response = exc
        with response:
            return response.code, json.loads(response.read() or b"{}")

    def verify_workspace(address, name, slug):
        code, auth = request("/auth/v1/token?grant_type=password", {"email": address, "password": password})
        check(code == 200 and auth.get("access_token"), "new administrator credentials")
        actor, jwt = auth["user"]["id"], auth["access_token"]
        def rows(path):
            code, data = request("/rest/v1/" + path, jwt=jwt)
            check(code == 200 and isinstance(data, list), "authenticated registration data")
            return data
        profile = rows("profiles?select=id,organization_id&id=eq." + actor)
        check(len(profile) == 1 and profile[0]["organization_id"], "registered workspace membership")
        lab = profile[0]["organization_id"]
        check(rows("organizations?select=id,name,slug&id=eq." + lab) == [{"id": lab, "name": name, "slug": slug}], "registered identity")
        check(rows("user_roles?select=role,organization_id&user_id=eq." + actor) == [{"role": "admin", "organization_id": lab}], "administrator-only role")
        departments = rows("departments?select=slug,organization_id&organization_id=eq." + lab)
        check(len(departments) == 3 and {d["slug"] for d in departments} == {"wet-chemistry", "instrumentation", "microbiology"}
              and all(d["organization_id"] == lab for d in departments), "exact environmental starter departments")
        check(any(p["pack_id"] == "environmental" for p in rows("lab_starter_packs?select=pack_id&organization_id=eq." + lab)), "selected starter pack persisted")
        check(bool(rows("lab_matrices?select=code&organization_id=eq." + lab)), "starter matrices installed")
        return lab, jwt

    def start(browser, address, name, slug):
        browser.go(ORIGIN + "/register-lab")
        browser.fill("#register-full-name", "CI Browser Founder")
        browser.fill("#register-email", address)
        browser.fill("#register-password", password)
        browser.button("Next")
        browser.fill("#register-lab-name", name)
        browser.fill("#register-slug", slug)
        browser.button("Next")
        browser.click("//button[.//span[normalize-space(.)='Environmental Laboratory']]", "xpath")
        browser.button("Register Laboratory")

    check(account_count(email) == account_count(second) == "0", "fresh synthetic accounts")
    first_name, first_slug = "CI Browser Environmental Lab", "ci-browser-environmental"
    with Browser() as browser:
        start(browser, email, first_name, first_slug)
        browser.expect_text("Your laboratory and selected starter departments have been created.")
        browser.click("//a[normalize-space(.)='Open laboratory']", "xpath")
        browser.element("#nav-projects")
        wait_for(lambda: browser.path() != "/register-lab", "registered workspace opens")
        first_lab, first_jwt = verify_workspace(email, first_name, first_slug)
        # Exercise the real Configuration navigation and department lifecycle
        # on the registered admin, not a combined-role or service account.
        browser.click("#nav-configuration")
        wait_for(lambda: browser.path() == "/config/departments", "Configuration opens Departments")
        browser.expect_text("Department Management")
        browser.expect_text("Wet Chemistry")
        browser.button("Add Department")
        browser.fill('input[placeholder="e.g. Wet Chemistry"]', "CI Temporary Department")
        browser.fill('input[placeholder="e.g. Heavy Metals, Hydrocarbons, Organics"]', "Synthetic group")
        browser.button("Create")
        browser.expect_text("CI Temporary Department")
        def department_row(slug):
            code, data = request("/rest/v1/departments?select=id,name,slug,is_active,organization_id,analyte_groups&slug=eq." + slug, jwt=first_jwt)
            check(code == 200 and isinstance(data, list), "administrator department read")
            return data
        created = department_row("ci-temporary-department")
        check(len(created) == 1 and created[0]["organization_id"] == first_lab and created[0]["is_active"]
              and created[0]["analyte_groups"] == [{"key":"synthetic_group","label":"Synthetic group"}], "exact department persisted")
        browser.click('button[aria-label="Edit CI Temporary Department"]')
        browser.fill('input[placeholder="e.g. Wet Chemistry"]', "CI Renamed Department")
        browser.button("Update")
        browser.expect_text("CI Renamed Department")
        renamed = department_row("ci-renamed-department")
        check(len(renamed) == 1 and renamed[0]["id"] == created[0]["id"] and department_row("ci-temporary-department") == [], "rename preserves department identity")
        browser.click("//tr[.//span[normalize-space(.)='CI Renamed Department']]//button[normalize-space(.)='Deactivate']", "xpath")
        browser.command("POST", "/alert/accept", {})
        browser.element("//tr[.//span[normalize-space(.)='CI Renamed Department']]//button[normalize-space(.)='Reactivate']", "xpath")
        deactivated = department_row("ci-renamed-department")
        check(len(deactivated) == 1 and deactivated[0]["id"] == created[0]["id"] and deactivated[0]["is_active"] is False, "deactivation preserves historical identity")
        print("Configuration opened Departments; actual create, rename and deactivate verified against authenticated persisted rows.", flush=True)
    check(account_count(email) == "1", "one new founder account")
    print("Browser wizard created a laboratory, exact administrator, three departments and selected starter data.", flush=True)

    second_name, second_slug = "CI Browser Second Lab", "ci-browser-second"
    with Browser() as browser:
        start(browser, second, second_name, first_slug)
        browser.expect_text("That laboratory web name is already in use. Choose a different one.")
        check(account_count(second) == "0", "duplicate slug created no auth account")
        browser.button("Back")
        browser.fill("#register-slug", second_slug)
        browser.button("Next")
        browser.button("Register Laboratory")
        browser.expect_text("Your laboratory and selected starter departments have been created.")
    second_lab, second_jwt = verify_workspace(second, second_name, second_slug)
    check(second_lab != first_lab and account_count(second) == "1", "duplicate recovery created exactly one separate workspace")
    for jwt, other in ((first_jwt, second_lab), (second_jwt, first_lab)):
        code, data = request("/rest/v1/departments?select=id&organization_id=eq." + other, jwt=jwt)
        check(code == 200 and data == [], "new laboratories isolated")
    print("Duplicate web name refused before signup; corrected wizard recovered and created exactly one independent laboratory.", flush=True)


if __name__ == "__main__":
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit("Local registration browser failed: " + str(exc) + " at " + exc.operation)
    except Exception as exc:
        raise SystemExit("Local registration verification failed: " + type(exc).__name__)
