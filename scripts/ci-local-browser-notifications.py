#!/usr/bin/env python3
"""#8: real browser receipt, routing and inbox changes; disposable CI fixtures only."""
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import urlsplit
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for

LAB = 'f4700000-0000-4000-8000-000000000001'
PROJECT = 'f4800000-0000-4000-8000-000000000005'
MARKER = 'SYN-HTTP-001'
SENTINEL = 'f8000000-0000-4000-8000-000000000090'
ACTORS = (
    ('ci-pilot-wet_chemistry_analyst@lablogic.test', ('Result Reviewed', 'Result Approved', 'Result returned for correction'), '/results', 'Results Entry'),
    ('ci-pilot-instrumentation_analyst@lablogic.test', ('Result Reviewed', 'Result Approved', 'Result returned for correction'), '/results', 'Results Entry'),
    ('ci-pilot-microbiology_analyst@lablogic.test', ('Result Reviewed', 'Result Approved'), '/results', 'Results Entry'),
    ('ci-pilot-certificate-reader@lablogic.test', ('Result awaiting review',), '/review', 'Review & Approval'),
    ('ci-pilot-certificate-qa@lablogic.test', ('Result awaiting QA approval',), '/review', 'Review & Approval'),
    ('ci-pilot-archive-admin@lablogic.test', ('Result Approved',), '/reports', 'Reports & Release'),
)


def check(condition, message):
    if not condition:
        raise AssertionError(message)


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
           '-v', 'sentinel=' + SENTINEL]

    def sql(source, **variables):
        args = cmd.copy()
        for name, value in variables.items():
            args.extend(['-v', name + '=' + value])
        return subprocess.check_output(args, input=source, text=True, timeout=30).strip()

    check(sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == '1', 'disposable registration required')
    check(sql("SELECT count(*) FROM public.projects WHERE organization_id=:'lab'::uuid AND id=:'project'::uuid AND status='completed';") == '1', 'released synthetic workflow fixture required')
    sentinel = sql("SELECT to_jsonb(n) FROM public.notifications n WHERE id=:'sentinel'::uuid AND organization_id<>:'lab'::uuid AND NOT read AND NOT dismissed;")
    check(bool(sentinel), 'foreign laboratory sentinel exists')

    def inbox(actor):
        return json.loads(sql("""
SELECT coalesce(jsonb_agg(to_jsonb(n) ORDER BY created_at DESC,id DESC),'[]'::jsonb)
 FROM public.notifications n WHERE organization_id=:'lab'::uuid AND user_id=:'actor'::uuid;
""", actor=actor))

    def visible(rows):
        return [n for n in rows if not n['dismissed']]

    def open_inbox(browser, rows):
        count = sum(not n['read'] for n in visible(rows))
        browser.click('button[aria-label="Notifications (' + str(count) + ' unread)"]')
        browser.expect_text('Notifications')
        return count

    for email, titles, destination, heading in ACTORS:
        actor = sql("SELECT id FROM public.profiles WHERE email=:'email' AND organization_id=:'lab'::uuid AND deactivated_at IS NULL;", email=email)
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', actor)), 'active synthetic recipient required')
        sql("UPDATE public.profiles SET has_completed_tour=true WHERE id=:'actor'::uuid AND organization_id=:'lab'::uuid;", actor=actor)
        before = inbox(actor)
        check(bool(visible(before)), 'populated real workflow inbox required')
        # Keep every row's immutable content for exact comparison after receipts.
        immutable = lambda rows: {n['id']: {k: v for k, v in n.items() if k not in ('read', 'dismissed')} for n in rows}
        with Browser() as browser:
            browser.go(ORIGIN + '/auth')
            browser.fill('#login-email', email)
            browser.fill('#login-password', 'ci-local-only-Certificate-Passw0rd')
            browser.button('Sign In')
            wait_for(lambda: browser.path() != '/auth', 'recipient signed in', seconds=60)
            for title in titles:
                rows = inbox(actor)
                selected = next((n for n in visible(rows)[:50] if not n['read'] and n['title'] == title and MARKER in n['message']), None)
                check(selected is not None and selected['link'] == destination, 'actual unread workflow notice and correct link: ' + title)
                open_inbox(browser, rows)
                selector = "//button[@aria-label='" + title + " (unread)' and contains(.,'" + MARKER + "')]"
                browser.click(selector, using='xpath')
                wait_for(lambda: browser.path() == destination or (destination == '/results' and browser.path().startswith('/results/')), 'notification routed: ' + title)
                browser.expect_text(heading)
                check('Access Denied' not in browser.text(), 'notification destination authorized')
                wait_for(lambda: any(n['id'] == selected['id'] and n['read'] and not n['dismissed'] for n in inbox(actor)), 'exact receipt persisted')
            rows = inbox(actor)
            open_inbox(browser, rows)
            first = visible(rows)[0]
            # Dismiss the first rendered notice; ordered database identity is checked.
            browser.click('button[aria-label="Dismiss notification"]')
            wait_for(lambda: any(n['id'] == first['id'] and n['dismissed'] for n in inbox(actor)), 'exact single dismissal persisted')
            remaining = visible(inbox(actor))
            if any(not n['read'] for n in remaining):
                browser.button('Mark all read')
                wait_for(lambda: all(n['read'] for n in visible(inbox(actor))), 'bulk read persisted for entire inbox')
            browser.element('button[aria-label="Notifications (0 unread)"]')
            if visible(inbox(actor)):
                wait_for(lambda: browser.command('POST', '/execute/sync', {'args': [], 'script': "return [...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Clear all'&&!b.disabled);"}), 'bulk dismissal enabled')
                browser.button('Clear all')
                wait_for(lambda: not visible(inbox(actor)), 'bulk dismissal persisted for entire inbox')
            browser.expect_text('No notifications')
            check(immutable(inbox(actor)) == immutable(before), 'receipt operations preserve notice contents')
        check(sql("SELECT to_jsonb(n) FROM public.notifications n WHERE id=:'sentinel'::uuid;") == sentinel,
              'foreign laboratory sentinel unchanged')
        print('Browser notification routing, exact read/dismissal, counts and immutable content passed for synthetic recipient.', flush=True)
    print('TEN-10/ROLE-18/REV-14/DASH-06: actual workflow notices opened under separate roles and inbox updates verified. Realtime transport and formal role acceptance remain separate.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local notification browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local notification verification failed: ' + type(exc).__name__)
