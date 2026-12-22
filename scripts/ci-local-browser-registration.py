#!/usr/bin/env python3
"""Browser registration and duplicate-slug recovery on the disposable CI stack."""
import json
import base64
import struct
import tempfile
import zlib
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

    def request(path, body=None, jwt=None, method=None, representation=False):
        headers = {"apikey": key, "Content-Type": "application/json"}
        if jwt:
            headers["Authorization"] = "Bearer " + jwt
        if representation:
            headers["Prefer"] = "return=representation"
        req = Request(api + path, data=None if body is None else json.dumps(body).encode(), headers=headers, method=method)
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
        mapping = {d["slug"]: d["id"] for d in rows("departments?select=id,slug&organization_id=eq." + lab)}
        starter_parameters = rows("parameters?select=lab_section,department_id&organization_id=eq." + lab)
        check(bool(starter_parameters) and all(p["department_id"] == mapping[p["lab_section"].replace("_", "-")] for p in starter_parameters),
              "fresh starter catalogue belongs to the actual standard departments")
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
        browser.go(ORIGIN + "/register-lab")
        browser.fill("#register-full-name", "CI Browser Founder")
        browser.fill("#register-email", email)
        for weak in ("password", "12345678", "Abcd-23456789!"):
            browser.fill("#register-password", weak)
            browser.button("Next")
            browser.expect_text("Password must be at least 15 characters" if len(weak) == 14 else "Choose a less common password")
            check(account_count(email) == "0", "weak registration created no account")
        start(browser, email, first_name, first_slug)
        browser.expect_text("Your laboratory and selected starter departments have been created.")
        browser.click("//a[normalize-space(.)='Open laboratory']", "xpath")
        browser.element("#nav-projects")
        wait_for(lambda: browser.path() != "/register-lab", "registered workspace opens")
        first_lab, first_jwt = verify_workspace(email, first_name, first_slug)
        # A newly registered founder has an asynchronous, modal Joyride tour.
        # Complete its actual skip action before testing the workspace below;
        # otherwise the delayed overlay can intercept unrelated row controls.
        def founder_tour_status():
            code, data = request("/rest/v1/profiles?select=has_completed_tour&organization_id=eq." + first_lab, jwt=first_jwt)
            check(code == 200 and isinstance(data, list) and len(data) == 1, "founder tour state")
            return data[0]["has_completed_tour"] is True
        if not founder_tour_status():
            browser.button("Skip Tour")
            wait_for(founder_tour_status, "founder tour dismissal persisted")
        wait_for(lambda: browser.command("POST", "/execute/sync", {"args": [], "script":
            "return !document.querySelector('.react-joyride__overlay');"}), "welcome overlay removed")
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
        # Wait for the modal's exit animation and refreshed register, then
        # reacquire the actual row action on each retry (React may replace it).
        def dialog_closed():
            return browser.command("POST", "/execute/sync", {"args": [], "script":
                "return !document.querySelector('[role=dialog]') && getComputedStyle(document.body).pointerEvents !== 'none';"})
        def fresh_click(selector, using="css selector"):
            def attempt():
                ident = browser.element(selector, using)
                browser.command("POST", "/execute/sync", {"args": [{"element-6066-11e4-a52e-4f735466cecf": ident}], "script":
                    "if(arguments[0].tagName!=='OPTION')arguments[0].scrollIntoView({block:'center',inline:'nearest'});"})
                return browser._click(ident)
            try:
                wait_for(attempt, "fresh click failed: " + selector)
            except AssertionError:
                # Synthetic local fixture only; log hit-test structure, not DOM
                # text, credentials, session identifiers or response bodies.
                ident = browser.element(selector, using)
                print("Click target geometry:", browser.command("POST", "/execute/sync", {
                    "args": [{"element-6066-11e4-a52e-4f735466cecf": ident}], "script":
                    "const e=arguments[0],r=e.getBoundingClientRect(),h=document.elementFromPoint(r.x+r.width/2,r.y+r.height/2);return {rect:[r.x,r.y,r.width,r.height],hit:h?.tagName,hitClass:typeof h?.className==='string'?h.className:'',tour:!!document.querySelector('.react-joyride__overlay'),dialog:!!document.querySelector('[role=dialog]')};"
                }), flush=True)
                raise
        wait_for(dialog_closed, "department create dialog fully closed")
        fresh_click('button[aria-label="Edit CI Temporary Department"]')
        browser.fill('input[placeholder="e.g. Wet Chemistry"]', "CI Renamed Department")
        browser.button("Update")
        browser.expect_text("CI Renamed Department")
        renamed = department_row("ci-renamed-department")
        check(len(renamed) == 1 and renamed[0]["id"] == created[0]["id"] and department_row("ci-temporary-department") == [], "rename preserves department identity")
        wait_for(dialog_closed, "department edit dialog fully closed")
        fresh_click("//tr[.//span[normalize-space(.)='CI Renamed Department']]//button[normalize-space(.)='Deactivate']", "xpath")
        browser.command("POST", "/alert/accept", {})
        browser.element("//tr[.//span[normalize-space(.)='CI Renamed Department']]//button[normalize-space(.)='Reactivate']", "xpath")
        deactivated = department_row("ci-renamed-department")
        check(len(deactivated) == 1 and deactivated[0]["id"] == created[0]["id"] and deactivated[0]["is_active"] is False, "deactivation preserves historical identity")
        print("Configuration opened Departments; actual create, rename and deactivate verified against authenticated persisted rows.", flush=True)
        # Seed only a disposable, explicitly identified catalogue and project;
        # create and apply the reusable test package through the real UI.
        wet = department_row("wet-chemistry")
        check(len(wet) == 1 and wet[0]["organization_id"] == first_lab and wet[0]["is_active"], "active synthetic laboratory department")
        # Renaming a standard display label must not replace its starter key.
        fresh_click('button[aria-label="Edit Wet Chemistry"]')
        browser.fill('input[placeholder="e.g. Wet Chemistry"]', "CI Renamed Wet Chemistry")
        browser.button("Update")
        browser.expect_text("CI Renamed Wet Chemistry")
        wait_for(dialog_closed, "standard department rename saved")
        renamed_wet = department_row("wet-chemistry")
        check(len(renamed_wet) == 1 and renamed_wet[0]["id"] == wet[0]["id"]
              and renamed_wet[0]["name"] == "CI Renamed Wet Chemistry"
              and department_row("ci-renamed-wet-chemistry") == [], "standard display rename preserves starter identity")
        fresh_click('button[aria-label="Edit CI Renamed Wet Chemistry"]')
        browser.fill('input[placeholder="e.g. Wet Chemistry"]', "Wet Chemistry")
        browser.button("Update")
        wait_for(dialog_closed, "standard department display name restored")
        restored_wet = department_row("wet-chemistry")
        check(len(restored_wet) == 1 and restored_wet[0]["id"] == wet[0]["id"]
              and restored_wet[0]["name"] == "Wet Chemistry", "restored name preserves standard identity")
        print("Standard department display rename and stable starter slug verified.", flush=True)
        dept = wet[0]["id"]
        check(all(re.fullmatch(r"[0-9a-f-]{36}", value) for value in (first_lab, dept)), "fixture identifiers")
        project_id = "f1801000-0000-4000-8000-000000000002"
        parameter_id = "f1801000-0000-4000-8000-000000000004"
        config_id = "f1801000-0000-4000-8000-000000000005"
        fixture_sql = """
BEGIN;
INSERT INTO public.clients(id,name,organization_id) VALUES
 ('f1801000-0000-4000-8000-000000000001','CI Package Client',:'lab');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 (:'project','CI-PKG','CI Package Project','f1801000-0000-4000-8000-000000000001',:'lab');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f1801000-0000-4000-8000-000000000003','CI-PKG-M','Synthetic package method','Laboratory',:'lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type) VALUES
 (:'parameter','CI Package Analyte','PKG-A','wet_chemistry','Synthetic',:'dept',:'lab','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 (:'config',:'parameter','surface_water','f1801000-0000-4000-8000-000000000003','mg/L',0.1,0.5,2,:'lab');
INSERT INTO public.lab_matrices(organization_id,code,label) VALUES (:'lab','ci_unconfigured','CI Unconfigured Matrix');
COMMIT;
"""
        subprocess.run(["docker", "exec", "-i", container, "sh", "-c",
                        'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', "sh",
                        "psql", "-X", "-w", "-h", "/var/run/postgresql", "-U", "supabase_admin",
                        "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-qAt",
                        "-v", "lab=" + first_lab, "-v", "dept=" + dept,
                        "-v", "project=" + project_id, "-v", "parameter=" + parameter_id,
                        "-v", "config=" + config_id],
                       input=fixture_sql, text=True, check=True, timeout=30, stdout=subprocess.DEVNULL)
        def admin_rows(path):
            code, data = request("/rest/v1/" + path, jwt=first_jwt)
            check(code == 200 and isinstance(data, list), "package administrator data")
            return data
        def select_native(selector, value):
            # Interact with the visible native control, not its browser popup:
            # ChromeDriver option clicks in nested dialogs can return before
            # the selection is committed. Drive the normal DOM change event
            # and verify both the exact selection and downstream persisted data.
            def choose():
                ident = browser.element(selector)
                return browser.command("POST", "/execute/sync", {
                    "args": [{"element-6066-11e4-a52e-4f735466cecf": ident}, value],
                    "script": """
                      const [select,value] = arguments;
                      if(select.tagName !== 'SELECT' || select.disabled ||
                         !Array.from(select.options).some(o=>o.value===value&&!o.disabled)) return false;
                      select.scrollIntoView({block:'center',inline:'nearest'});
                      if(select.value!==value) {
                        Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype,'value').set.call(select,value);
                        select.dispatchEvent(new Event('input',{bubbles:true}));
                        select.dispatchEvent(new Event('change',{bubbles:true}));
                      }
                      return select.value===value;
                    """
                })
            wait_for(choose, "available exact option " + selector)
            wait_for(lambda: browser.command("GET", "/element/" + browser.element(selector) + "/property/value") == value,
                     "selected exact option " + selector)

        browser.go(ORIGIN + "/config/departments")
        browser.expect_text("Test packages")
        browser.fill("#package-name", "CI Surface Water Package")
        select_native("#package-department", dept)
        select_native("#package-matrix", "surface_water")
        browser.click('input[aria-label="Include CI Package Analyte / CI-PKG-M"]')
        browser.button("Create test package")
        browser.expect_text("Test package created")
        package = admin_rows("test_packages?select=id,department_id,matrices,organization_id&name=eq.CI%20Surface%20Water%20Package")
        check(len(package) == 1 and package[0]["department_id"] == dept and package[0]["matrices"] == ["surface_water"]
              and package[0]["organization_id"] == first_lab, "exact package persisted")
        check(admin_rows("test_package_parameters?select=parameter_id&test_package_id=eq." + package[0]["id"]) == [{"parameter_id": parameter_id}],
              "exact reusable member")
        browser.go(ORIGIN + "/samples")
        browser.button("Register Samples")
        browser.click('button[aria-label="Registration project"]')
        browser.click("//*[(@role='option') and contains(normalize-space(.),'CI Package Project')]", "xpath")
        browser.button("Generate Series")
        browser.fill('input[placeholder="e.g. SW, GW, WW, SL, SD"]', "PKG")
        browser.fill("#sample-series-count", "1")
        browser.button("Generate 1 Sample")
        # Explicitly set the sample's matrix rather than assuming the
        # laboratory's default matrix matches the package fixture.
        fresh_click('button[aria-label="Sample 1 matrix"]')
        fresh_click("//*[(@role='option') and normalize-space(.)='Surface Water']", "xpath")
        browser.expect_text("Apply a saved test package")
        select_native("#package-registration-matrix", "surface_water")
        select_native("#package-registration-choice", package[0]["id"])
        browser.expect_text("CI Package Analyte · CI-PKG-M · mg/L")
        wait_for(lambda: browser.command("GET", "/element/" + browser.element("//button[normalize-space(.)='Apply package tests']", "xpath") + "/enabled"), "resolved package ready")
        browser.button("Apply package tests")
        browser.expect_text("Assign Parameters (1 selected)")
        browser.button("Register 1 Sample(s)")
        browser.expect_text("1 sample(s) registered with their matrix-specific tests")
        samples = admin_rows("samples?select=id,field_id,matrix,organization_id&project_id=eq." + project_id)
        check(len(samples) == 1 and samples[0]["field_id"] == "PKG-001" and samples[0]["matrix"] == "surface_water"
              and samples[0]["organization_id"] == first_lab, "exact sample identity")
        check(admin_rows("results?select=parameter_config_id,status,organization_id&sample_id=eq." + samples[0]["id"])
              == [{"parameter_config_id": config_id, "status": "draft", "organization_id": first_lab}], "only exact resolved package test assigned")
        print("Actual admin browser: reusable test package created, resolved and applied to registered sample; exact tenant, member, matrix, method, unit and result assignment verified.", flush=True)

        # Exercise the existing workspace wizard after real sample registration.
        # Its previous multi-step implementation could install a pack and then
        # fail on the deliberately disabled destructive department replacement.
        dept_query = "departments?select=id,name,slug,is_active,organization_id,analyte_groups&order=id.asc"
        role_query = "user_roles?select=id,user_id,role,department_id,organization_id&order=id.asc"
        test_query = "results?select=id,parameter_config_id,status,organization_id&sample_id=eq." + samples[0]["id"]
        before_departments = admin_rows(dept_query)
        before_roles = admin_rows(role_query)
        before_tests = admin_rows(test_query)
        browser.go(ORIGIN + "/setup")
        browser.expect_text("Welcome to LabLogic")
        browser.button("Next")
        fresh_click("//button[.//h3[normalize-space(.)='Environmental Laboratory']]", "xpath")
        browser.button("Next")
        browser.fill("#tagline", "CI Existing Workspace")
        browser.button("Next")
        browser.button("Configure Workspace")
        browser.button("Confirm & Launch")
        wait_for(lambda: browser.path() != "/setup", "existing workspace configuration completed")
        browser.element("#nav-projects")
        check(admin_rows("lab_settings?select=setting_value&setting_key=eq.lab_tagline")
              == [{"setting_value":"CI Existing Workspace"}], "workspace setup committed exact requested settings")
        check(admin_rows(dept_query) == before_departments, "reapplying a starter preserves all departments, including inactive identities")
        check(admin_rows(role_query) == before_roles, "existing workspace setup preserves staff role identities")
        check(admin_rows(test_query) == before_tests, "existing workspace setup preserves registered analytical assignments")
        check(admin_rows("samples?select=id,field_id,matrix,organization_id&project_id=eq." + project_id) == samples,
              "existing workspace setup preserves registered samples")
        print("Actual existing workspace wizard completed atomically; exact settings, departments, roles, samples and analytical assignments verified.", flush=True)

        # The industry wizard must use the same stable identities as its
        # installer, even when an environmental workspace already exists.
        browser.go(ORIGIN + "/setup")
        browser.expect_text("Welcome to LabLogic")
        browser.button("Next")
        fresh_click("//button[.//h3[normalize-space(.)='Food & Beverage Laboratory']]", "xpath")
        browser.button("Next")
        browser.button("Next")
        browser.button("Configure Workspace")
        browser.button("Confirm & Launch")
        try:
            wait_for(lambda: browser.path() != "/setup", "industry workspace configuration completed")
        except AssertionError:
            # Capture only whether the known safe failure UI is present.
            print("Industry configuration conflict alert:", browser.command("POST", "/execute/sync", {
                "args": [], "script": "return document.body.innerText.includes('Starter references have unmapped legacy departments');"
            }), flush=True)
            raise
        check(admin_rows(dept_query) == before_departments, "industry setup retains existing standard and custom department identities")
        check(admin_rows(role_query) == before_roles and admin_rows(test_query) == before_tests,
              "industry setup retains existing role and analytical assignments")
        micro = next(d["id"] for d in before_departments if d["slug"] == "microbiology")
        pathogen = admin_rows("parameters?select=name,department_id,organization_id&name=eq.Salmonella%20Presence%2FAbsence&organization_id=eq." + first_lab)
        check(pathogen == [{"name":"Salmonella Presence/Absence","department_id":micro,"organization_id":first_lab}],
              "industry pathogen reference belongs to the exact pre-existing microbiology department")
        print("Actual industry wizard installed food references into existing standard department identities without moving records.", flush=True)

        # SMP-05: a real registered matrix with no tests must show the
        # configuration route and prevent an orphan sample from being saved.
        browser.go(ORIGIN + "/samples")
        browser.button("Register Samples")
        fresh_click('button[aria-label="Registration project"]')
        fresh_click("//*[(@role='option') and contains(normalize-space(.),'CI Package Project')]", "xpath")
        browser.button("Generate Series")
        browser.fill('input[placeholder="e.g. SW, GW, WW, SL, SD"]', "EMPTY")
        browser.fill("#sample-series-count", "1")
        browser.button("Generate 1 Sample")
        fresh_click('button[aria-label="Sample 1 matrix"]')
        fresh_click("//*[(@role='option') and normalize-space(.)='CI Unconfigured Matrix']", "xpath")
        browser.expect_text("No complete test configurations for CI Unconfigured Matrix.")
        check(browser.command("POST", "/execute/sync", {"args": [], "script":
            "return [...document.querySelectorAll('[role=dialog] button')].some(b=>b.textContent.trim()==='Register 1 Sample(s)'&&b.disabled) && !!document.querySelector('[role=dialog] a[href=\"/config/parameters?matrix=ci_unconfigured\"]');"}),
            "unconfigured matrix blocks registration and offers exact library route")
        check(admin_rows("samples?select=id,field_id,matrix,organization_id&project_id=eq." + project_id)==samples,
              "unconfigured matrix created no sample")
        check(admin_rows("results?select=parameter_config_id,status,organization_id&sample_id=eq." + samples[0]["id"])
              == [{"parameter_config_id": config_id, "status": "draft", "organization_id": first_lab}],
              "existing registered test unchanged")
        print("SMP-05: unconfigured custom matrix refused in actual browser with targeted library recovery route.", flush=True)

        # SMP-04: a new project receives all three independently selected
        # standard department tests in one real sample registration.
        standard = {d['slug']: d['id'] for d in admin_rows('departments?select=id,slug&organization_id=eq.' + first_lab)}
        check(all(s in standard for s in ('wet-chemistry','instrumentation','microbiology')), 'three standard departments available')
        three_project = 'f1304000-0000-4000-8000-000000000001'
        instrument_config = 'f1304000-0000-4000-8000-000000000004'
        micro_config = 'f1304000-0000-4000-8000-000000000005'
        three_sql = """
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'project','CI-THREE-DEPTS','CI Three Department Registration','f1801000-0000-4000-8000-000000000001',:'lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type) VALUES
 ('f1304000-0000-4000-8000-000000000002','CI Instrumental Test','CI3-I','instrumentation','Synthetic',:'instrument_dept',:'lab','numeric'),
 ('f1304000-0000-4000-8000-000000000003','CI Microbiology Test','CI3-M','microbiology','Synthetic',:'micro_dept',:'lab','cfu');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 (:'instrument_config','f1304000-0000-4000-8000-000000000002','surface_water','f1801000-0000-4000-8000-000000000003','mg/L',0.1,0.5,2,:'lab'),
 (:'micro_config','f1304000-0000-4000-8000-000000000003','surface_water','f1801000-0000-4000-8000-000000000003','CFU/100 mL',1,2,0,:'lab');
COMMIT;
"""
        subprocess.run(['docker','exec','-i',container,'sh','-c',
                        'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"','sh',
                        'psql','-X','-w','-h','/var/run/postgresql','-U','supabase_admin',
                        '-d','postgres','-v','ON_ERROR_STOP=1','-qAt','-v','lab='+first_lab,
                        '-v','project='+three_project,'-v','instrument_dept='+standard['instrumentation'],
                        '-v','micro_dept='+standard['microbiology'],'-v','instrument_config='+instrument_config,
                        '-v','micro_config='+micro_config],input=three_sql,text=True,check=True,timeout=30,stdout=subprocess.DEVNULL)
        browser.go(ORIGIN+'/samples')
        browser.button('Register Samples')
        fresh_click('button[aria-label="Registration project"]')
        fresh_click("//*[@role='option' and contains(normalize-space(.),'CI Three Department Registration')]",'xpath')
        browser.button('Generate Series')
        browser.fill('input[placeholder="e.g. SW, GW, WW, SL, SD"]','THREE')
        browser.fill('#sample-series-count','1')
        browser.button('Generate 1 Sample')
        fresh_click('button[aria-label="Sample 1 matrix"]')
        fresh_click("//*[@role='option' and normalize-space(.)='Surface Water']",'xpath')
        for test_id in (config_id,instrument_config,micro_config):
            browser.element('button[id="'+test_id+'"]')
            fresh_click('button[id="'+test_id+'"]')
            wait_for(lambda: browser.command('GET','/element/'+browser.element('button[id="'+test_id+'"]')+'/attribute/aria-checked')=='true','exact selected department test')
        browser.expect_text('Assign Parameters (3 selected)')
        browser.button('Register 1 Sample(s)')
        browser.expect_text('1 sample(s) registered with their matrix-specific tests')
        registered = admin_rows('samples?select=id,field_id,matrix,organization_id&project_id=eq.'+three_project)
        check(len(registered)==1 and registered[0]['field_id']=='THREE-001' and registered[0]['matrix']=='surface_water'
              and registered[0]['organization_id']==first_lab,'exact three-department sample identity')
        assigned = admin_rows('results?select=parameter_config_id,status,organization_id&sample_id=eq.'+registered[0]['id'])
        check(len(assigned)==3 and {v['parameter_config_id'] for v in assigned}=={config_id,instrument_config,micro_config}
              and all(v['status']=='draft' and v['organization_id']==first_lab for v in assigned),'all three exact departmental assignments persisted')
        print('SMP-04: actual sample registration with independently selected Wet Chemistry, Instrumentation and Microbiology tests verified.',flush=True)

        # A committed registration can lose its response. Never generate
        # new sample IDs for a retry of that physical specimen.
        browser.go(ORIGIN+'/samples')
        browser.button('Register Samples')
        fresh_click('button[aria-label="Registration project"]')
        fresh_click("//*[@role='option' and contains(normalize-space(.),'CI Three Department Registration')]",'xpath')
        browser.button('Generate Series')
        browser.fill('input[placeholder="e.g. SW, GW, WW, SL, SD"]','RECOVER')
        browser.fill('#sample-series-count','1')
        browser.button('Generate 1 Sample')
        fresh_click('button[aria-label="Sample 1 matrix"]')
        fresh_click("//*[@role='option' and normalize-space(.)='Surface Water']",'xpath')
        fresh_click('button[id="'+config_id+'"]')
        wait_for(lambda: browser.command('GET','/element/'+browser.element('button[id="'+config_id+'"]')+'/attribute/aria-checked')=='true','recovery test selected')
        browser.expect_text('Assign Parameters (1 selected)')
        browser.command('POST','/execute/sync',{'args':[],'script':"""
            const original = window.fetch;
            const probe = {payloads:[], statuses:[]};
            window.__ciRegistrationProbe=probe;
            window.__ciRegistrationRestore=()=>{window.fetch=original;};
            window.fetch=async function(input,init){
              const url=new URL(typeof input==='string'?input:input instanceof URL?input.href:input.url,location.href);
              if (!['127.0.0.1','localhost'].includes(url.hostname) ||
                  !url.pathname.endsWith('/rpc/register_samples_with_tests')) return original.call(this,input,init);
              probe.payloads.push(typeof init?.body==='string'?JSON.parse(init.body):null);
              const response=await original.call(this,input,init);
              probe.statuses.push(response.status);
              if(probe.statuses.length===1 && response.ok) throw new TypeError('Synthetic lost registration acknowledgement');
              return response;
            };
        """})
        try:
            browser.button('Register 1 Sample(s)')
            browser.expect_text('The registration request may have completed.')
            recovered=admin_rows('samples?select=id,sample_id,field_id,organization_id&project_id=eq.'+three_project+'&field_id=eq.RECOVER-001')
            check(len(recovered)==1 and recovered[0]['organization_id']==first_lab,'one committed recovery sample')
            browser.expect_text(recovered[0]['sample_id']+' — RECOVER-001')
            # Negative control: despite the committed first write, an exact
            # retry must fail atomically rather than create a new physical ID.
            browser.button('Retry exact registration')
            wait_for(lambda: browser.command('POST','/execute/sync',{'args':[],'script':'return window.__ciRegistrationProbe.statuses.length===2;'}),'exact retry returned')
            probe=browser.command('POST','/execute/sync',{'args':[],'script':'return window.__ciRegistrationProbe;'})
            check(probe['payloads'][0] is not None and probe['payloads'][0]==probe['payloads'][1]
                  and probe['statuses'][0]==200 and probe['statuses'][1]>=400,'exact retry refused, original payload preserved')
            check(admin_rows('samples?select=id,sample_id,field_id,organization_id&project_id=eq.'+three_project+'&field_id=eq.RECOVER-001')==recovered,
                  'no duplicated physical registration')
            check(admin_rows('results?select=parameter_config_id,status,organization_id&sample_id=eq.'+recovered[0]['id'])
                  ==[{'parameter_config_id':config_id,'status':'draft','organization_id':first_lab}],'only original exact assignment retained')
            wait_for(lambda: browser.command('GET','/element/'+browser.element("//button[normalize-space(.)='Close and check register']",'xpath')+'/enabled'),'recovery dialog ready')
            browser.button('Close and check register')
            browser.button('Register Samples')
            browser.expect_text(recovered[0]['sample_id']+' — RECOVER-001')
            browser.button('I checked the sample register; start a new registration')
            browser.element('button[aria-label="Registration project"]')
            browser.button('Cancel')
            print('SMP-06/UX-01: actual committed-but-disconnected registration preserved exact physical IDs, refused duplicate retry, retained single assignment and required explicit recovery.',flush=True)
        finally:
            browser.command('POST','/execute/sync',{'args':[],'script':'window.__ciRegistrationRestore?.();delete window.__ciRegistrationProbe;delete window.__ciRegistrationRestore;'})


        # CFG-05/09/11: configure one parameter for two additional matrices in
        # the real browser. Invalid entries cannot partially save; the original
        # assigned surface-water configuration must remain unchanged.
        browser.go(ORIGIN + "/config/parameters")
        browser.expect_text("Parameter Library")
        browser.fill('input[aria-label="Search parameters"]', "CI Package Analyte")
        browser.button("Add Configuration")
        browser.expect_text("Select a parameter before entering its reporting unit and limits.")
        check(browser.command("POST", "/execute/sync", {
            "args": [], "script": "return !document.querySelector('[role=dialog] input[name=mdl]') && !document.querySelector('[role=dialog] input[name=canonical_unit]');"
        }), "limits and unit hidden until parameter chosen")
        browser.button("Cancel")
        def config_rows():
            return admin_rows("parameter_configs?select=id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id&parameter_id=eq." + parameter_id + "&order=matrix")
        original_config = config_rows()
        check(len(original_config) == 1 and original_config[0]["id"] == config_id, "one preexisting assigned configuration")
        wait_for(dialog_closed, "cancelled configuration dialog fully closed")
        fresh_click('button[aria-label="Configure multiple matrices for CI Package Analyte"]')
        browser.expect_text("Configure matrices — CI Package Analyte")
        method_id = "f1801000-0000-4000-8000-000000000003"
        for matrix, mdl, loq, unit, places in (
            ("groundwater", "0.2", "0.1", "mg/L", "3"),
            ("sediment", "0.3", "0.9", "mg/kg", "2"),
        ):
            fieldset = 'fieldset[data-matrix="' + matrix + '"]'
            wait_for(lambda: browser.command("GET", "/element/" + browser.element(fieldset + ' input[type=checkbox]') + "/enabled"), "matrix ready")
            browser.click(fieldset + ' input[type=checkbox]')
            select_native(fieldset + ' select[name=method_id]', method_id)
            for field, value in (("canonical_unit", unit), ("mdl", mdl), ("loq", loq), ("decimal_places", places)):
                browser.fill(fieldset + ' input[name="' + field + '"]', value)
        check(browser.command("POST", "/execute/sync", {
            "args": [], "script": "return !document.querySelector('fieldset[data-matrix=surface_water]');"
        }), "assigned matrix unavailable for duplicate creation")
        browser.button("Save 2 configurations")
        browser.expect_text("LOQ must be at least MDL.")
        check(config_rows() == original_config, "invalid LOQ prevents all writes")
        gw = 'fieldset[data-matrix="groundwater"]'
        browser.fill(gw + ' input[name=loq]', "0.6")
        browser.fill(gw + ' input[name=mdl]', "-0.2")
        browser.button("Save 2 configurations")
        browser.expect_text("MDL cannot be negative.")
        check(config_rows() == original_config, "negative MDL prevents all writes")
        browser.fill(gw + ' input[name=mdl]', "0.2")
        browser.button("Save 2 configurations")
        wait_for(lambda: len(config_rows()) == 3, "both new configurations persisted")
        configured = {row["matrix"]: row for row in config_rows()}
        check(configured["surface_water"] == original_config[0], "assigned configuration preserved exactly")
        for matrix, mdl, loq, unit, places in (("groundwater", 0.2, 0.6, "mg/L", 3), ("sediment", 0.3, 0.9, "mg/kg", 2)):
            row = configured[matrix]
            check(row["method_id"] == method_id and row["organization_id"] == first_lab
                  and row["mdl"] == mdl and row["loq"] == loq and row["canonical_unit"] == unit
                  and row["decimal_places"] == places, "exact per-matrix configuration " + matrix)
        browser.go(ORIGIN + "/config/parameters")
        browser.fill('input[aria-label="Search parameters"]', "CI Package Analyte")
        gw_row = "//tr[.//span[normalize-space(.)='CI Package Analyte'] and .//td[normalize-space(.)='Groundwater']]"
        fresh_click(gw_row + "//button[normalize-space(.)='Edit limits']", "xpath")
        browser.expect_text("Edit Parameter Configuration")
        # Replacing a pre-populated controlled numeric input with WebDriver
        # clear/send_keys can desynchronise the DOM and React form state.
        # Drive the native input event, verify the visible value, then require
        # the same authenticated browser save and exact persisted row.
        def replace_edit_limit(name, value):
            selector = '[role=dialog] input[name="' + name + '"]'
            def replace():
                ident = browser.element(selector)
                return browser.command("POST", "/execute/sync", {
                    "args": [{"element-6066-11e4-a52e-4f735466cecf": ident}, value],
                    "script": """
                      const [input,value] = arguments;
                      if(input.disabled || input.readOnly || input.type !== 'number') return false;
                      input.focus();
                      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(input,value);
                      input.dispatchEvent(new Event('input',{bubbles:true}));
                      input.dispatchEvent(new Event('change',{bubbles:true}));
                      input.blur();
                      return input.value===value && input.validity.valid;
                    """
                })
            wait_for(replace, "replace exact visible limit " + name)
            wait_for(lambda: browser.command("GET", "/element/" + browser.element(selector) + "/property/value") == value,
                     "edited limit displayed " + name)
        replace_edit_limit("mdl", "0.24")
        replace_edit_limit("loq", "0.7")
        browser.button("Save configuration")
        try:
            wait_for(lambda: any(row["id"] == configured["groundwater"]["id"] and row["mdl"] == 0.24 and row["loq"] == 0.7
                                 for row in config_rows()), "edited limits persist on the same unassigned configuration")
        except (AssertionError, SystemExit):
            print("Synthetic edit dialog diagnostic:", browser.text()[-5000:], flush=True)
            print("Synthetic configuration rows after edit:", config_rows(), flush=True)
            raise
        wait_for(lambda: browser.command("POST", "/execute/sync", {
            "args": [gw_row], "script": "const r=document.evaluate(arguments[0],document,null,XPathResult.FIRST_ORDERED_NODE_TYPE,null).singleNodeValue;return !!r&&r.innerText.includes('0.24')&&r.innerText.includes('0.7');"
        }), "updated limits visible in actual parameter register")
        after_edit = {row["matrix"]: row for row in config_rows()}
        check(after_edit["surface_water"] == original_config[0] and after_edit["sediment"] == configured["sediment"],
              "edit preserved other matrix configurations")
        print("Actual browser: multi-matrix configuration, invalid-batch refusal, existing matrix exclusion and exact limit editing verified.", flush=True)
        # CFG-06: create an APHA-labelled synthetic method through the actual
        # form. The numbers below test persistence, not an approved SOP.
        browser.go(ORIGIN + '/config/methods')
        browser.expect_text('Methods Library')
        fresh_click("//button[normalize-space(.)='Add Method']", 'xpath')
        browser.expect_text('Add New Method')
        browser.fill('[role=dialog] input[name="code"]','APHA 4500 CI')
        browser.fill('[role=dialog] input[name="name"]','Synthetic APHA 4500 persistence test')
        fresh_click("//button[normalize-space(.)='Create Method']", 'xpath')
        wait_for(dialog_closed, 'APHA method created')
        method_rows = admin_rows('methods?select=id,code,organization,organization_id&code=eq.APHA%204500%20CI')
        check(len(method_rows)==1 and method_rows[0]['organization']=='APHA'
              and method_rows[0]['organization_id']==first_lab, 'exact synthetic APHA method')
        apha_method = method_rows[0]['id']
        # CFG-04/06/13/22: create an actual parameter in the compact layout, then
        # navigate from the configuration dialog to the real methods library.
        old_rect = browser.command('GET', '/window/rect')
        try:
            browser.command('POST', '/window/rect', {'width':480, 'height':900})
            browser.go(ORIGIN + '/config/parameters')
            browser.expect_text('Parameter Library')
            fresh_click("//button[normalize-space(.)='Add Parameter']", 'xpath')
            browser.expect_text('Add New Parameter')
            check(browser.command('POST', '/execute/sync', {'args':[], 'script':
                "const d=document.querySelector('[role=dialog]');if(!d)return false;const r=d.getBoundingClientRect();return innerWidth<=550&&r.left>=-1&&r.right<=innerWidth+1&&d.scrollHeight>=d.clientHeight;"}),
                'parameter form fits compact viewport with scrollable content')
            for name, value in [('name','CI Compact Analyte'),('abbreviation','CIC-A'),
                                ('analyte_group','Synthetic compact group'),('cas_number','CI-CAS-001')]:
                browser.fill('[role=dialog] input[name="'+name+'"]', value)
            select_native('[role=dialog] select[name="department_id"]', dept)
            select_native('[role=dialog] select[name="configs.0.matrix"]', 'surface_water')
            select_native('[role=dialog] select[name="configs.0.method_id"]', apha_method)
            for name,value in [('canonical_unit','mg/L'),('mdl','0.13'),('loq','0.39'),
                               ('min_value','0'),('max_value','100')]:
                browser.fill('[role=dialog] input[name="configs.0.'+name+'"]',value)
            fresh_click("//button[normalize-space(.)='Create Parameter & Matrices']", 'xpath')
            wait_for(dialog_closed, 'compact create form closed after save')
            created_parameter = admin_rows('parameters?select=id,name,abbreviation,analyte_group,lab_section,department_id,result_type,cas_number,organization_id&name=eq.CI%20Compact%20Analyte')
            check(len(created_parameter)==1, 'one compact parameter persisted')
            new_param = created_parameter[0]
            check({k:v for k,v in new_param.items() if k!='id'} == {
                'name':'CI Compact Analyte','abbreviation':'CIC-A','analyte_group':'Synthetic compact group',
                'lab_section':'wet_chemistry','department_id':dept,'result_type':'numeric','cas_number':'CI-CAS-001','organization_id':first_lab},
                'all entered parameter fields and exact tenant persisted')
            configs = admin_rows('parameter_configs?select=id,matrix,method_id,canonical_unit,mdl,loq,min_value,max_value,decimal_places,organization_id&parameter_id=eq.'+new_param['id'])
            check(len(configs)==1 and [{k:v for k,v in c.items() if k!='id'} for c in configs] == [{'matrix':'surface_water','method_id':apha_method,'canonical_unit':'mg/L','mdl':0.13,'loq':0.39,
                               'min_value':0,'max_value':100,'decimal_places':2,'organization_id':first_lab}],
                  'exact compact parameter configuration persisted')
            browser.fill('input[aria-label="Search parameters"]','CI Compact Analyte')
            row = "//tr[.//span[normalize-space(.)='CI Compact Analyte']]"
            wait_for(lambda: browser.command('POST','/execute/sync',{'args':[row], 'script':
                "const r=document.evaluate(arguments[0],document,null,XPathResult.FIRST_ORDERED_NODE_TYPE,null).singleNodeValue;return !!r&&['CI-CAS-001','Synthetic compact group','Surface Water','APHA 4500 CI','0.13','0.39','mg/L'].every(s=>r.innerText.includes(s));"}),
                'actual compact library register displays saved fields')
            apha_config = configs[0]['id']
            # On compact screens, a success toast can cover the next action and
            # pause its own timeout while hovered. Exercise the real close control
            # instead of bypassing the browser hit test with a scripted click.
            close_toast = "//li[@data-sonner-toast and @data-visible='true']//button[@data-close-button]"
            if browser.command('POST','/execute/sync',{'args':[], 'script':
                "return !!document.querySelector('[data-sonner-toast][data-visible=true] [data-close-button]');"}):
                fresh_click(close_toast, 'xpath')
            fresh_click(row + "//button[normalize-space(.)='Edit limits']", 'xpath')
            browser.expect_text('Edit Parameter Configuration')
            replace_edit_limit("mdl", "0.14")
            replace_edit_limit("loq", "0.42")
            browser.button("Save configuration")
            wait_for(dialog_closed, 'APHA limits edited')
            edited = admin_rows('parameter_configs?select=id,matrix,method_id,canonical_unit,mdl,loq,min_value,max_value,decimal_places,organization_id&id=eq.'+apha_config)
            check(edited == [{**configs[0], 'mdl':0.14, 'loq':0.42}],
                  'same APHA configuration has exact updated limits')
            wait_for(lambda: browser.command('POST','/execute/sync',{'args':[row], 'script':
                "const r=document.evaluate(arguments[0],document,null,XPathResult.FIRST_ORDERED_NODE_TYPE,null).singleNodeValue;return !!r&&['APHA 4500 CI','0.14','0.42'].every(s=>r.innerText.includes(s));"}),
                'updated APHA method and limits displayed in library')
            fresh_click("//button[normalize-space(.)='Add Configuration']", 'xpath')
            browser.expect_text('Add Parameter Configuration')
            fresh_click("//a[normalize-space(.)='Manage methods']", 'xpath')
            wait_for(lambda: browser.path()=='/config/methods','direct method library route')
            browser.expect_text('Methods Library')
            browser.fill('input[aria-label="Search methods"]','APHA 4500 CI')
            browser.expect_text('Synthetic APHA 4500 persistence test')
            print('CFG-04/13/22: actual compact parameter creation, exact persisted configuration, library row and direct method navigation verified.',flush=True)
        finally:
            browser.command('POST','/window/rect',{'width':old_rect['width'],'height':old_rect['height']})
        # CFG-20: actual registered administrator edits all supported certificate
        # identity/contact fields. These names never imply an approval role.
        browser.go(ORIGIN + "/admin/users")
        browser.expect_text("Laboratory Settings")
        branding = [
            ("lab_name", "Laboratory Name", "CI Browser Branded Laboratory"),
            ("lab_address", "Address", "Synthetic laboratory address"),
            ("lab_accreditation", "Accreditation", "Synthetic accreditation label"),
            ("lab_manager_name", "Laboratory Manager", "Recorded synthetic manager"),
            ("lab_qa_contact_name", "QA Contact", "Recorded synthetic QA contact"),
        ]
        for setting, label, value in branding:
            selector = 'button[aria-label="Edit ' + label + '"]'
            wait_for(lambda: browser.command("GET", "/element/" + browser.element(selector) + "/enabled"), "setting editable")
            browser.click(selector)
            browser.fill("#lab-setting-" + setting, value)
            browser.click('button[aria-label="Save ' + label + '"]')
            wait_for(lambda: admin_rows("lab_settings?select=setting_value&setting_key=eq." + setting)
                     == [{"setting_value": value}], "exact persisted branding setting " + setting)
            wait_for(lambda: browser.command("POST", "/execute/sync", {"args":[selector], "script":
                     "const b=document.querySelector(arguments[0]);return !!b&&!b.disabled;"}), "branding save confirmed in UI")
        # Upload a fixed-size two-colour PNG through the real file input, not a
        # database shortcut. The server only receives bounded raw RGB pixels.
        raw_row = bytes((255, 0, 0)) * 120 + bytes((0, 0, 255)) * 120
        expected_logo = base64.b64encode(raw_row * 120).decode("ascii")
        def png_chunk(kind, payload):
            return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload) & 0xffffffff)
        with tempfile.NamedTemporaryFile(suffix=".png") as logo:
            logo.write(bytes.fromhex("89504e470d0a1a0a") +
                       png_chunk(b"IHDR", struct.pack(">IIBBBBB", 240, 120, 8, 2, 0, 0, 0)) +
                       png_chunk(b"IDAT", zlib.compress((b"\x00" + raw_row) * 120)) +
                       png_chunk(b"IEND", b""))
            logo.flush()
            ident = browser.element("#certificate-logo-file")
            browser.command("POST", "/element/" + ident + "/value", {"text": logo.name, "value": list(logo.name)})
            browser.expect_text("Logo change not saved.")
            browser.button("Save certificate logo")
            wait_for(lambda: admin_rows("lab_settings?select=setting_value&setting_key=eq.lab_certificate_logo_rgb")
                     == [{"setting_value": expected_logo}], "exact uploaded logo raster")
        browser.go(ORIGIN + "/admin/users")
        browser.expect_text("Certificate Logo")
        wait_for(lambda: browser.command("POST", "/execute/sync", {"args": [], "script":
                 "const c=document.querySelector('canvas[aria-label=\"Certificate logo preview\"]');"
                 "if(!c)return false;const x=c.getContext('2d');"
                 "return Array.from(x.getImageData(0,0,1,1).data).join(',')==='255,0,0,255'&&"
                 "Array.from(x.getImageData(239,0,1,1).data).join(',')==='0,0,255,255';"}),
                 "saved logo preview restored")
        browser.button("Remove certificate logo")
        browser.button("Save certificate logo")
        wait_for(lambda: admin_rows("lab_settings?select=setting_value&setting_key=eq.lab_certificate_logo_rgb")
                 == [{"setting_value": ""}], "explicit logo removal")
        browser.expect_text("No certificate logo configured.")
        browser.go(ORIGIN + "/admin/users")
        for _, _, value in branding:
            browser.expect_text(value)
        check(admin_rows("organizations?select=id,name,slug,accreditation&id=eq." + first_lab)
              == [{"id": first_lab, "name": branding[0][2], "slug": first_slug, "accreditation": branding[2][2]}],
              "authoritative laboratory identity persisted, slug unchanged")
        check(admin_rows("user_roles?select=role&organization_id=eq." + first_lab) == [{"role":"admin"}],
              "recorded contacts did not confer analytical approval roles")
        print("Actual admin browser: registered identity, address, accreditation and named contacts saved and reread; approval roles unchanged.", flush=True)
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


    # TEN-09: a shared search prefix exists in both independent laboratories.
    # An authenticated administrator creates a positive B fixture; the A
    # fixture already exists from the sample-registration rehearsal above.
    code, second_auth = request("/auth/v1/token?grant_type=password", {"email": second, "password": password})
    check(code == 200 and second_auth.get("access_token"), "fresh second administrator")
    second_actor, second_jwt = second_auth["user"]["id"], second_auth["access_token"]
    second_client = "f1802000-0000-4000-8000-000000000001"
    second_project = "f1802000-0000-4000-8000-000000000002"
    code, _ = request("/rest/v1/clients", {"id": second_client, "name": "Synthetic Second Tenant Client",
        "organization_id": second_lab, "created_by": second_actor}, jwt=second_jwt)
    check(code == 201, "second tenant client")
    code, _ = request("/rest/v1/projects", {"id": second_project, "code": "CI-PKG-B",
        "title": "Second Tenant Search Fixture", "client_id": second_client,
        "organization_id": second_lab, "created_by": second_actor, "status": "active"}, jwt=second_jwt)
    check(code == 201, "second tenant active project")
    code, a_projects = request("/rest/v1/projects?select=code&code=eq.CI-PKG", jwt=first_jwt)
    check(code == 200 and a_projects == [{"code": "CI-PKG"}], "first tenant positive search fixture")
    code, b_projects = request("/rest/v1/projects?select=code&status=eq.active", jwt=second_jwt)
    check(code == 200 and b_projects == [{"code": "CI-PKG-B"}], "second tenant exact active-project count")
    # TEN-01 / SEC-02: prove the other laboratory cannot read existing
    # foreign rows using authenticated API requests, not an empty mock. The
    # actual approved role matrix and write/delete sweep remain separate.
    public_tenant_tables = (
        "audit_logs", "calculation_rule_configs", "clients", "compliance_documents",
        "departments", "lab_settings", "methods", "notifications",
        "parameter_configs", "parameters", "pending_invitations", "profiles",
        "projects", "result_calculation_provenance", "result_approval_snapshots",
        "report_refresh_signals", "results", "samples", "lab_matrices",
        "lab_starter_packs", "test_package_parameters", "test_packages",
        "user_roles", "validation_errors", "validation_rule_configs",
    )
    # At least these Lab A tables contain actual persisted fixtures and are
    # normally readable by its administrator. Never let an authorization error
    # or a missing relation count as a successful positive control.
    seeded_a = ("clients", "departments", "methods", "parameters",
                "parameter_configs", "profiles", "projects", "samples",
                "results", "lab_matrices", "lab_starter_packs", "user_roles")
    for table in seeded_a:
        code, rows = request("/rest/v1/" + table + "?select=organization_id&organization_id=eq." + first_lab,
                             jwt=first_jwt)
        check(code == 200 and isinstance(rows, list) and len(rows) > 0
              and all(row["organization_id"] == first_lab for row in rows),
              "Lab A positive tenant control: " + table)
    for actor_jwt, foreign_lab in ((first_jwt, second_lab), (second_jwt, first_lab)):
        code, own_auth = request("/auth/v1/user", jwt=actor_jwt)
        check(code == 200 and own_auth.get("id"), "authenticated tenant sweep")
        for table in public_tenant_tables:
            code, rows = request("/rest/v1/" + table + "?select=organization_id&organization_id=eq." + foreign_lab,
                                 jwt=actor_jwt)
            check((code == 200 and rows == []) or (code == 403 and table not in seeded_a),
                  "cross-laboratory read refused: " + table)
        code, rows = request("/rest/v1/organizations?select=id&id=eq." + foreign_lab, jwt=actor_jwt)
        check(code == 200 and rows == [], "foreign organization row hidden")
    print("SEC-02 partial: authenticated administrator foreign-row read sweep across 25 tenant tables and organization identity; positive seeded controls verified.", flush=True)

    with Browser() as browser:
        browser.go(ORIGIN + "/auth")
        browser.fill("#login-email", second)
        browser.fill("#login-password", password)
        browser.button("Sign In")
        wait_for(lambda: browser.path() != "/auth", "second administrator signed in")
        browser.go(ORIGIN + "/")
        def second_tour_status():
            code, rows = request("/rest/v1/profiles?select=has_completed_tour&id=eq." + second_actor, jwt=second_jwt)
            check(code == 200 and len(rows) == 1, "second administrator tour state")
            return rows[0]["has_completed_tour"] is True
        if not second_tour_status():
            browser.button("Skip Tour")
            wait_for(second_tour_status, "second administrator tour dismissal persisted")
        wait_for(lambda: browser.command("POST", "/execute/sync", {"args": [], "script":
            "return !document.querySelector('.react-joyride__overlay');"}), "second tenant overlay removed")
        def metric(label, value):
            return browser.command("POST", "/execute/sync", {"args": [label, value], "script":
                "const t=[...document.querySelectorAll('[aria-label=\\\"Current workflow totals\\\"] dt')].find(d=>d.textContent.trim()===arguments[0]);"
                "return !!t&&t.nextElementSibling?.textContent.trim()===arguments[1];"})
        wait_for(lambda: metric("Active projects", "1") and metric("Pending samples", "0") and metric("Completed samples", "0"),
                 "second tenant exact dashboard metrics")
        browser.fill('input[aria-label="Search samples and projects"]', "CI-PKG")
        browser.expect_text("Second Tenant Search Fixture")
        wait_for(lambda: browser.command("POST", "/execute/sync", {"args": [], "script":
            "const items=[...document.querySelectorAll('[cmdk-item]')];return items.length===1&&items[0].innerText.includes('CI-PKG-B')&&!items[0].innerText.includes('CI Package Project');"}),
            "second tenant exact shared-prefix search result")
        browser.go(ORIGIN + "/projects")
        browser.expect_text("Second Tenant Search Fixture")
        check("CI Package Project" not in browser.text(), "first tenant project not in second project register")
        # TEN-01: load the actual protected screens and require known
        # populated/empty states before checking for foreign fixture text.
        foreign_markers = (
            "CI Package Project", "CI Package Client", "PKG-001",
            "CI Package Analyte", "Synthetic package method",
            "CI Unconfigured Matrix", "CI Browser Branded Laboratory",
            email, "Recorded synthetic QA contact",
        )
        def check_foreign_markers(route):
            page = browser.text()
            check(all(marker not in page for marker in foreign_markers),
                  "foreign fixture visible in Lab B: " + route)

        for route, ready in (
            ("/samples", "No samples found."),
            ("/review", "Second Tenant Search Fixture"),
            ("/reports", "Second Tenant Search Fixture"),
            ("/completed", "No completed projects"),
            ("/validations", "No warnings returned"),
            ("/audit", "Recorded events"),
            ("/config/departments", "Wet Chemistry"),
            ("/config/parameters", "Parameter and matrix register"),
            ("/config/methods", "Methods register"),
            ("/config/validations", "All rules"),
            ("/config/calculations", "All rules"),
            ("/config/matrices", "Depth Options by Matrix Type"),
            ("/admin/users", second),
        ):
            browser.go(ORIGIN + route)
            browser.expect_text(ready)
            check_foreign_markers(route)
        # Inspect each department's actual project selector. An unloaded
        # dropdown cannot satisfy the exact positive/negative control.
        for slug in ("wet-chemistry", "instrumentation", "microbiology"):
            route = "/results/" + slug
            browser.go(ORIGIN + route)
            browser.expect_text("Results Entry")
            browser.click('button[aria-label="Project"]')
            browser.expect_text("Second Tenant Search Fixture")
            wait_for(lambda: browser.command("POST", "/execute/sync", {"args": [], "script":
                "const items=[...document.querySelectorAll('[role=option]')];"
                "return items.length===1&&items[0].textContent.includes('CI-PKG-B')"
                "&&!items[0].textContent.includes('CI Package Project');"}),
                "second tenant exact department project list " + slug)
            check_foreign_markers(route)
        print("TEN-01: actual second-administrator navigation registers and three department selector isolation exercised.", flush=True)
    print("TEN-09: actual second-laboratory dashboard and shared-prefix search match its own persisted fixture only.", flush=True)

    # AUTH-03/06: one real unconfigured account and one absent account.
    outsider = "ci-browser-unconfigured@lablogic.test"
    code, registered = request("/auth/v1/signup", {"email": outsider, "password": password})
    check(code == 200 and registered.get("user", {}).get("id"), "fresh unconfigured test account")
    code, session = request("/auth/v1/token?grant_type=password", {"email": outsider, "password": password})
    check(code == 200 and session.get("access_token"), "unconfigured credential works")
    outsider_id, outsider_jwt = session["user"]["id"], session["access_token"]
    code, profile = request("/rest/v1/profiles?select=id,organization_id&id=eq." + outsider_id, jwt=outsider_jwt)
    check(code == 200 and profile == [{"id": outsider_id, "organization_id": None}], "no workspace assigned")
    for table in ("projects", "samples", "results", "clients", "departments", "lab_settings", "lab_matrices", "user_roles"):
        code, records = request("/rest/v1/" + table + "?select=organization_id", jwt=outsider_jwt)
        check(code == 200 and records == [], "unconfigured API cannot read " + table)
    with Browser() as browser:
        for address in (outsider, "ci-browser-absent@lablogic.test"):
            browser.go(ORIGIN + "/auth")
            browser.fill("#login-email", address)
            browser.fill("#login-password", "ci-wrong-only-Password-99")
            browser.button("Sign In")
            browser.expect_text("Invalid email or password. Please try again.")
            check(browser.path() == "/auth", "invalid credential remains at sign-in")
        browser.go(ORIGIN + "/auth")
        browser.fill("#login-email", outsider)
        browser.fill("#login-password", password)
        browser.button("Sign In")
        browser.expect_text("Workspace Not Configured")
        for route in ("/", "/projects", "/samples", "/results"):
            browser.go(ORIGIN + route)
            browser.expect_text("Workspace Not Configured")
            check(browser.command("POST", "/execute/sync", {"args": [], "script":
                "return !document.querySelector('#nav-projects')&&!document.querySelector('#global-search-bar');"}),
                "unconfigured user cannot see workspace navigation")
        browser.button("Sign Out")
        wait_for(lambda: browser.path() == "/auth", "unconfigured sign-out")
    print("AUTH-03/06: credential refusal parity and actual unconfigured workspace/API isolation verified.", flush=True)

    # AUTH-13/15, TEN-11, ROLE-05/AUTH-20: real invitation UI -> exact role
    # -> direct URL refusals. Reserve the invitation as its actual lab admin;
    # this disposable test intentionally does not contact a mail provider.
    invite_email = "ci-browser-invited-analyst@lablogic.test"
    invite_token = "ci-browser-route-invitation-only"
    code, admin_auth = request("/auth/v1/token?grant_type=password", {"email": email, "password": password})
    check(code == 200 and admin_auth.get("access_token"), "fresh invitation administrator")
    admin_jwt, admin_id = admin_auth["access_token"], admin_auth["user"]["id"]
    code, departments = request("/rest/v1/departments?select=id&organization_id=eq." + first_lab + "&slug=eq.wet-chemistry", jwt=admin_jwt)
    check(code == 200 and len(departments) == 1, "exact invited department")
    department_id = departments[0]["id"]
    code, _ = request("/rest/v1/pending_invitations", {
        "email": invite_email, "token": invite_token, "organization_id": first_lab,
        "invited_by": admin_id, "roles": [{"role": "wet_chemistry_analyst", "department_id": department_id,
                                         "lab_section": "wet_chemistry"}]}, jwt=admin_jwt)
    check(code == 201, "actual administrator reserved invitation")
    context = {"_token": invite_token, "_slug": first_slug}
    code, invitation = request("/rest/v1/rpc/get_invitation_context", context)
    check(code == 200 and len(invitation) == 1 and invitation[0]["email"] == invite_email,
          "pending invitation is available only with its token")
    with Browser() as browser:
        browser.go(ORIGIN + "/join/" + first_slug)
        browser.expect_text("CI Browser Branded Laboratory")
        browser.expect_text("An invitation link is required")
        check(invite_email not in browser.text() and "Create account and join" not in browser.text(),
              "tokenless join shows no private invitation or registration control")
        browser.go(ORIGIN + "/join/" + second_slug + "?token=" + invite_token)
        browser.expect_text("This invitation is invalid, expired, already used or does not belong to this laboratory.")
        check(invite_email not in browser.text(), "wrong laboratory does not disclose invited identity")
        browser.go(ORIGIN + "/join/" + first_slug + "?token=" + invite_token)
        browser.expect_text(invite_email)
        browser.fill("#join-name", "Synthetic Browser Analyst")
        for weak in ("password", "12345678", "Abcd-23456789!"):
            browser.fill("#join-password", weak)
            browser.button("Create account and join")
            browser.expect_text("Password must be at least 15 characters" if len(weak) == 14 else "Choose a less common password")
            code, pending = request("/rest/v1/rpc/get_invitation_context", context)
            check(code == 200 and len(pending) == 1, "weak password did not consume invitation")
            code, refusal = request("/auth/v1/token?grant_type=password", {"email": invite_email, "password": weak})
            check(code == 400 and not refusal.get("access_token"), "weak invitation credential not usable")
        browser.fill("#join-password", password)
        browser.button("Create account and join")
        browser.expect_text("Invitation accepted. Your laboratory workspace is ready.")
        code, auth = request("/auth/v1/token?grant_type=password", {"email": invite_email, "password": password})
        check(code == 200 and auth.get("access_token"), "accepted analyst credentials")
        analyst_id, analyst_jwt = auth["user"]["id"], auth["access_token"]
        code, roles = request("/rest/v1/user_roles?select=role,organization_id,department_id&user_id=eq." + analyst_id, jwt=analyst_jwt)
        check(code == 200 and roles == [{"role": "wet_chemistry_analyst", "organization_id": first_lab,
                                         "department_id": department_id}], "exact analyst-only invitation assignment")
        code, foreign = request("/rest/v1/departments?select=id&organization_id=eq." + second_lab, jwt=analyst_jwt)
        check(code == 200 and foreign == [], "invited analyst cannot read foreign laboratory")
        # A fresh browser session after acceptance refreshes the role claims.
    # Assign the exact browser-created and edited configuration to a separate
    # synthetic project, using only the registered administrator's API.
    apha_project = "f1801000-0000-4000-8000-000000000006"
    code, _ = request("/rest/v1/projects", {"id": apha_project, "code": "CI-APHA",
        "title": "CI APHA propagation", "client_id":"f1801000-0000-4000-8000-000000000001",
        "organization_id":first_lab, "created_by":admin_id}, jwt=admin_jwt)
    check(code == 201, "APHA synthetic project created")
    from datetime import date
    code, registered = request("/rest/v1/rpc/register_samples_with_tests", {
        "_expected_actor":admin_id, "_expected_lab":first_lab, "_project_id":apha_project,
        "_samples":[{"project_id":apha_project,"sample_id":"CI-APHA-S1","field_id":"CI-APHA-F1",
                    "matrix":"surface_water","collection_date":date.today().isoformat(),"sample_type":"grab","container_count":1}],
        "_config_ids":[apha_config]}, jwt=admin_jwt)
    check(code == 200 and registered == 1, "exact APHA config assigned to synthetic sample")
    code, samples = request("/rest/v1/samples?select=id&project_id=eq."+apha_project, jwt=admin_jwt)
    check(code == 200 and len(samples)==1, "one APHA sample")
    def apha_result():
        code, rows = request("/rest/v1/results?select=id,status,canonical_value,parameter_config_id,entered_by&sample_id=eq."+samples[0]["id"], jwt=admin_jwt)
        check(code==200 and len(rows)==1 and rows[0]["parameter_config_id"]==apha_config, "same APHA result configuration")
        return rows[0]
    check(apha_result()["status"]=="draft" and apha_result()["canonical_value"] is None, "APHA draft initially empty")
    with Browser() as browser:
        browser.go(ORIGIN + "/auth")
        browser.fill("#login-email", invite_email)
        browser.fill("#login-password", password)
        browser.button("Sign In")
        wait_for(lambda: browser.path() != "/auth", "assigned analyst sign-in")
        browser.go(ORIGIN + "/")
        # Complete the new analyst's actual welcome tour before the modal
        # submission test. The same delayed overlay was handled for the founder.
        def analyst_tour_status():
            code, rows = request("/rest/v1/profiles?select=has_completed_tour&id=eq." + analyst_id, jwt=analyst_jwt)
            check(code == 200 and len(rows) == 1, "analyst tour state")
            return rows[0]["has_completed_tour"] is True
        if not analyst_tour_status():
            browser.button("Skip Tour")
            wait_for(analyst_tour_status, "analyst tour dismissal persisted")
        wait_for(lambda: browser.command("POST", "/execute/sync", {"args": [], "script":
            "return !document.querySelector('.react-joyride__overlay');"}), "analyst welcome overlay removed")
        for route in ("/review", "/reports", "/completed", "/validations", "/audit", "/config/parameters", "/admin/users", "/setup"):
            browser.go(ORIGIN + route)
            browser.expect_text("Access Denied")
            browser.expect_text("Return to dashboard")
        browser.click("//a[normalize-space(.)='Return to dashboard']", "xpath")
        wait_for(lambda: browser.path() == "/", "denied route provides working navigation")
        browser.go(ORIGIN + "/results/wet-chemistry?project=" + apha_project)
        apha_cell = 'input[aria-label="CI-APHA-S1 / CIC-A"]'
        browser.element(apha_cell)
        check(browser.command("POST","/execute/sync",{"args":[],"script":
            "return Array.from(document.querySelectorAll('th')).some(t=>['CIC-A','APHA 4500 CI','MDL 0.14','LOQ 0.42','mg/L'].every(x=>t.innerText.includes(x)));"}),
            "actual entry header shows exact revised method, MDL and LOQ")
        browser.fill(apha_cell, "0.20")
        wait_for(lambda: browser.command("POST","/execute/sync",{"args":[apha_cell],"script":
            "const c=document.querySelector(arguments[0])?.closest('td');return !!c&&c.innerText.includes('Below LOQ')&&!c.innerText.includes('Below MDL');"}),
            "revised limits applied in actual entry")
        browser.fill(apha_cell, "1.23")
        browser.button("Save All")
        wait_for(lambda: apha_result()["canonical_value"]==1.23 and apha_result()["entered_by"]==analyst_id,
                 "APHA result saved by independent analyst")
        browser.expect_text("All changes saved")
        browser.click("//button[starts-with(normalize-space(.),'Submit for Review')]", "xpath")
        browser.expect_text("Submit Results for Review")
        browser.click("//*[@role='alertdialog']//button[normalize-space(.)='Submit for Review']", "xpath")
        wait_for(lambda: apha_result()["status"]=="pending_review", "APHA result submitted for independent review")
        print("CFG-06: actual APHA configuration edits propagated to analyst entry and submission.",flush=True)
        browser.go(ORIGIN + "/join/" + first_slug + "?token=" + invite_token)
        browser.expect_text("This invitation is invalid, expired, already used or does not belong to this laboratory.")
    code, consumed = request("/rest/v1/rpc/get_invitation_context", context)
    check(code == 200 and consumed == [], "accepted token cannot be replayed")
    print("AUTH-13/15, TEN-11, ROLE-05/AUTH-20: actual invite registration, weak refusal, exact single analyst role, token replay refusal and direct route guards verified.", flush=True)


    # E2E-04: independent authenticated analyst workflows in two real tenants.
    # The CI-local fixture uses the exact same visible sample ID and units in
    # both labs, but unique database IDs, different values and actor identities.
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier

    code, b_departments = request("/rest/v1/departments?select=id&organization_id=eq." + second_lab + "&slug=eq.wet-chemistry", jwt=second_jwt)
    check(code == 200 and len(b_departments) == 1, "second lab independent department")
    b_department = b_departments[0]["id"]
    b_email = "ci-browser-second-analyst@lablogic.test"
    b_token = "ci-browser-concurrent-second-invitation"
    code, _ = request("/rest/v1/pending_invitations", {
        "email": b_email, "token": b_token, "organization_id": second_lab,
        "invited_by": second_actor, "roles": [{"role": "wet_chemistry_analyst",
            "department_id": b_department, "lab_section": "wet_chemistry"}]}, jwt=second_jwt)
    check(code == 201, "second tenant administrator reserved own analyst invitation")
    with Browser() as browser:
        browser.go(ORIGIN + "/join/" + second_slug + "?token=" + b_token)
        browser.expect_text(b_email)
        browser.fill("#join-name", "Synthetic Second Tenant Analyst")
        browser.fill("#join-password", password)
        browser.button("Create account and join")
        browser.expect_text("Invitation accepted. Your laboratory workspace is ready.")
    code, b_auth = request("/auth/v1/token?grant_type=password", {"email": b_email, "password": password})
    check(code == 200 and b_auth.get("access_token"), "second analyst authenticated")
    b_analyst, b_jwt = b_auth["user"]["id"], b_auth["access_token"]
    code, b_roles = request("/rest/v1/user_roles?select=role,organization_id,department_id&user_id=eq." + b_analyst, jwt=b_jwt)
    check(code == 200 and b_roles == [{"role":"wet_chemistry_analyst", "organization_id":second_lab,
          "department_id":b_department}], "second analyst has no combined privileges")

    # Seed only the missing catalogue fixture in the isolated local DB; all
    # subsequent sample registration, result updates and submissions use JWTs.
    b_config = "f1802000-0000-4000-8000-000000000006"
    check(all(re.fullmatch(r"[0-9a-f-]{36}", v) for v in (second_lab, b_department, b_config)), "second fixture identifiers")
    subprocess.run(["docker", "exec", "-i", container, "sh", "-c",
                    'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', "sh",
                    "psql", "-X", "-w", "-h", "/var/run/postgresql", "-U", "supabase_admin",
                    "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-qAt",
                    "-v", "lab=" + second_lab, "-v", "dept=" + b_department, "-v", "config=" + b_config],
                   input="""
BEGIN;
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f1802000-0000-4000-8000-000000000004','CI-ISOLATION-M','Synthetic concurrent method','Laboratory',:'lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type) VALUES
 ('f1802000-0000-4000-8000-000000000005','Synthetic concurrent analyte','CI-ISO','wet_chemistry','Synthetic',:'dept',:'lab','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 (:'config','f1802000-0000-4000-8000-000000000005','surface_water','f1802000-0000-4000-8000-000000000004','mg/L',0.1,0.5,2,:'lab');
COMMIT;
""", text=True, check=True, timeout=30, stdout=subprocess.DEVNULL)
    a_project = "f1801000-0000-4000-8000-000000000007"
    code, _ = request("/rest/v1/projects", {"id":a_project, "code":"CI-ISOLATION-A",
        "title":"CI isolation project A", "client_id":"f1801000-0000-4000-8000-000000000001",
        "organization_id":first_lab, "created_by":admin_id, "status":"active"}, jwt=admin_jwt)
    check(code == 201, "own project A created")
    tenants = [
        {"lab":first_lab, "project":a_project, "admin":admin_id, "admin_jwt":admin_jwt,
         "analyst":analyst_id, "jwt":analyst_jwt, "department":department_id, "config":apha_config, "value":11.25},
        {"lab":second_lab, "project":second_project, "admin":second_actor, "admin_jwt":second_jwt,
         "analyst":b_analyst, "jwt":b_jwt, "department":b_department, "config":b_config, "value":22.75},
    ]

    def concurrently(fn):
        start_gate = Barrier(2, timeout=20)
        def worker(tenant):
            start_gate.wait()
            return fn(tenant)
        with ThreadPoolExecutor(max_workers=2) as pool:
            return list(pool.map(worker, tenants))

    def register_own(t):
        code, count = request("/rest/v1/rpc/register_samples_with_tests", {
            "_expected_actor":t["admin"], "_expected_lab":t["lab"], "_project_id":t["project"],
            "_samples":[{"project_id":t["project"],"sample_id":"CI-ISOLATION-S1","field_id":"CI-ISOLATION-F1",
                         "matrix":"surface_water","collection_date":date.today().isoformat(),"sample_type":"grab","container_count":1}],
            "_config_ids":[t["config"]]}, jwt=t["admin_jwt"])
        check(code == 200 and count == 1, "concurrent tenant-owned sample registration")
    concurrently(register_own)

    def read_result(t):
        code, rows = request("/rest/v1/results?select=id,organization_id,parameter_config_id,entered_by,status,canonical_value,updated_at,samples!inner(id,project_id,sample_id)&samples.project_id=eq." + t["project"], jwt=t["jwt"])
        check(code == 200 and len(rows) == 1, "exact assigned result in own project")
        row = rows[0]
        check(row["organization_id"] == t["lab"] and row["parameter_config_id"] == t["config"]
              and row["samples"]["project_id"] == t["project"] and row["samples"]["sample_id"] == "CI-ISOLATION-S1",
              "same visible sample ID retains own tenant/configuration")
        return row

    def save_payload(t, row):
        return {"_expected_actor":t["analyst"], "_expected_lab":t["lab"], "_project_id":t["project"],
                "_updates":[{"id":row["id"], "expectedUpdatedAt":row["updated_at"],
                    "patch":{"entered_value":str(t["value"]), "canonical_value":t["value"],
                             "entered_unit":"mg/L","canonical_unit":"mg/L","qualifier":None,"is_below_mdl":False}}]}

    for t in tenants:
        t["before"] = read_result(t)
        check(t["before"]["status"] == "draft" and t["before"]["canonical_value"] is None, "own initial empty draft")

    def save_own(t):
        code, count = request("/rest/v1/rpc/save_draft_results_for_actor", save_payload(t, t["before"]), jwt=t["jwt"])
        check(code == 200 and count == 1, "concurrent tenant-owned result save")
    concurrently(save_own)
    for t in tenants:
        t["saved"] = read_result(t)
        check(t["saved"]["status"] == "draft" and t["saved"]["canonical_value"] == t["value"]
              and t["saved"]["entered_by"] == t["analyst"], "own saved value and actor")

    # Both analysts attack the other's row using the caller's real actor/lab
    # but the foreign project and fresh result version. No fake stale-version
    # refusal counts as proof of the tenant boundary.
    def reject_foreign(t):
        other = tenants[1] if t is tenants[0] else tenants[0]
        code, rows = request("/rest/v1/results?select=id&id=eq." + other["saved"]["id"], jwt=t["jwt"])
        check(code == 200 and rows == [], "foreign analytical row unreadable")
        payload = save_payload(t, other["saved"])
        payload["_project_id"] = other["project"]
        code, _ = request("/rest/v1/rpc/save_draft_results_for_actor", payload, jwt=t["jwt"])
        check(code in (400, 403, 404, 409), "cross-tenant save refused")
    concurrently(reject_foreign)
    for t in tenants:
        check(read_result(t) == t["saved"], "foreign attempts left values and versions intact")

    def submit_own(t):
        code, count = request("/rest/v1/rpc/submit_draft_results_for_actor", {
            "_expected_actor":t["analyst"], "_expected_lab":t["lab"], "_project_id":t["project"],
            "_department_id":t["department"], "_items":[{"id":t["saved"]["id"],
                "expectedUpdatedAt":t["saved"]["updated_at"]}]}, jwt=t["jwt"])
        check(code == 200 and count == 1, "concurrent tenant-owned submission")
    concurrently(submit_own)
    for t in tenants:
        final = read_result(t)
        check(final["status"] == "pending_review" and final["canonical_value"] == t["value"]
              and final["entered_by"] == t["analyst"] and final["id"] == t["saved"]["id"],
              "independent pending review retains own result, actor, and data")
    print("E2E-04: simultaneous authenticated sample registration, analyst save and submission in two labs; same visible sample ID, distinct values and actors, foreign read/write refusal and exact unmodified readback.", flush=True)

    # PRJ-10: actual admin disclosure and analyst-only read in one active
    # synthetic project. Withdrawal must invalidate the currently open view,
    # not merely a later navigation. The full contact relation stays denied.
    t = tenants[0]
    code, project_rows = request("/rest/v1/projects?select=id,client_id,updated_at,analyst_client_name_visible,client:clients(name)&id=eq."+t["project"],jwt=t["admin_jwt"])
    check(code==200 and len(project_rows)==1 and project_rows[0]["analyst_client_name_visible"] is False,"name disclosure defaults off")
    client_name=project_rows[0]["client"]["name"]
    check(isinstance(client_name,str) and bool(client_name.strip()),"exact synthetic client name")
    def mark_privacy_tour(actor):
        subprocess.run(["docker","exec","-i",container,"sh","-c",
                        'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"',"sh",
                        "psql","-X","-w","-h","/var/run/postgresql","-U","supabase_admin",
                        "-d","postgres","-v","ON_ERROR_STOP=1","-qAt",
                        "-v","actor="+actor,"-v","lab="+t["lab"]],
                       input="UPDATE public.profiles SET has_completed_tour=true WHERE id=:'actor'::uuid AND organization_id=:'lab'::uuid;",
                       text=True,check=True,timeout=30,stdout=subprocess.DEVNULL)
    for actor in (t["admin"],t["analyst"]):
        mark_privacy_tour(actor)
    def privacy_login(browser,address):
        browser.go(ORIGIN+"/auth")
        browser.fill("#login-email",address)
        browser.fill("#login-password",password)
        browser.button("Sign In")
        wait_for(lambda:browser.path()!="/auth","privacy browser authenticated",seconds=60)
        browser.go(ORIGIN+"/projects/"+t["project"])
    def displayed_client(browser,value):
        return browser.command("POST","/execute/sync",{"args":[value],"script":
            "return document.querySelector('#project-client-display-name')?.textContent.trim()===arguments[0];"})
    with Browser() as browser:
        privacy_login(browser,email)
        wait_for(lambda:displayed_client(browser,client_name),"administrator sees own full client name",seconds=60)
        browser.expect_text("Authorize analyst name access")
        browser.fill("#client-disclosure-reason","Synthetic operational identification")
        browser.button("Authorize analyst name access")
        browser.expect_text("Withdraw analyst name access")
    code, granted = request("/rest/v1/projects?select=client_id,updated_at,analyst_client_name_visible&id=eq."+t["project"],jwt=t["admin_jwt"])
    check(code==200 and len(granted)==1 and granted[0]["analyst_client_name_visible"] is True,"actual browser disclosure committed")
    with Browser() as browser:
        privacy_login(browser,invite_email)
        wait_for(lambda:displayed_client(browser,client_name),"assigned analyst sees exact authorized name",seconds=60)
        check("Withdraw analyst name access" not in browser.text() and "Authorize analyst name access" not in browser.text(),"analyst cannot administer disclosure")
        code, rows = request("/rest/v1/clients?select=id,name,email&id=eq."+granted[0]["client_id"],jwt=t["jwt"])
        check(code==200 and rows==[],"authorized name does not grant contact table")
        code, result = request("/rest/v1/rpc/set_project_client_name_visibility_for_actor", {
            "_expected_actor":t["admin"],"_expected_lab":t["lab"],"_project_id":t["project"],
            "_expected_client":granted[0]["client_id"],"_expected_updated_at":granted[0]["updated_at"],
            "_expected_visible":True,"_visible":False,"_reason":"Synthetic withdrawal"},jwt=t["admin_jwt"])
        check(code==200 and result is False,"administrator withdraws via actor-bound RPC")
        wait_for(lambda:displayed_client(browser,"Restricted or unavailable"),"withdrawal clears existing analyst view",seconds=45)
    print("PRJ-10: real admin name-only grant and analyst scoped display; full contacts refused; withdrawal clears open view.",flush=True)

    # Extend the concurrent scenario through independent supervisor review,
    # QA approval and release in both labs. The only privileged fixture action
    # is binding freshly created synthetic accounts to the intended roles.
    def add_reviewer(t, role, index):
        address = "ci-isolation-" + str(index) + "-" + role + "@lablogic.test"
        code, auth = request("/auth/v1/signup", {"email":address, "password":password,
            "data":{"full_name":"Synthetic isolation "+role}})
        check(code in (200,201), "synthetic reviewer signup")
        actor = (auth.get("user") or auth).get("id")
        check(isinstance(actor,str) and re.fullmatch(r"[0-9a-f-]{36}",actor), "synthetic reviewer identifier")
        dept = t["department"] if role == "lab_supervisor" else ""
        subprocess.run(["docker","exec","-i",container,"sh","-c",
                        'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"',"sh",
                        "psql","-X","-w","-h","/var/run/postgresql","-U","supabase_admin",
                        "-d","postgres","-v","ON_ERROR_STOP=1","-qAt",
                        "-v","a="+actor,"-v","e="+address,"-v","lab="+t["lab"],
                        "-v","role="+role,"-v","dept="+dept],
                       input="""
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid
 WHERE id=:'a'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'a'::uuid AND email=:'e');
INSERT INTO public.user_roles(user_id,role,organization_id,department_id)
 SELECT p.id,:'role'::public.lab_role,p.organization_id,NULLIF(:'dept','')::uuid
 FROM public.profiles p WHERE p.id=:'a'::uuid AND p.organization_id=:'lab'::uuid;
COMMIT;
""",text=True,check=True,timeout=30,stdout=subprocess.DEVNULL)
        code, auth = request("/auth/v1/token?grant_type=password", {"email":address,"password":password})
        check(code==200 and auth.get("access_token") and auth["user"]["id"]==actor, "reviewer authenticated")
        jwt=auth["access_token"]
        code, rows=request("/rest/v1/user_roles?select=role,organization_id,department_id&user_id=eq."+actor,jwt=jwt)
        check(code==200 and rows==[{"role":role,"organization_id":t["lab"],"department_id":dept or None}], "independent exact reviewer role")
        return actor,jwt

    for index,t in enumerate(tenants):
        t["supervisor"],t["supervisor_jwt"]=add_reviewer(t,"lab_supervisor",index)
        t["qa"],t["qa_jwt"]=add_reviewer(t,"qa_officer",index)
        check(len({t["admin"],t["analyst"],t["supervisor"],t["qa"]})==4,"separate actor identities")

    def reviewed_row(t, jwt):
        code, rows=request("/rest/v1/results?select=id,organization_id,status,canonical_value,entered_by,reviewed_by,approved_by,updated_at&id=eq."+t["saved"]["id"],jwt=jwt)
        check(code==200 and len(rows)==1,"positive own result for independent reviewer")
        row=rows[0]
        check(row["organization_id"]==t["lab"] and row["canonical_value"]==t["value"]
              and row["entered_by"]==t["analyst"],"own value and analyst unchanged")
        return row

    def transition_pair(stage,role,next_status):
        snapshots={}
        for t in tenants:
            jwt=t[role+"_jwt"]
            row=reviewed_row(t,jwt)
            code,samples=request("/rest/v1/samples?select=id,status,matrix&project_id=eq."+t["project"],jwt=jwt)
            check(code==200 and len(samples)==1,"own review sample snapshot")
            code,results=request("/rest/v1/results?select=id,sample_id,updated_at,status,entered_value,entered_by,reviewed_by,parameter_config_id&id=eq."+row["id"],jwt=jwt)
            check(code==200 and len(results)==1 and results[0]["updated_at"]==row["updated_at"],"exact own review revision")
            code,evidence=request("/rest/v1/rpc/review_result_evidence_for_actor",{
                "_expected_actor":t[role],"_expected_lab":t["lab"],"_project_id":t["project"],"_result_ids":[row["id"]]},jwt=jwt)
            check(code==200 and len(evidence)==1 and evidence[0]["result_id"]==row["id"],"own reviewer evidence")
            snapshots[t["lab"]]=(row,{"samples":samples,"results":results,"evidence":evidence})
        def transition(t):
            row,snapshot=snapshots[t["lab"]]
            other=tenants[1] if t is tenants[0] else tenants[0]
            foreign,foreign_snapshot=snapshots[other["lab"]]
            check(row["status"]==stage,"expected current independent stage")
            body={"_expected_actor":t[role],"_expected_lab":t["lab"],"_project_id":t["project"],
                  "_stage":stage,"_items":[{"id":row["id"],"expectedUpdatedAt":row["updated_at"]}],"_snapshot":snapshot}
            foreign_body={**body,"_project_id":other["project"],"_items":[{"id":foreign["id"],"expectedUpdatedAt":foreign["updated_at"]}],"_snapshot":foreign_snapshot}
            code,_=request("/rest/v1/rpc/approve_confirmed_review_for_actor",foreign_body,jwt=t[role+"_jwt"])
            check(code==403,"foreign confirmed review refused with exact revision and evidence")
            code,count=request("/rest/v1/rpc/approve_confirmed_review_for_actor",body,jwt=t[role+"_jwt"])
            check(code==200 and count==1,"simultaneous own review transition")
        concurrently(transition)
        for t in tenants:
            row=reviewed_row(t,t[role+"_jwt"])
            check(row["status"]==next_status and row["reviewed_by"]==t["supervisor"]
                  and row["approved_by"]==(t["qa"] if next_status=="approved" else None),
                  "own stage and independent reviewer/approver identity")

    # Exercise foreign direct reads/writes while both projects are still
    # active, so released-record locking cannot mask a missing tenant guard.
    for t in tenants:
        other=tenants[1] if t is tenants[0] else tenants[0]
        for role,actor,jwt in (("admin",t["admin"],t["admin_jwt"]),("analyst",t["analyst"],t["jwt"]),
                               ("supervisor",t["supervisor"],t["supervisor_jwt"]),("qa",t["qa"],t["qa_jwt"])):
            code,auth=request("/auth/v1/user",jwt=jwt)
            check(code==200 and auth.get("id")==actor,"authenticated sweep actor: "+role)
            for table in public_tenant_tables:
                code,rows=request("/rest/v1/"+table+"?select=organization_id&organization_id=eq."+other["lab"],jwt=jwt)
                check((code==200 and rows==[]) or code==403,"foreign table read refused: "+role+" "+table)
            for table,rowid in (("projects",other["project"]),("samples",other["saved"]["samples"]["id"]),
                                ("results",other["saved"]["id"])):
                endpoint="/rest/v1/"+table+"?id=eq."+rowid
                code,rows=request(endpoint,{"organization_id":other["lab"]},jwt=jwt,method="PATCH",representation=True)
                check((code==200 and rows==[]) or code==403,"active foreign write refused: "+role+" "+table)
                code,rows=request(endpoint,jwt=jwt,method="DELETE",representation=True)
                check((code==200 and rows==[]) or code==403,"active foreign delete refused: "+role+" "+table)
    for t in tenants:
        row=reviewed_row(t,t["supervisor_jwt"])
        check(row["status"]=="pending_review" and row["reviewed_by"] is None and row["approved_by"] is None,
              "foreign direct attempts left own pending review and evidence intact")
        code,rows=request("/rest/v1/projects?select=id,status&id=eq."+t["project"],jwt=t["admin_jwt"])
        check(code==200 and rows==[{"id":t["project"],"status":"active"}],"active own project unchanged")
    print("SEC-02: all eight authenticated role sessions sweep 25 foreign read routes; exact active foreign project/sample/result mutations refused before release.",flush=True)
    transition_pair("pending_review","supervisor","reviewed")
    transition_pair("reviewed","qa","approved")

    def release_own(t):
        body={"_expected_actor":t["admin"],"_expected_lab":t["lab"],"_project_id":t["project"]}
        other=tenants[1] if t is tenants[0] else tenants[0]
        code,readiness=request("/rest/v1/rpc/get_project_release_readiness_for_actor",body,jwt=t["admin_jwt"])
        check(code==200 and readiness["organization_id"]==t["lab"] and readiness["project_id"]==t["project"]
              and readiness["total_samples"]==1 and readiness["total_results"]==1
              and readiness["approved_results"]==1 and readiness["is_ready_for_release"] is True,
              "exact own project independently ready")
        code,_=request("/rest/v1/rpc/release_project_for_actor",{**body,"_project_id":other["project"],
            "_release_notes":"Synthetic foreign attempt"},jwt=t["admin_jwt"])
        check(code==403,"foreign release refused")
        code,_=request("/rest/v1/rpc/release_project_for_actor",{**body,"_release_notes":"Synthetic simultaneous release"},jwt=t["admin_jwt"])
        check(code==204,"own release")
    concurrently(release_own)
    for t in tenants:
        code,rows=request("/rest/v1/projects?select=id,organization_id,status,released_by&id=eq."+t["project"],jwt=t["admin_jwt"])
        check(code==200 and rows==[{"id":t["project"],"organization_id":t["lab"],"status":"completed","released_by":t["admin"]}],
              "independent completed project and release actor")
        row=reviewed_row(t,t["qa_jwt"])
        check(row["status"]=="approved" and row["reviewed_by"]==t["supervisor"] and row["approved_by"]==t["qa"],
              "release retained independently approved analytical evidence")
    print("E2E-04: simultaneous independent supervisor review, QA approval and project release in both tenants; foreign transitions and release refused.",flush=True)

    # SEC-02: foreign direct table UPDATE and DELETE must be refused for all four
    # independently signed-in roles in both directions, against known positive
    # own-admin row sets. Use no-op updates on exact synthetic rows, returning
    # the representation to detect even silently permitted mutations. Confirm
    # the complete original foreign row sets after the attempts.
    def direct_rows(t, table):
        code, rows = request("/rest/v1/" + table + "?select=*&organization_id=eq." + t["lab"] + "&order=id.asc",
                             jwt=t["admin_jwt"])
        check(code == 200 and isinstance(rows, list) and len(rows) > 0, "positive own admin " + table)
        check(all(row["organization_id"] == t["lab"] for row in rows), "own positive row tenant " + table)
        return rows

    # Every selected table is populated by the earlier authenticated
    # registration/analysis scenario or its explicitly named local fixtures.
    direct_tables = ("clients", "projects", "samples", "results", "methods", "parameters",
                     "parameter_configs", "departments", "profiles", "user_roles")
    positive = {(t["lab"], table):direct_rows(t, table) for t in tenants for table in direct_tables}
    for t in tenants:
        other = tenants[1] if t is tenants[0] else tenants[0]
        for jwt in (t["admin_jwt"], t["jwt"], t["supervisor_jwt"], t["qa_jwt"]):
            for table in direct_tables:
                foreign = positive[(other["lab"], table)][0]
                endpoint = "/rest/v1/" + table + "?id=eq." + foreign["id"] + "&organization_id=eq." + other["lab"]
                code, rows = request(endpoint + "&select=id", jwt=jwt)
                check((code == 200 and rows == []) or code == 403, "direct foreign read " + table)
                code, rows = request(endpoint, {"organization_id":other["lab"]}, jwt=jwt,
                                     method="PATCH", representation=True)
                check((code == 200 and rows == []) or code == 403,
                      "direct foreign update " + table)
                code, rows = request(endpoint, jwt=jwt, method="DELETE", representation=True)
                check((code == 200 and rows == []) or code == 403,
                      "direct foreign delete " + table)
    for t in tenants:
        for table in direct_tables:
            check(direct_rows(t, table) == positive[(t["lab"], table)],
                  "foreign direct attempts did not alter original records: " + table)
    print("SEC-02: direct foreign read/update/delete refusal on ten populated tables, independent admin, analyst, supervisor and QA accounts in each tenant; exact positive administrator row sets unchanged.", flush=True)

    # ROLE-01: independently authenticated browser routes and sidebar visibility
    # for all four roles in each laboratory. Also exercise the new analytics
    # route against known positive project IDs and negative foreign IDs.
    # This is a staged route/visibility check, not a signed full role matrix.
    for index,t in enumerate(tenants):
        own_code = "CI-ISOLATION-A" if index == 0 else "CI-PKG-B"
        foreign_code = "CI-PKG-B" if index == 0 else "CI-ISOLATION-A"
        other = tenants[1] if index == 0 else tenants[0]
        identities = (
            ("admin", t["admin"], t["admin_jwt"], email if index == 0 else second),
            ("analyst", t["analyst"], t["jwt"], invite_email if index == 0 else b_email),
            ("lab_supervisor", t["supervisor"], t["supervisor_jwt"],
             "ci-isolation-"+str(index)+"-lab_supervisor@lablogic.test"),
            ("qa_officer", t["qa"], t["qa_jwt"],
             "ci-isolation-"+str(index)+"-qa_officer@lablogic.test"),
        )
        for role,actor,jwt,address in identities:
            code, auth = request("/auth/v1/user",jwt=jwt)
            check(code==200 and auth.get("id")==actor,"exact independent browser fixture actor: "+role)
            code, rows = request("/rest/v1/projects?select=id,organization_id,code&id=eq."+t["project"],jwt=jwt)
            check(code == 200 and rows == [{"id":t["project"],"organization_id":t["lab"],"code":own_code}],
                  "positive exact own project for " + role)
            code, rows = request("/rest/v1/results?select=id,organization_id,status,canonical_value&id=eq."+t["saved"]["id"],jwt=jwt)
            check(code == 200 and rows == [{"id":t["saved"]["id"],"organization_id":t["lab"],
                   "status":"approved","canonical_value":t["value"]}], "positive exact own approved result for " + role)
            # PRJ-10: the full commercial record is not an analyst entitlement.
            # Positive own-client controls for operational/reporting roles, and
            # exact own-project retention for the independently assigned analyst.
            own_client = "f1801000-0000-4000-8000-000000000001" if index == 0 else second_client
            foreign_client = second_client if index == 0 else "f1801000-0000-4000-8000-000000000001"
            code, client_rows = request("/rest/v1/clients?select=id,organization_id,name,contact_name,email,phone,address&id=eq."+own_client,jwt=jwt)
            check(code == 200 and (client_rows == [] if role == "analyst" else
                  len(client_rows) == 1 and client_rows[0]["id"] == own_client and client_rows[0]["organization_id"] == t["lab"]),
                  "full client record permission: "+role)
            code, foreign_clients = request("/rest/v1/clients?select=id,name,email&id=eq."+foreign_client,jwt=jwt)
            check(code == 200 and foreign_clients == [],"foreign commercial record refused: "+role)
            code, embedded = request("/rest/v1/projects?select=id,code,client:clients(id,name,contact_name,email,phone,address)&id=eq."+t["project"],jwt=jwt)
            check(code == 200 and len(embedded) == 1 and embedded[0]["id"] == t["project"] and embedded[0]["code"] == own_code,
                  "own project retained through embedded commercial query: "+role)
            check((embedded[0]["client"] is None if role == "analyst" else embedded[0]["client"]["id"] == own_client),
                  "embedded client relationship respects the same server boundary: "+role)
            # Only update the synthetic fixture's welcome-tour flag.
            subprocess.run(["docker","exec","-i",container,"sh","-c",
                            'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"',"sh",
                            "psql","-X","-w","-h","/var/run/postgresql","-U","supabase_admin",
                            "-d","postgres","-v","ON_ERROR_STOP=1","-qAt",
                            "-v","actor="+actor,"-v","lab="+t["lab"]],
                           input="UPDATE public.profiles SET has_completed_tour=true WHERE id=:'actor'::uuid AND organization_id=:'lab'::uuid;",
                           text=True,check=True,timeout=30,stdout=subprocess.DEVNULL)
            with Browser() as browser:
                browser.go(ORIGIN + "/auth")
                browser.fill("#login-email",address)
                browser.fill("#login-password",password)
                browser.button("Sign In")
                wait_for(lambda: browser.path() != "/auth","independent browser authenticated",seconds=60)
                def heading(label):
                    wait_for(lambda: browser.command("POST","/execute/sync",{"args":[label],"script":
                        "return [...document.querySelectorAll('main h1,main h2')].some(e=>e.textContent.trim()===arguments[0]);"}),
                        "actual route heading: "+label,seconds=60)

                # Require exact positive and negative top-level nav controls.
                browser.go(ORIGIN+"/")
                expected = ["nav-dashboard","nav-analytics","nav-projects","nav-samples"]
                if role != "qa_officer":
                    expected.append("nav-results-entry")
                if role != "analyst":
                    expected.extend(["nav-review-approval","nav-reports"])
                if role in ("admin","qa_officer"):
                    expected.extend(["nav-audit-history","nav-validation-dashboard"])
                if role == "admin":
                    expected.extend(["nav-configuration","nav-user-management"])
                wait_for(lambda: browser.command("POST","/execute/sync",{"args":[sorted(expected)],"script":
                    "const ids=[...document.querySelectorAll('#app-sidebar nav a[id^=nav-]')].map(a=>a.id).sort();"
                    "return JSON.stringify(ids)===JSON.stringify(arguments[0]);"}),
                    "exact role sidebar controls: "+role,seconds=60)

                browser.go(ORIGIN+"/analytics")
                heading("Analytics & Intelligence")
                browser.expect_text("Department workload")
                # Exact positive own project and foreign exclusion in both
                # the actual selector options and the visible drilldown.
                wait_for(lambda: browser.command("POST","/execute/sync",
                    {"args":[t["project"],other["project"]],"script":
                    "const p=arguments[0],f=arguments[1];"
                    "const options=[...document.querySelectorAll('main select option')].map(e=>e.value);"
                    "const links=[...document.querySelectorAll('main a[href]')].map(e=>e.getAttribute('href'));"
                    "return options.includes(p)&&!options.includes(f)&&links.includes('/projects/'+p)&&!links.includes('/projects/'+f);"}),
                    "analytics positive own and negative foreign project: "+role,seconds=60)
                check(foreign_code not in browser.text(),"foreign analytics data not displayed: "+role)
                commercial_visible=browser.command("POST","/execute/sync",{"args":[],"script":
                    "return [...document.querySelectorAll('[aria-label=\\\"Analytics views\\\"] button')].some(b=>b.textContent.trim()==='Commercial');"})
                check(commercial_visible==(role=="admin"),"administrator-only commercial analytics view: "+role)
                if role=="admin":
                    browser.button("Commercial")
                    browser.expect_text("Client activity — projects represented")

                review_routes = (("/review","Review & Approval"),("/reports","Reports & Release"),
                                 ("/completed","Completed Projects"))
                privileged = [] if role=="admin" else ["/setup","/config/departments","/config/parameters",
                              "/config/methods","/config/validations","/config/calculations","/config/matrices","/admin/users"]
                for route,label in review_routes:
                    if role=="analyst":
                        privileged.append(route)
                    else:
                        browser.go(ORIGIN+route)
                        heading(label)
                        if route == "/completed":
                            browser.expect_text(own_code)
                        check(foreign_code not in browser.text(),"foreign project not displayed: "+role+" "+route)
                if role in ("admin","qa_officer"):
                    for route,label in (("/audit","Audit History"),("/validations","Validation Dashboard")):
                        browser.go(ORIGIN+route)
                        heading(label)
                        check(foreign_code not in browser.text(),"foreign project not displayed: "+role+" "+route)
                else:
                    privileged.extend(["/audit","/validations"])
                for route in privileged:
                    browser.go(ORIGIN+route)
                    browser.expect_text("Access Denied")
                for slug in ("wet-chemistry","instrumentation","microbiology"):
                    browser.go(ORIGIN+"/results/"+slug)
                    if role=="admin" or (role in ("analyst","lab_supervisor") and slug=="wet-chemistry"):
                        heading("Results Entry")
                    elif role=="qa_officer":
                        # A QA-only account has no entry department at all;
                        # ResultsEntry denies it before checking the URL slug.
                        browser.expect_text("Access Restricted")
                        browser.expect_text("You do not have permission to access any laboratory departments.")
                        check("Results Entry" not in browser.command("POST","/execute/sync",{"args":[],"script":
                            "return [...document.querySelectorAll('main h1,main h2')].map(e=>e.textContent.trim());"}),
                            "QA-only direct route must not open entry grid: "+slug)
                    else:
                        browser.expect_text("Department access restricted")
    print("ROLE-01 partial: eight independent browser sessions verify exact sidebar, review and department access, own approved result and tenant-scoped analytics, including admin-only commercial view.",flush=True)




if __name__ == "__main__":
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit("Local registration browser failed: " + str(exc) + " at " + exc.operation)
    except Exception as exc:
        raise SystemExit("Local registration verification failed: " + type(exc).__name__)
