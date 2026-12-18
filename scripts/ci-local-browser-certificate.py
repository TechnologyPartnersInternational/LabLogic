#!/usr/bin/env python3
"""Actual browser retrieval of immutable certificates by a synthetic supervisor-only reader."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from urllib.parse import urlsplit
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for

PROJECT = 'f3300000-0000-4000-8000-000000000008'
LAB = 'f3300000-0000-4000-8000-000000000001'
EMAIL = 'ci-certificate-reader@lablogic.test'
PASSWORD = 'ci-local-only-Certificate-Passw0rd'
NUMBER = 'COA-' + PROJECT.replace('-', '').upper()


def check(condition, label):
    if not condition:
        raise AssertionError(label)


def main():
    check(os.environ.get('CI') == os.environ.get('GITHUB_ACTIONS') == 'true', 'CI only')
    status = json.loads(subprocess.check_output(['supabase', 'status', '-o', 'json'], stderr=subprocess.DEVNULL))
    p = urlsplit(status['API_URL'])
    check(p.scheme == 'http' and p.hostname in ('127.0.0.1', 'localhost') and p.port
          and not p.username and not p.password, 'local API only')
    m = re.search(r'^project_id = "([a-zA-Z0-9_-]+)"$', Path('supabase/config.toml').read_text(), re.M)
    check(m is not None, 'local database container')
    cmd = ['docker', 'exec', '-i', 'supabase_db_' + m.group(1), 'sh', '-c',
           'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', 'sh',
           'psql', '-X', '-w', '-h', '/var/run/postgresql', '-U', 'supabase_admin', '-d', 'postgres',
           '-v', 'ON_ERROR_STOP=1', '-qAt', '-v', 'project=' + PROJECT, '-v', 'lab=' + LAB, '-v', 'email=' + EMAIL]

    def sql(source):
        return subprocess.check_output(cmd, input=source, text=True, timeout=30).strip()

    check(sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == '1',
          'disposable registration fixture required')
    check(sql("""
SELECT count(*) FROM public.user_roles u JOIN auth.users a ON a.id=u.user_id
 WHERE a.email=:'email';
""") == '1', 'reader has exactly one role')
    check(sql("""
SELECT count(*) FROM public.user_roles u JOIN auth.users a ON a.id=u.user_id
 JOIN public.profiles p ON p.id=a.id AND p.organization_id=u.organization_id
 WHERE a.email=:'email' AND u.organization_id=:'lab'::uuid AND u.role='lab_supervisor'
 AND u.department_id='f3300000-0000-4000-8000-000000000006';
""") == '1', 'assigned supervisor-only reader')
    # Fixture-only setup: bypass onboarding, not authentication or reporting authorization.
    sql("""
UPDATE public.profiles SET has_completed_tour=true WHERE organization_id=:'lab'::uuid
 AND id=(SELECT id FROM auth.users WHERE email=:'email');
""")
    evidence_query = """
SELECT jsonb_build_object('code',p.code,'title',p.title,'name',p.released_by_name,'note',p.release_notes,
 'date',to_char(p.results_issued_date,'DD Mon YYYY'),
 'time',to_char(p.released_at AT TIME ZONE 'Africa/Lagos','DD Mon YYYY, HH24:MI:SS'),
 'versions',(SELECT jsonb_object_agg(v,d) FROM (
 SELECT version v,encode(sha256(pdf_bytes),'hex') d FROM public.issued_certificates WHERE project_id=p.id
 UNION ALL SELECT version,encode(sha256(pdf_bytes),'hex') FROM public.issued_certificate_amendments WHERE project_id=p.id
 ) artifacts)) FROM public.projects p WHERE p.id=:'project'::uuid AND p.organization_id=:'lab'::uuid
 AND p.status='completed' AND p.released_at IS NOT NULL;
"""
    expected = json.loads(sql(evidence_query))
    check(expected['code'] == 'HARD-01' and expected['title'] == 'Synthetic hardness'
          and expected['name'] == 'Synthetic Release Officer' and expected['note'], 'known released synthetic project')
    check(set(expected['versions']) == {'1', '2', '3'} and len(set(expected['versions'].values())) == 3,
          'three distinct stored versions')

    with tempfile.TemporaryDirectory(prefix='lablogic-ci-download-') as downloads, Browser() as browser:
        browser.command('POST', '/goog/cdp/execute', {'cmd': 'Browser.setDownloadBehavior',
                        'params': {'behavior': 'allow', 'downloadPath': downloads}})
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', EMAIL)
        browser.fill('#login-password', PASSWORD)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'reader authenticated', seconds=60)
        browser.go(ORIGIN + '/completed')
        browser.expect_text('Synthetic hardness')
        browser.expect_text(expected['name'])
        browser.expect_text(expected['note'])
        browser.expect_text(expected['date'])
        browser.expect_text(expected['time'])
        browser.click("//tr[.//a[normalize-space(.)='HARD-01']]//button[normalize-space(.)='Issued certificate']", 'xpath')
        browser.expect_text('Permanent certificate record')
        check('Authorize and store original' not in browser.text() and 'Authorize amended certificate' not in browser.text(),
              'reader is not offered issuance or amendment')

        def retrieve(button, version):
            browser.button(button)
            browser.expect_text(NUMBER + ' / version ' + str(version))
            browser.expect_text('Authorized by: CI Certificate QA')
            browser.expect_text('Release date: ' + expected['date'])
            target = Path(downloads) / (NUMBER + '_v' + str(version) + '.pdf')
            wait_for(target.is_file, 'actual versioned PDF download', seconds=60)
            data = target.read_bytes()
            check(data.startswith(b'%PDF-') and hashlib.sha256(data).hexdigest() == expected['versions'][str(version)],
                  'download matches stored artifact byte-for-byte')

        retrieve('Retrieve stored original', 1)
        browser.fill('[role="dialog"] input[type="number"]', '2')
        retrieve('Retrieve selected version', 2)
        retrieve('Retrieve latest issued version', 3)
        check(len(list(Path(downloads).glob('*.pdf'))) == 3, 'exact three browser downloads')
        browser.go(ORIGIN + '/projects/' + PROJECT)
        browser.expect_text('HARD-S1')
        browser.expect_text('1/1 completed / released (recorded sample status)')
    check(json.loads(sql(evidence_query)) == expected, 'retrieval did not mutate release or issued bytes')
    print('Actual browser: released project, recorded releaser/note/WAT, supervisor-only original/selected/latest PDF downloads and byte identity verified.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local certificate browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local certificate verification failed: ' + type(exc).__name__)
