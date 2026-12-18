#!/usr/bin/env python3
"""Actual browser retrieval of immutable certificates by a synthetic supervisor-only reader."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, ProxyHandler, HTTPRedirectHandler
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

    def sql(source, variables=None):
        args = cmd.copy()
        for name, value in (variables or {}).items():
            args.extend(['-v', name + '=' + value])
        return subprocess.check_output(args, input=source, text=True, timeout=30).strip()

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
        check('Export laboratory records (JSON)' not in browser.text() and 'Archive JSON' not in browser.text(),
              'supervisor-only reader is not offered administrator archives')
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
    # DATA-08: a separate real administrator uses both single-read and paged
    # archive routes. The foreign registration fixture remains out of scope.
    class NoRedirect(HTTPRedirectHandler):
        def redirect_request(self, *args, **kwargs):
            return None

    admin_email = 'ci-archive-admin@lablogic.test'
    key = status.get('ANON_KEY') or status['PUBLISHABLE_KEY']
    opener = build_opener(ProxyHandler({}), NoRedirect())
    request = Request(status['API_URL'].rstrip('/') + '/auth/v1/signup',
                      data=json.dumps({'email': admin_email, 'password': PASSWORD}).encode(),
                      headers={'apikey': key, 'Content-Type': 'application/json'})
    with opener.open(request, timeout=20) as response:
        user = json.loads(response.read())
    admin = (user.get('user') or user).get('id')
    check(isinstance(admin, str) and re.fullmatch(r'[0-9a-f-]{36}', admin), 'synthetic archive administrator')
    sql("""
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Archive Admin',has_completed_tour=true
 WHERE id=:'admin'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'admin'::uuid AND email=:'admin_email');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT id,'admin',organization_id FROM public.profiles WHERE id=:'admin'::uuid AND organization_id=:'lab'::uuid;
COMMIT;
""", {'admin': admin, 'admin_email': admin_email})
    check(sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'admin'::uuid AND organization_id=:'lab'::uuid AND role='admin';",
              {'admin': admin}) == '1', 'independent archive authorization')
    known = json.loads(sql("""
SELECT jsonb_build_object(
 'projects',(SELECT jsonb_agg(id ORDER BY id) FROM public.projects WHERE organization_id=:'lab'::uuid),
 'samples',(SELECT jsonb_agg(id ORDER BY id) FROM public.samples WHERE organization_id=:'lab'::uuid),
 'results',(SELECT jsonb_agg(id ORDER BY id) FROM public.results WHERE organization_id=:'lab'::uuid),
 'project_samples',(SELECT jsonb_agg(id ORDER BY id) FROM public.samples WHERE project_id=:'project'::uuid AND organization_id=:'lab'::uuid),
 'project_results',(SELECT jsonb_agg(r.id ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
   WHERE s.project_id=:'project'::uuid AND r.organization_id=:'lab'::uuid),
 'project_approvals',(SELECT count(*) FROM public.result_approval_snapshots a JOIN public.samples s ON s.id=a.sample_id
   WHERE s.project_id=:'project'::uuid AND a.organization_id=:'lab'::uuid),
 'project_proofs',(SELECT count(*) FROM public.result_calculation_provenance c JOIN public.samples s ON s.id=c.sample_id
   WHERE s.project_id=:'project'::uuid AND c.organization_id=:'lab'::uuid));
"""))
    check(known['project_approvals'] > 0 and known['project_proofs'] > 0, 'populated historical evidence')
    def read_artifact(row):
        check(row['organization_id'] == LAB and row['project_id'] == PROJECT, 'archived PDF scope')
        content = base64.b64decode(''.join(row['pdf_base64'].split()), validate=True)
        digest = hashlib.sha256(content).hexdigest()
        check(content.startswith(b'%PDF-') and digest == row['pdf_sha256'], 'archive PDF digest')
        return str(row['version']), digest

    with tempfile.TemporaryDirectory(prefix='lablogic-ci-archives-') as downloads, Browser() as browser:
        browser.command('POST', '/goog/cdp/execute', {'cmd': 'Browser.setDownloadBehavior',
                        'params': {'behavior': 'allow', 'downloadPath': downloads}})
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', admin_email)
        browser.fill('#login-password', PASSWORD)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'archive administrator authenticated', seconds=60)
        browser.go(ORIGIN + '/completed')
        browser.expect_text('Synthetic hardness')

        def read_file(name):
            target = Path(downloads) / name
            wait_for(target.is_file, 'actual archive download', seconds=60)
            data = json.loads(target.read_text())
            check(data['schema_version'] == 1 and data['exported_by'] == admin and data['organization_id'] == LAB,
                  'downloaded archive identity')
            return data

        browser.click("//tr[.//a[normalize-space(.)='HARD-01']]//button[normalize-space(.)='Archive JSON']", 'xpath')
        project_archive = read_file('RELEASED_RECORDS_HARD-01_' + PROJECT + '.json')
        check(project_archive['archive_type'] == 'released_project_records' and project_archive['project']['id'] == PROJECT,
              'released project archive scope')
        for collection in ('samples', 'results'):
            check(sorted(row['id'] for row in project_archive[collection]) == known['project_' + collection],
                  'exact released ' + collection)
        check(len(project_archive['approval_snapshots']) == known['project_approvals']
              and len(project_archive['calculation_provenance']) == known['project_proofs'], 'historical evidence exported')
        artifacts = [project_archive['issued_certificate']] + project_archive['certificate_amendments']
        check(dict(map(read_artifact, artifacts)) == expected['versions'], 'all exact project PDF versions in archive')

        browser.button('Export laboratory records (JSON)')
        lab_archive = read_file('LABORATORY_RECORDS_' + LAB + '.json')
        check(lab_archive['archive_type'] == 'laboratory_operational_records'
              and lab_archive['organization']['id'] == LAB
              and lab_archive['coverage']['full_database_backup'] is False, 'tenant operational archive scope')
        for collection in ('projects', 'samples', 'results'):
            check(sorted(row['id'] for row in lab_archive[collection]) == known[collection],
                  'exact laboratory ' + collection)
            check(all(row['organization_id'] == LAB for row in lab_archive[collection]), 'no foreign records')
        artifacts = [row for row in lab_archive['issued_certificates'] + lab_archive['certificate_amendments']
                     if row['project_id'] == PROJECT]
        check(dict(map(read_artifact, artifacts)) == expected['versions'], 'exact laboratory certificate history')

        browser.button('Export large collections (JSON pages)')
        browser.expect_text('Laboratory collection export')
        # Use the rendered collection selector, exercising its real change handler.
        browser.command('POST', '/execute/sync', {'args': [], 'script': """
          const select = document.querySelector('[role="dialog"] select');
          if (!select) throw new Error('archive collection selector missing');
          select.value = 'certificate_amendments';
          select.dispatchEvent(new Event('change', {bubbles: true}));
        """})
        check(browser.command('POST', '/execute/sync', {'args': [], 'script':
              "return document.querySelector('[role=dialog] select').value"}) == 'certificate_amendments',
              'rendered amendment collection selected')
        previous = None
        paged = {}
        # This isolated lab has exactly the two immutable amendment rows.
        for page_number in (1, 2):
            browser.button('Download page ' + str(page_number))
            data = read_file('LAB_RECORDS_' + LAB + '_certificate_amendments_page_' + str(page_number).zfill(5) + '.json')
            check(data['archive_type'] == 'laboratory_operational_page' and data['collection'] == 'certificate_amendments'
                  and data['total_count'] == 2 and data['after'] == previous and len(data['records']) == 1,
                  'exact amendment page scope and cursor')
            version, digest = read_artifact(data['records'][0]['record'])
            check(version not in paged, 'no duplicate amendment')
            paged[version] = digest
            previous = data['next_cursor']
        check(previous is None and paged == {v: expected['versions'][v] for v in ('2', '3')},
              'complete paged byte-identical amendment archive')
        browser.expect_text('2 of 2 records downloaded')
        browser.expect_text('collection complete')
    check(json.loads(sql(evidence_query)) == expected, 'archive downloads did not mutate released records')
    print('DATA-08 browser: independent administrator downloaded exact tenant and released project records, historical evidence and all stored PDF versions; paged amendments complete. Hosted retention and full backup policy not asserted.', flush=True)

    # Exercise actual tenant isolation with the independently registered
    # synthetic administrator, not a combined role or changed session.
    foreign_email = os.environ.get('TEST_EMAIL')
    foreign_password = os.environ.get('TEST_PASSWORD')
    check(foreign_email == 'ci-admin@lablogic.test' and bool(foreign_password),
          'foreign synthetic registration fixture')
    check(sql("""
SELECT count(*) FROM public.profiles p JOIN public.organizations o ON o.id=p.organization_id
 JOIN public.user_roles r ON r.user_id=p.id AND r.organization_id=o.id
 JOIN auth.users a ON a.id=p.id
 WHERE a.email='ci-admin@lablogic.test' AND o.slug='ci-laboratory'
 AND o.id<>:'lab'::uuid AND r.role='admin';
""") == '1', 'independent foreign administrator')
    with Browser() as browser:
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', foreign_email)
        browser.fill('#login-password', foreign_password)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'foreign administrator authenticated', seconds=60)
        browser.go(ORIGIN + '/completed')
        browser.expect_text('Released project register')
        # The direct detail route is an additional server-backed refusal,
        # not merely an absent table row.
        check('Synthetic hardness' not in browser.text() and 'HARD-01' not in browser.text(),
              'foreign completed register has no target project')
        browser.go(ORIGIN + '/projects/' + PROJECT)
        browser.expect_text('The requested project could not be found.')
        check('HARD-S1' not in browser.text(), 'foreign direct project route hides samples')
    print('REP-05: separate authenticated laboratory administrator cannot retrieve the target released project or samples.', flush=True)



if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local certificate browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local certificate verification failed: ' + type(exc).__name__)
