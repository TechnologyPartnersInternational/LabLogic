#!/usr/bin/env python3
"""VAL-05/06: browser acknowledgement of stored flags, isolated synthetic CI only."""
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, ProxyHandler, HTTPRedirectHandler
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for

LAB = 'f6000000-0000-4000-8000-000000000001'
PROJECT = 'f6010000-0000-4000-8000-000000000010'
RESULT = 'f6010000-0000-4000-8000-000000000015'
FLAG = 'f6010000-0000-4000-8000-000000000016'
EMAIL = 'ci-browser-flags-qa@lablogic.test'
NAME = 'CI Recorded Flag QA'
PASSWORD = 'ci-local-only-Recorded-Flags-Passw0rd'
REASON = 'Synthetic independent review of recorded flag'


def check(condition, label):
    if not condition:
        raise AssertionError(label)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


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
           '-v', 'result=' + RESULT, '-v', 'flag=' + FLAG, '-v', 'email=' + EMAIL, '-v', 'name=' + NAME,
           '-v', 'reason=' + REASON]

    def sql(source, **variables):
        args = cmd.copy()
        for key, value in variables.items():
            args.extend(['-v', key + '=' + value])
        return subprocess.check_output(args, input=source, text=True, timeout=30).strip()

    check(sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == '1', 'disposable registration required')
    check(sql("SELECT count(*) FROM public.projects WHERE id='f6000000-0000-4000-8000-000000000010' AND organization_id=:'lab'::uuid AND status='completed';") == '1', 'restored workflow fixture required')
    original = sql("SELECT jsonb_agg(to_jsonb(v) ORDER BY id) FROM public.validation_errors v WHERE result_id='f6000000-0000-4000-8000-000000000015';")
    key = status.get('ANON_KEY') or status['PUBLISHABLE_KEY']
    opener = build_opener(ProxyHandler({}), NoRedirect())
    signup = Request(status['API_URL'].rstrip('/') + '/auth/v1/signup',
                     data=json.dumps({'email': EMAIL, 'password': PASSWORD}).encode(),
                     headers={'apikey': key, 'Content-Type': 'application/json'})
    with opener.open(signup, timeout=20) as response:
        payload = json.loads(response.read())
    actor = (payload.get('user') or payload).get('id')
    check(isinstance(actor, str) and re.fullmatch(r'[0-9a-f-]{36}', actor), 'real synthetic QA identity')
    # Prepare a new active project only; preserve the earlier restored release.
    # Entry, flag creation, submission and supervisor approval use independent actor claims.
    prepared = sql("""
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name=:'name',has_completed_tour=true
 WHERE id=:'actor'::uuid AND organization_id IS NULL
 AND EXISTS(SELECT 1 FROM auth.users WHERE id=:'actor'::uuid AND email=:'email');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT id,'qa_officer',organization_id FROM public.profiles WHERE id=:'actor'::uuid AND organization_id=:'lab'::uuid;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'project','WF-BROWSER','Synthetic recorded flags browser','f6000000-0000-4000-8000-000000000009',:'lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES('f6010000-0000-4000-8000-000000000011',:'project','WF-BROWSER-S1','water',current_date,:'lab');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit)
 VALUES(:'result','f6010000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',auth.uid(),:'lab','1.2',1.2,'mg/L','mg/L');
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES(:'flag',:'result','BROWSER-FLAG-1','Synthetic first recorded warning','warning',:'lab'),
 ('f6010000-0000-4000-8000-000000000018',:'result','BROWSER-FLAG-2','Synthetic second recorded warning','warning',:'lab');
SELECT public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),:'project','f6000000-0000-4000-8000-000000000007',
 jsonb_build_array(jsonb_build_object('id',:'result','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id=:'result'::uuid))));
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),:'project','pending_review','approve',
 jsonb_build_array(jsonb_build_object('id',:'result','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id=:'result'::uuid))));
COMMIT;
""", actor=actor)
    check(prepared.splitlines() == ['1', '1'], 'independent submission and supervisor review')
    check(sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'actor'::uuid;", actor=actor) == '1'
          and sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'actor'::uuid AND organization_id=:'lab'::uuid AND role='qa_officer';", actor=actor) == '1', 'QA-only actor')
    result_before = sql("SELECT to_jsonb(r) FROM public.results r WHERE id=:'result'::uuid AND status='reviewed';")
    check(bool(result_before), 'reviewed analytical result exists')
    row = "//article[.//p[contains(.,'BROWSER-FLAG-1')]]"
    with Browser() as browser:
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', EMAIL)
        browser.fill('#login-password', PASSWORD)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'QA sign-in', seconds=60)
        browser.go(ORIGIN + '/validations')
        browser.expect_text('Recorded validation flags')
        browser.expect_text('Synthetic first recorded warning')
        browser.expect_text('Synthetic second recorded warning')
        browser.expect_text('WF-BROWSER-S1 / Workflow parameter')
        browser.click(row + "//button[normalize-space(.)='Acknowledge recorded flag']", using='xpath')
        confirm = "return [...document.querySelectorAll('button')].find(b=>b.textContent.trim()==='Confirm acknowledgement')?.disabled;"
        check(browser.command('POST', '/execute/sync', {'args': [], 'script': confirm}) is True, 'blank reason blocked')
        browser.fill('#reason-' + FLAG, REASON)
        wait_for(lambda: browser.command('POST', '/execute/sync', {'args': [], 'script': confirm}) is False, 'valid reason enables confirm')
        browser.button('Confirm acknowledgement')
        browser.expect_text('Recorded reason: ' + REASON)
        browser.expect_text('Acknowledged at this result revision')
        browser.expect_text(NAME)
        browser.expect_text('Acknowledged result revision:')
        browser.go(ORIGIN + '/validations')
        browser.expect_text('Recorded reason: ' + REASON)
        browser.expect_text('Synthetic second recorded warning')
        check(browser.command('POST', '/execute/sync', {'args': [], 'script': "return [...document.querySelectorAll('article')].find(a=>a.textContent.includes('BROWSER-FLAG-2'))?.textContent.includes('Open recorded flag');"}) is True, 'second flag remains open')
    check(sql("SELECT to_jsonb(r) FROM public.results r WHERE id=:'result'::uuid;") == result_before, 'acknowledgement leaves analytical revision and status unchanged')
    check(sql("""SELECT count(*) FROM public.validation_errors v JOIN public.results r ON r.id=v.result_id
 WHERE v.id=:'flag'::uuid AND v.resolved AND v.resolved_by=:'actor'::uuid AND v.resolved_by_name=:'name'
 AND v.override_reason=:'reason' AND v.resolved_at IS NOT NULL AND v.resolved_result_updated_at=r.updated_at;""", actor=actor) == '1', 'named QA evidence at exact analytical revision')
    check(sql("""SELECT count(*) FROM public.audit_logs WHERE entity_type='validation_errors' AND entity_id=:'flag'::uuid
 AND action='update' AND user_id=:'actor'::uuid AND new_value->>'override_reason'=:'reason';""", actor=actor) == '1', 'accountable audit event')
    check(sql("SELECT jsonb_agg(to_jsonb(v) ORDER BY id) FROM public.validation_errors v WHERE result_id='f6000000-0000-4000-8000-000000000015';") == original, 'historical released flags unchanged')
    with Browser() as foreign:
        check(os.environ['TEST_EMAIL'] == 'ci-admin@lablogic.test', 'synthetic foreign administrator only')
        foreign.go(ORIGIN + '/auth')
        foreign.fill('#login-email', os.environ['TEST_EMAIL'])
        foreign.fill('#login-password', os.environ['TEST_PASSWORD'])
        foreign.button('Sign In')
        wait_for(lambda: foreign.path() != '/auth', 'foreign administrator sign-in', seconds=60)
        foreign.go(ORIGIN + '/validations')
        foreign.expect_text('Recorded validation flags')
        foreign.expect_text('No recorded flags on this page.')
        check('Synthetic first recorded warning' not in foreign.text() and REASON not in foreign.text(), 'other lab cannot read flags or reason')
    print('VAL-05/06: actual independent QA browser stored warning acknowledgement, required reason, retained revision/audit, second open flag and cross-lab denial verified. Automatic scientific warning generation and acceptance policy remain separate.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local flag browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local flag verification failed: ' + type(exc).__name__)
