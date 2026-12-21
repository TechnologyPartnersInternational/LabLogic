#!/usr/bin/env python3
"""VAL-09: stored warning delivery and actual authorized destinations, local CI only."""
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import urlsplit
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for

LAB = 'f3504000-0000-4000-8000-000000000001'
PROJECT = 'f3504200-0000-4000-8000-000000000004'
SAMPLE = 'f3504200-0000-4000-8000-000000000005'
RESULT = 'f3504200-0000-4000-8000-000000000006'
FLAG = 'f3504200-0000-4000-8000-000000000007'
MARKER = 'CI-WARNING-ROUTE-S1'
WARNING = 'Synthetic warning routing check'
PASSWORD = 'ci-scale-review-Only-9z!'


def check(condition, label):
    if not condition:
        raise AssertionError(label)


def main():
    check(os.environ.get('CI') == os.environ.get('GITHUB_ACTIONS') == 'true', 'CI only')
    status = json.loads(subprocess.check_output(['supabase', 'status', '-o', 'json'], stderr=subprocess.DEVNULL))
    endpoint = urlsplit(status['API_URL'])
    check(endpoint.scheme == 'http' and endpoint.hostname in ('127.0.0.1', 'localhost')
          and endpoint.port and not endpoint.username and not endpoint.password, 'local API only')
    config = re.search(r'^project_id = "([a-zA-Z0-9_-]+)"$', Path('supabase/config.toml').read_text(), re.M)
    check(config is not None, 'local DB container required')
    cmd = ['docker', 'exec', '-i', 'supabase_db_' + config.group(1), 'sh', '-c',
           'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', 'sh',
           'psql', '-X', '-w', '-h', '/var/run/postgresql', '-U', 'supabase_admin', '-d', 'postgres',
           '-v', 'ON_ERROR_STOP=1', '-qAt', '-v', 'lab=' + LAB, '-v', 'project=' + PROJECT,
           '-v', 'sample=' + SAMPLE, '-v', 'result=' + RESULT, '-v', 'flag=' + FLAG,
           '-v', 'marker=' + MARKER, '-v', 'warning=' + WARNING]

    def sql(source, **variables):
        args = cmd.copy()
        for name, value in variables.items():
            args.extend(['-v', name + '=' + value])
        return subprocess.check_output(args, input=source, text=True, timeout=30).strip()

    check(sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == '1', 'disposable registration required')
    check(sql("SELECT count(*) FROM public.samples WHERE project_id='f3504000-0000-4000-8000-000000000004' AND organization_id=:'lab'::uuid AND status='completed';") == '100', 'scale fixture required')
    actors = {}
    for role, grant in {'admin': 'admin', 'analyst': 'wet_chemistry_analyst', 'supervisor': 'lab_supervisor', 'qa': 'qa_officer'}.items():
        actor = sql("""SELECT p.id FROM public.profiles p JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=p.organization_id
 WHERE p.organization_id=:'lab'::uuid AND p.email=:'email' AND p.deactivated_at IS NULL AND u.role=:'grant'::public.lab_role
 AND (SELECT count(*) FROM public.user_roles z WHERE z.user_id=p.id)=1;""", email='ci-scale-' + role + '@lablogic.test', grant=grant)
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', actor)), 'independent fixture actor: ' + role)
        actors[role] = actor
    check(len(set(actors.values())) == 4, 'separate identities')
    sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'project','CI-WARNING-ROUTE','CI Warning Routing Project','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES(:'sample',:'project',:'marker','surface_water',current_date,:'lab');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'analyst','role','authenticated')::text,true);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl)
 SELECT :'result',:'sample',c.id,auth.uid(),:'lab','draft','1.2',1.2,'mg/L','mg/L',false
 FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE c.organization_id=:'lab'::uuid AND p.abbreviation='SP1' AND c.matrix='surface_water';
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES(:'flag',:'result','CI-ROUTE',:'warning','warning',:'lab');
COMMIT;
""", analyst=actors['analyst'])

    def notices():
        return json.loads(sql("""SELECT coalesce(jsonb_agg(to_jsonb(n) ORDER BY user_id),'[]'::jsonb)
 FROM public.notifications n WHERE entity_type='validation_error' AND entity_id=:'flag'::uuid;"""))

    destinations = {'admin': ('/validations', 'Recorded validation flags'),
                    'qa': ('/validations', 'Recorded validation flags'),
                    'analyst': ('/results', 'Results Entry')}
    expected = {actors[r]: path for r, (path, _) in destinations.items()}
    before = notices()
    check(len(before) == 3 and {n['user_id']: n['link'] for n in before} == expected,
          'exact recipients and allowed destinations; no supervisor or foreign row')
    check(all(n['organization_id'] == LAB and n['title'] == 'Validation Error' and n['type'] == 'warning'
              and MARKER in n['message'] and WARNING in n['message'] and not n['read'] and not n['dismissed']
              for n in before), 'exact new warning notice content')

    def signin(browser, email, password):
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', email)
        browser.fill('#login-password', password)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'synthetic sign-in', seconds=60)

    def open_inbox(browser, actor):
        unread = sql("SELECT count(*) FROM public.notifications WHERE user_id=:'actor'::uuid AND NOT read AND NOT dismissed;", actor=actor)
        browser.click('button[aria-label="Notifications (' + unread + ' unread)"]')
        browser.expect_text('Notifications')

    for role, (path, heading) in destinations.items():
        actor = actors[role]
        with Browser() as browser:
            signin(browser, 'ci-scale-' + role + '@lablogic.test', PASSWORD)
            open_inbox(browser, actor)
            browser.click("//button[@aria-label='Validation Error (unread)' and contains(.,'" + MARKER + "')]", 'xpath')
            wait_for(lambda: browser.path() == path or (path == '/results' and browser.path().startswith('/results/')),
                     'warning route authorized for ' + role)
            browser.expect_text(heading)
            if path == '/validations':
                browser.expect_text(WARNING)
            check('Access Denied' not in browser.text(), 'warning destination authorized')
            wait_for(lambda: any(n['user_id'] == actor and n['read'] and not n['dismissed'] for n in notices()),
                     'exact warning receipt persisted for ' + role)
    for email, password in [('ci-scale-supervisor@lablogic.test', PASSWORD), (os.environ['TEST_EMAIL'], os.environ['TEST_PASSWORD'])]:
        check(email in ('ci-scale-supervisor@lablogic.test', 'ci-admin@lablogic.test'), 'synthetic excluded recipient only')
        with Browser() as browser:
            signin(browser, email, password)
            excluded = sql("SELECT id FROM public.profiles WHERE email=:'email' AND organization_id IS NOT NULL AND deactivated_at IS NULL;", email=email)
            check(bool(re.fullmatch(r'[0-9a-f-]{36}', excluded)), 'excluded synthetic identity')
            open_inbox(browser, excluded)
            check(MARKER not in browser.text() and WARNING not in browser.text(), 'excluded recipient inbox has no warning')
    after = notices()
    immutable = lambda rows: {n['id']: {k: v for k, v in n.items() if k != 'read'} for n in rows}
    check(len(after) == 3 and all(n['read'] for n in after) and immutable(before) == immutable(after),
          'all exact receipts persisted; addressed rows and content unchanged')
    print('VAL-09: stored warning trigger, exact analyst/QA/admin recipients, actual allowed browser links and receipts, supervisor/foreign exclusion verified. Automatic scientific warning generation remains separate.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local warning routing browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local warning routing verification failed: ' + type(exc).__name__)
