#!/usr/bin/env python3
"""ROLE-13/14: real independent administrator and staff browser sessions, synthetic CI only."""
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, ProxyHandler, HTTPRedirectHandler
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for

LAB = 'f4700000-0000-4000-8000-000000000001'
PROJECT = 'f4800000-0000-4000-8000-000000000005'
ADMIN = 'ci-pilot-archive-admin@lablogic.test'
STAFF = 'ci-pilot-certificate-qa@lablogic.test'
PASSWORD = 'ci-local-only-Certificate-Passw0rd'
REASON = 'Synthetic staff departure after approved pilot work'


def check(condition, label):
    if not condition:
        raise AssertionError(label)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def main():
    check(os.environ.get('CI') == os.environ.get('GITHUB_ACTIONS') == 'true', 'CI only')
    status = json.loads(subprocess.check_output(['supabase', 'status', '-o', 'json'], stderr=subprocess.DEVNULL))
    api = status['API_URL'].rstrip('/')
    endpoint = urlsplit(api)
    check(endpoint.scheme == 'http' and endpoint.hostname in ('127.0.0.1', 'localhost')
          and endpoint.port and not endpoint.username and not endpoint.password, 'local API only')
    m = re.search(r'^project_id = "([a-zA-Z0-9_-]+)"$', Path('supabase/config.toml').read_text(), re.M)
    check(m is not None, 'local database container')
    cmd = ['docker', 'exec', '-i', 'supabase_db_' + m.group(1), 'sh', '-c',
           'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', 'sh',
           'psql', '-X', '-w', '-h', '/var/run/postgresql', '-U', 'supabase_admin', '-d', 'postgres',
           '-v', 'ON_ERROR_STOP=1', '-qAt', '-v', 'lab=' + LAB, '-v', 'project=' + PROJECT,
           '-v', 'admin_email=' + ADMIN, '-v', 'staff_email=' + STAFF, '-v', 'reason=' + REASON]

    def sql(source, variables=None):
        args = cmd.copy()
        for name, value in (variables or {}).items():
            args.extend(['-v', name + '=' + value])
        return subprocess.check_output(args, input=source, text=True, timeout=30).strip()

    check(sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == '1',
          'disposable registration required')
    actors = json.loads(sql("""
SELECT jsonb_object_agg(a.email,p.id) FROM public.profiles p JOIN auth.users a ON a.id=p.id
 WHERE p.organization_id=:'lab'::uuid AND p.deactivated_at IS NULL AND a.email IN (:'admin_email',:'staff_email');
"""))
    check(set(actors) == {ADMIN, STAFF}, 'independent active synthetic staff and administrator')
    admin, staff = actors[ADMIN], actors[STAFF]
    ids = {'admin': admin, 'staff': staff}
    check(admin != staff and all(re.fullmatch(r'[0-9a-f-]{36}', x) for x in ids.values()), 'synthetic actor IDs')
    check(sql("""
SELECT count(*) FROM public.user_roles WHERE organization_id=:'lab'::uuid AND user_id=:'staff'::uuid AND role='qa_officer';
""", ids) == '1' and sql("""
SELECT count(*) FROM public.user_roles WHERE user_id=:'staff'::uuid;
""", ids) == '1' and sql("""
SELECT count(*) FROM public.user_roles WHERE organization_id=:'lab'::uuid AND user_id=:'admin'::uuid AND role='admin';
""", ids) == '1', 'exact independent roles')
    sql("""
UPDATE public.profiles SET has_completed_tour=true WHERE id IN (:'admin'::uuid,:'staff'::uuid)
 AND organization_id=:'lab'::uuid;
""", ids)
    evidence = """
SELECT jsonb_build_object(
 'results',(SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
   WHERE s.project_id=:'project'::uuid AND r.organization_id=:'lab'::uuid),
 'approvals',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.result_id,a.approved_at) FROM public.result_approval_snapshots a
   JOIN public.samples s ON s.id=a.sample_id WHERE s.project_id=:'project'::uuid AND a.organization_id=:'lab'::uuid),
 'certificate',(SELECT jsonb_build_object('number',certificate_number,'version',version,'digest',encode(sha256(pdf_bytes),'hex'))
   FROM public.issued_certificates WHERE project_id=:'project'::uuid AND organization_id=:'lab'::uuid));
"""
    original = json.loads(sql(evidence))
    check(len(original['results']) == 3 and all(row['status'] == 'approved' and row['approved_by'] == staff for row in original['results'])
          and any(row['approved_by'] == staff for row in original['approvals'])
          and original['certificate']['version'] == 1, 'known populated historical analytical and certificate evidence')

    key = status.get('ANON_KEY') or status['PUBLISHABLE_KEY']
    opener = build_opener(ProxyHandler({}), NoRedirect())

    def request(path, data=None, token=None):
        headers = {'apikey': key, 'Content-Type': 'application/json'}
        if token:
            headers['Authorization'] = 'Bearer ' + token
        req = Request(api + '/' + path, data=None if data is None else json.dumps(data).encode(), headers=headers)
        try:
            response = opener.open(req, timeout=20)
        except HTTPError as exc:
            response = exc
        with response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else None

    login = {'email': STAFF, 'password': PASSWORD}
    code, session = request('auth/v1/token?grant_type=password', login)
    check(code == 200 and session['user']['id'] == staff, 'real separate retained staff session')
    token = session['access_token']
    refresh = session['refresh_token']
    projects = 'rest/v1/projects?select=id&id=eq.' + PROJECT
    check(request(projects, token=token) == (200, [{'id': PROJECT}]), 'staff can read own released project before revocation')

    def sign_in(browser, email):
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', email)
        browser.fill('#login-password', PASSWORD)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'authenticated browser', seconds=60)

    # Independent analyst sessions: the real released pilot sample is a
    # stable read-only fixture; existing API rehearsals verify write denial.
    analyst_fixtures = json.loads(sql("""
SELECT jsonb_agg(jsonb_build_object('email',u.email,'actor',u.id,'slug',d.slug,
 'label',s.sample_id || ' / ' || p.abbreviation) ORDER BY d.slug)
FROM public.results r JOIN public.samples s ON s.id=r.sample_id
 JOIN public.parameter_configs pc ON pc.id=r.parameter_config_id
 JOIN public.parameters p ON p.id=pc.parameter_id
 JOIN public.departments d ON d.id=p.department_id
 JOIN auth.users u ON u.id=r.entered_by
 JOIN public.user_roles ur ON ur.user_id=u.id AND ur.organization_id=:'lab'::uuid AND ur.department_id=d.id
WHERE s.project_id=:'project'::uuid AND r.organization_id=:'lab'::uuid
 AND u.email IN ('ci-pilot-wet_chemistry_analyst@lablogic.test',
 'ci-pilot-instrumentation_analyst@lablogic.test','ci-pilot-microbiology_analyst@lablogic.test')
 AND (SELECT count(*) FROM public.user_roles z WHERE z.user_id=u.id)=1;
"""))
    check(len(analyst_fixtures) == 3 and len({f['actor'] for f in analyst_fixtures}) == 3
          and len({f['slug'] for f in analyst_fixtures}) == 3, 'three independent assigned analysts')
    for fixture in analyst_fixtures:
        sql("UPDATE public.profiles SET has_completed_tour=true WHERE organization_id=:'lab'::uuid AND id=:'actor'::uuid;",
            {'actor': fixture['actor']})
        with Browser() as analyst:
            sign_in(analyst, fixture['email'])
            entry = '/results/' + fixture['slug']
            analyst.go(ORIGIN + entry + '?project=' + PROJECT)
            analyst.expect_text('Results Entry')
            def entry_cells():
                return analyst.command('POST', '/execute/sync', {'args': [], 'script': """
                  return [...document.querySelectorAll('input[aria-label^="SYN-HTTP-001 / "]')]
                    .map(e=>({label:e.getAttribute('aria-label'),disabled:e.disabled}));
                """})
            wait_for(lambda: entry_cells() == [{'label': fixture['label'], 'disabled': True}],
                     'own department approved entry only, immutable after release')
            links = analyst.command('POST', '/execute/sync', {'args': [], 'script': """
              return [...document.querySelectorAll('#app-sidebar nav a')].map(a=>a.getAttribute('href'));
            """})
            check(entry in links and not any(f['slug'] != fixture['slug'] and '/results/'+f['slug'] in links for f in analyst_fixtures),
                  'sidebar only shows assigned departments')
            check(not any(path in links for path in ['/review','/reports','/validations','/config/parameters','/admin/users']),
                  'analyst sidebar hides unauthorized routes')
            check(not analyst.command('POST', '/execute/sync', {'args': [], 'script': """
              return [...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Start Analysis');
            """}), 'analyst cannot start supervisor-only analysis')
            for other in analyst_fixtures:
                if other['slug'] != fixture['slug']:
                    analyst.go(ORIGIN + '/results/' + other['slug'] + '?project=' + PROJECT)
                    analyst.expect_text('Department access restricted')
                    check(not entry_cells(), 'other department has no visible result grid')
            for denied in ['/review','/reports','/completed','/validations','/config/parameters','/admin/users','/setup']:
                analyst.go(ORIGIN + denied)
                analyst.expect_text('Access Denied')
                analyst.expect_text('Return to dashboard')
                check(not entry_cells(), 'denied route has no result grid')
            analyst.click("a[href='/']")
            wait_for(lambda: analyst.path() == '/', 'denied-page return navigation')
    print('ROLE-03/04/05/07 and RES-02: three actual analyst browser sessions, own read-only department grid, denied cross-department routes and restricted navigation verified.', flush=True)

    with Browser() as staff_browser, Browser(serve_application=False) as admin_browser:
        sign_in(staff_browser, STAFF)
        # QA-only route access is checked before the role is removed.
        staff_browser.go(ORIGIN + '/review')
        staff_browser.expect_text('Review & Approval')
        staff_browser.element("a[href='/reports']")
        staff_browser.click("a[href='/reports']")
        staff_browser.expect_text('Reports & Release')
        check(not staff_browser.command('POST', '/execute/sync', {'args': [], 'script': """
          return [...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Release Project');
        """}), 'QA-only report access does not imply release authority')
        staff_browser.go(ORIGIN + '/completed')
        staff_browser.expect_text('Synthetic authenticated entry')
        sign_in(admin_browser, ADMIN)
        admin_browser.go(ORIGIN + '/admin/users')
        admin_browser.expect_text(STAFF)
        # ROLE-11/15: actual browser sees descriptions and only permissible
        # assignments for an administrator; a separate analytical role can be
        # assigned and removed without touching administrative access.
        admin_browser.click("//summary[normalize-space(.)='Role descriptions']", using='xpath')
        admin_browser.expect_text('Manage laboratory settings, staff, assignments and configuration.')
        admin_browser.expect_text('Analytical review and approval require the separately assigned authorized roles.')
        admin_browser.expect_text('Enter results for their assigned department.')
        admin_browser.expect_text('Review and validate analyst entries for their assigned department before QA approval')
        admin_browser.expect_text('Final QA approval of results; release is governed by separate release permissions.')
        admin_browser.fill('[aria-label="Search staff"]', ADMIN)
        admin_browser.button('Add Role')
        admin_browser.expect_text('Assign a role to CI Pilot Archive Admin')
        admin_browser.click('#staff-role-select')
        def role_options():
            return admin_browser.command('POST', '/execute/sync', {'args': [], 'script': """
              return [...document.querySelectorAll('[role="option"]')].map(e=>e.textContent.trim()).sort();
            """})
        wait_for(lambda: role_options() == ['Analyst', 'Lab Supervisor', 'QA Officer'], 'administrator duplicate role excluded')
        admin_browser.click("//*[@role='option' and normalize-space(.)='QA Officer']", using='xpath')
        admin_browser.button('Assign Role')
        # A self-role change remounts the authenticated workspace, so the
        # toast may disappear. Verify the persisted role and refreshed UI.
        wait_for(lambda: sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'admin'::uuid AND role='qa_officer';", ids) == '1',
                 'independent additional role persisted')
        admin_browser.click('button[aria-label="Remove QA Officer from CI Pilot Archive Admin"]')
        admin_browser.command('POST', '/alert/accept', {})
        wait_for(lambda: sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'admin'::uuid AND role='qa_officer';", ids) == '0',
                 'additional role removed')
        check(sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'admin'::uuid AND role='admin';", ids) == '1',
              'original administrator role retained')
        print('ROLE-11/15: actual role descriptions, duplicate administrator exclusion and permitted QA assignment/removal verified.', flush=True)
        admin_browser.fill('[aria-label="Search staff"]', STAFF)
        remove = 'button[aria-label="Remove QA Officer from CI Pilot QA"]'
        admin_browser.click(remove)
        admin_browser.command('POST', '/alert/accept', {})
        admin_browser.expect_text('No roles assigned')
        check(sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'staff'::uuid;", ids) == '0', 'role removal persisted')
        # Rehydrate on a real application's focus event without changing sign-in.
        staff_browser.command('POST', '/execute/sync', {'args': [], 'script': "window.dispatchEvent(new Event('focus')); return true;"})
        staff_browser.expect_text('Access Denied')
        check('Synthetic authenticated entry' not in staff_browser.text(), 'revoked role loses previously displayed data')

        admin_browser.click('button[aria-label="Deactivate CI Pilot QA"]')
        admin_browser.expect_text('Deactivate staff access')
        disabled = admin_browser.command('POST', '/execute/sync', {'args': [], 'script': """
          return [...document.querySelectorAll('[role="dialog"] button')].find(b=>b.textContent.trim()==='Confirm deactivation').disabled;
        """})
        check(disabled is True, 'deactivation reason mandatory')
        admin_browser.fill('#staff-deactivation-reason', REASON)
        admin_browser.button('Confirm deactivation')
        admin_browser.expect_text('Access removed')
        check(sql("""
SELECT count(*) FROM public.profiles WHERE id=:'staff'::uuid AND organization_id=:'lab'::uuid
 AND deactivated_at IS NOT NULL AND deactivated_by=:'admin'::uuid;
""", ids) == '1', 'deactivated identity retained in original laboratory')
        check(sql("""
SELECT count(*) FROM public.audit_logs WHERE organization_id=:'lab'::uuid AND entity_type='staff_access'
 AND entity_id=:'staff'::uuid AND user_id=:'admin'::uuid AND reason=:'reason';
""", ids) == '1', 'reason and acting administrator audited')
        check(request(projects, token=token) == (200, []), 'old JWT immediately loses tenant scope')
        staff_browser.command('POST', '/execute/sync', {'args': [], 'script': "window.dispatchEvent(new Event('focus')); return true;"})
        staff_browser.expect_text('Laboratory access deactivated')
        check('Synthetic authenticated entry' not in staff_browser.text(), 'deactivated browser hides historical project')
        staff_browser.button('Sign out')
        staff_browser.expect_sign_in('Synthetic authenticated entry')

    for path, payload in [('auth/v1/token?grant_type=password', login),
                          ('auth/v1/token?grant_type=refresh_token', {'refresh_token': refresh})]:
        code, body = request(path, payload)
        check(400 <= code < 600 and isinstance(body, dict) and 'access_token' not in body,
              'deactivated staff cannot obtain a fresh token')
    check(json.loads(sql(evidence)) == original, 'analytical rows, historical actor approvals and issued certificate bytes unchanged')
    code, session = request('auth/v1/token?grant_type=password', {'email': ADMIN, 'password': PASSWORD})
    check(code == 200 and session['user']['id'] == admin, 'remaining administrator can still authenticate')
    # ROLE-12: original registration laboratory has a separate last administrator.
    # Existing concurrent DB rehearsal checks backend races. The browser must
    # independently disable removal rather than relying on a failed API write.
    initial_email = os.environ['TEST_EMAIL']
    check(initial_email == 'ci-admin@lablogic.test', 'known synthetic founder only')
    check(sql("""
SELECT count(*) FROM public.user_roles ur JOIN public.organizations o ON o.id=ur.organization_id
 WHERE o.slug='ci-laboratory' AND ur.role='admin';
""") == '1', 'one remaining administrator in registration lab')
    with Browser() as founder_browser:
        founder_browser.go(ORIGIN + '/auth')
        founder_browser.fill('#login-email', initial_email)
        founder_browser.fill('#login-password', os.environ['TEST_PASSWORD'])
        founder_browser.button('Sign In')
        wait_for(lambda: founder_browser.path() != '/auth', 'founder authenticated', seconds=60)
        founder_browser.go(ORIGIN + '/admin/users')
        founder_browser.expect_text(initial_email)
        founder_browser.fill('[aria-label="Search staff"]', initial_email)
        wait_for(lambda: founder_browser.command('POST', '/execute/sync', {'args': [], 'script': """
          const b=document.querySelector('button[aria-label="Remove Administrator from CI Admin"]');
          return !!b && b.disabled && b.title==='Last administrator cannot be removed';
        """}), 'last administrator removal disabled')
        print('ROLE-12: actual browser disabled last administrator removal.', flush=True)
    print('ROLE-13/14: separate browser role removal and focus rehydration, reasoned staff deactivation, old JWT denial, fresh login/refresh refusal and unchanged historical analytical evidence verified.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local offboarding browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local offboarding verification failed: ' + type(exc).__name__)
