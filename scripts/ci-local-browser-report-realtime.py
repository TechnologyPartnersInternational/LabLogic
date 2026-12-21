#!/usr/bin/env python3
"""TEN-13: two actual reports sessions with positive/negative realtime controls."""
import json
import os
from pathlib import Path
import re
import subprocess
import time
from urllib.parse import urlsplit
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for


def check(condition, label):
    if not condition:
        raise AssertionError(label)


class ReportBrowser(Browser):
    # Enable network event collection only for this disposable rehearsal.
    def raw(self, method, path, body=None):
        if method == 'POST' and path == '/session':
            body['capabilities']['alwaysMatch']['goog:loggingPrefs'] = {'performance': 'ALL'}
        return super().raw(method, path, body)

    def report_events(self):
        # Never emit raw performance logs: frames can contain local auth tokens.
        # Keep only the narrow metadata needed to prove receipt/isolation.
        events = []
        for entry in self.command('POST', '/log', {'type': 'performance'}):
            envelope = json.loads(entry['message'])['message']
            if envelope.get('method') != 'Network.webSocketFrameReceived':
                continue
            frame = envelope.get('params', {}).get('response', {})
            if frame.get('opcode') != 1:
                continue
            try:
                message = json.loads(frame.get('payloadData', ''))
            except (ValueError, TypeError):
                continue
            if isinstance(message, list) and len(message) == 5:
                _, _, topic, event, payload = message
            elif isinstance(message, dict):
                topic, event, payload = (message.get(k) for k in ('topic', 'event', 'payload'))
            else:
                continue
            if not isinstance(topic, str) or not topic.startswith('realtime:reports-read-') or not isinstance(payload, dict):
                continue
            if event == 'phx_reply' and payload.get('status') == 'ok':
                bindings = payload.get('response', {}).get('postgres_changes', [])
                if any(x.get('table') == 'report_refresh_signals' and x.get('event') == 'UPDATE' for x in bindings):
                    events.append(('joined', topic, None, None, None))
            if event == 'postgres_changes':
                data = payload.get('data', {})
                record = data.get('record') or data.get('new') or {}
                if data.get('table') == 'report_refresh_signals' and data.get('type') in ('INSERT', 'UPDATE'):
                    check(set(record) == {'project_id', 'organization_id', 'revision'}, 'only opaque invalidation metadata delivered')
                    events.append(('signal', topic, record.get('project_id'), record.get('organization_id'), record.get('revision')))
                elif data.get('table') in ('results', 'samples', 'projects'):
                    raise AssertionError('raw analytical or project row delivered to Reports')
        return events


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
           '-v', 'ON_ERROR_STOP=1', '-qAt']

    def sql(source, **variables):
        args = cmd.copy()
        for name, value in variables.items():
            args.extend(['-v', name + '=' + value])
        return subprocess.check_output(args, input=source, text=True, timeout=30).strip()

    check(sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == '1', 'disposable registration required')
    check(sql("SELECT count(*) FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='report_refresh_signals';") == '1',
          'TEN-13: refresh signals not in local realtime publication; cannot prove actual event delivery')
    scale = 'f3504000-0000-4000-8000-000000000001'
    workflow = 'f6000000-0000-4000-8000-000000000001'

    def actor(lab, email, role):
        value = sql("""SELECT p.id FROM public.profiles p JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=p.organization_id
 WHERE p.organization_id=:'lab'::uuid AND p.email=:'email' AND p.deactivated_at IS NULL AND u.role=:'role'::public.lab_role
 AND (SELECT count(*) FROM public.user_roles z WHERE z.user_id=p.id)=1;""", lab=lab, email=email, role=role)
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', value)), 'independent browser role required')
        return value

    a = dict(lab=scale, project='f3504300-0000-4000-8000-000000000004',
             sample='f3504300-0000-4000-8000-000000000005', result='f3504300-0000-4000-8000-000000000006',
             client='f3504000-0000-4000-8000-000000000003', title='CI Realtime Lab A', matrix='surface_water',
             config=sql("""SELECT c.id FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE c.organization_id=:'lab'::uuid AND c.matrix='surface_water' AND p.abbreviation='SP1';""", lab=scale),
             analyst=actor(scale, 'ci-scale-analyst@lablogic.test', 'wet_chemistry_analyst'),
             supervisor=actor(scale, 'ci-scale-supervisor@lablogic.test', 'lab_supervisor'),
             qa=actor(scale, 'ci-scale-qa@lablogic.test', 'qa_officer'))
    b = dict(lab=workflow, project='f6011000-0000-4000-8000-000000000004',
             sample='f6011000-0000-4000-8000-000000000005', result='f6011000-0000-4000-8000-000000000006',
             client='f6000000-0000-4000-8000-000000000009', title='CI Realtime Lab B', matrix='water',
             config='f6000000-0000-4000-8000-000000000014', analyst='f6000000-0000-4000-8000-000000000003',
             supervisor='f6000000-0000-4000-8000-000000000004',
             qa=actor(workflow, 'ci-browser-flags-qa@lablogic.test', 'qa_officer'))
    check(a['lab'] != b['lab'] and a['qa'] != b['qa'], 'separate laboratories and observers')
    for x in (a, b):
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', x['config'])), 'one local parameter configuration')
        sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES(:'project','CI-RT',:'title',:'client',:'lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES(:'sample',:'project','CI-RT-S1',:'matrix',current_date,:'lab');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'analyst','role','authenticated')::text,true);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl)
 VALUES(:'result',:'sample',:'config',auth.uid(),:'lab','1.2',1.2,'mg/L','mg/L',false);
SELECT public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),:'project',
 (SELECT p.department_id FROM public.parameters p JOIN public.parameter_configs c ON c.parameter_id=p.id AND c.organization_id=p.organization_id WHERE c.id=:'config'::uuid),
 jsonb_build_array(jsonb_build_object('id',:'result','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id=:'result'::uuid))));
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'supervisor','role','authenticated')::text,true);
SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),:'project','pending_review','approve',
 jsonb_build_array(jsonb_build_object('id',:'result','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id=:'result'::uuid))));
COMMIT;
""", **x)
        check(sql("SELECT status FROM public.results WHERE id=:'result'::uuid AND organization_id=:'lab'::uuid;", **x) == 'reviewed', 'independently reviewed fixture')

    def signin(browser, email, password, own, foreign):
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', email)
        browser.fill('#login-password', password)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'synthetic QA sign-in', seconds=60)
        browser.go(ORIGIN + '/reports')
        browser.expect_text('Reports & Release')
        browser.expect_text(own['title'])
        check(foreign['title'] not in browser.text(), 'foreign project not rendered')

    def row_text(browser, fixture):
        return browser.command('POST', '/execute/sync', {'args': [fixture['title']], 'script':
            "return [...document.querySelectorAll('tr')].find(r=>r.textContent.includes(arguments[0]))?.innerText || '';"})

    def approve(x):
        sql("""BEGIN; SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'qa','role','authenticated')::text,true);
SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),:'project','reviewed','approve',
 jsonb_build_array(jsonb_build_object('id',:'result','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id=:'result'::uuid))));
COMMIT;""", **x)
        check(sql("SELECT count(*) FROM public.results WHERE id=:'result'::uuid AND status='approved' AND approved_by=:'qa'::uuid;", **x) == '1', 'committed independent QA approval')
        revision = sql("SELECT revision FROM public.report_refresh_signals WHERE project_id=:'project'::uuid AND organization_id=:'lab'::uuid;", **x)
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', revision)), 'committed opaque refresh revision')
        return revision

    with ReportBrowser() as lab_a, ReportBrowser(serve_application=False) as lab_b:
        signin(lab_a, 'ci-scale-qa@lablogic.test', 'ci-scale-review-Only-9z!', a, b)
        signin(lab_b, 'ci-browser-flags-qa@lablogic.test', 'ci-local-only-Recorded-Flags-Passw0rd', b, a)
        seen_a, seen_b = [], []

        def drain():
            seen_a.extend(lab_a.report_events())
            seen_b.extend(lab_b.report_events())
            return True

        def joined():
            drain()
            return all(any(e[0] == 'joined' and e[1].startswith('realtime:reports-read-' + x['lab'] + '-' + x['qa']) for e in events)
                       for x, events in ((a, seen_a), (b, seen_b)))

        wait_for(joined, 'both actual reports subscriptions acknowledged', seconds=30)
        check('Pending' in row_text(lab_a, a) and 'Pending' in row_text(lab_b, b), 'initial pending report rows')

        def positive(x, events, browser, revision):
            drain()
            return (any(e[0] == 'signal' and e[2:] == (x['project'], x['lab'], revision) for e in events)
                    and 'Ready' in row_text(browser, x))

        revision_a = approve(a)
        wait_for(lambda: positive(a, seen_a, lab_a, revision_a), 'own Lab A approval signal received via actual websocket and Reports refreshed', seconds=20)
        check('Pending' in row_text(lab_b, b), 'Lab B report unaffected by A approval')
        revision_b = approve(b)
        wait_for(lambda: positive(b, seen_b, lab_b, revision_b), 'own Lab B approval signal received via actual websocket and Reports refreshed', seconds=20)
        # Positive B control is committed after A; drain late frames in both
        # clients. Never count an inactive/unsubscribed listener as isolation.
        until = time.monotonic() + 3
        while time.monotonic() < until:
            drain()
            time.sleep(0.2)
        for x, foreign, events, browser in ((a, b, seen_a, lab_a), (b, a, seen_b, lab_b)):
            check(not any(e[0] == 'signal' and (e[2] == foreign['project'] or e[3] != x['lab']) for e in events),
                  'foreign refresh signal never delivered to active reports socket')
            check(foreign['title'] not in browser.text() and 'Ready' in row_text(browser, x), 'reports retain own data only')
    print('TEN-13: both reports subscriptions acknowledged; independent approvals delivered as exact own opaque refresh revisions, refreshed own report rows, and no foreign signal or report row delivered.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local reports realtime browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local reports realtime verification failed: ' + type(exc).__name__)
