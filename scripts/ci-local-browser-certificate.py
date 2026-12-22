#!/usr/bin/env python3
"""Actual browser retrieval of immutable certificates by a synthetic supervisor-only reader."""
import base64
from collections import Counter
import xml.etree.ElementTree as ET
import zipfile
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
        check('Export companion workbook' not in browser.text(), 'supervisor cannot export administrator workbook')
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

    # Use actual authenticated Storage API writes, with a synthetic certificate
    # as the PDF payload and a tiny synthetic PNG. No hosted object is read.
    login = Request(status['API_URL'].rstrip('/') + '/auth/v1/token?grant_type=password',
                    data=json.dumps({'email': admin_email, 'password': PASSWORD}).encode(),
                    headers={'apikey': key, 'Content-Type': 'application/json'})
    with opener.open(login, timeout=20) as response:
        auth = json.loads(response.read())
    check(auth['user']['id'] == admin, 'storage fixture actor bound')
    token = auth['access_token']
    pdf = base64.b64decode(''.join(sql("""
SELECT encode(pdf_bytes,'base64') FROM public.issued_certificates WHERE project_id=:'project'::uuid;
""").split()), validate=True)
    png = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZkAAAAASUVORK5CYII=')
    check(pdf.startswith(b'%PDF-') and png.startswith(b'\x89PNG'), 'synthetic attachment bytes')
    def upload(bucket, filename, data, mime):
        request = Request(status['API_URL'].rstrip('/') + '/storage/v1/object/' + bucket + '/' + LAB + '/' + filename,
                          data=data, method='POST', headers={'apikey': key, 'Authorization': 'Bearer ' + token,
                          'Content-Type': mime, 'x-upsert': 'false'})
        with opener.open(request, timeout=20) as response:
            check(response.status in (200, 201), 'authenticated fixture upload')

    check(sql("SELECT count(*) FROM public.compliance_documents WHERE organization_id=:'lab'::uuid;") == '0',
          'isolated compliance collection starts empty')
    upload('compliance-documents', 'ci-archive.pdf', pdf, 'application/pdf')
    upload('org-logos', 'ci-archive.png', png, 'image/png')
    sql("""
INSERT INTO public.compliance_documents(id,organization_id,document_type,name,issue_date,expiry_date,file_url,created_by)
VALUES
 ('f3300000-0000-4000-8000-0000000000d1',:'lab'::uuid,'accreditation','CI stored attachment','2026-01-01','2027-01-01',:'lab'||'/ci-archive.pdf',:'admin'::uuid),
 ('f3300000-0000-4000-8000-0000000000d2',:'lab'::uuid,'accreditation','CI missing attachment','2026-01-01','2027-01-01',:'lab'||'/ci-missing.pdf',:'admin'::uuid),
 ('f3300000-0000-4000-8000-0000000000d3',:'lab'::uuid,'accreditation','CI external reference','2026-01-01','2027-01-01','https://archive-fixture.invalid/reference.pdf',:'admin'::uuid);
UPDATE public.organizations SET logo_url=:'lab'||'/ci-archive.png' WHERE id=:'lab'::uuid;
""", {'admin': admin})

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

        # Compare the actual browser-generated companion workbook against the exact
        # stored synthetic PDF for every version, not just a renderer unit test.
        browser.click("//tr[.//a[normalize-space(.)='HARD-01']]//button[normalize-space(.)='Issued certificate']", 'xpath')
        ns = {'s': 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}
        def workbook_rows(path):
            with zipfile.ZipFile(path) as archive:
                shared = []
                if 'xl/sharedStrings.xml' in archive.namelist():
                    shared = [''.join(t.text or '' for t in si.findall('.//s:t', ns))
                              for si in ET.fromstring(archive.read('xl/sharedStrings.xml')).findall('s:si', ns)]
                sheets = []
                for name in ('xl/worksheets/sheet1.xml', 'xl/worksheets/sheet2.xml'):
                    root = ET.fromstring(archive.read(name))
                    check(not root.findall('.//s:f', ns), 'workbook has no executable formula cells')
                    rows = []
                    for row in root.findall('.//s:row', ns):
                        cells = {}
                        for cell in row.findall('s:c', ns):
                            col = re.match(r'[A-Z]+', cell.attrib['r']).group()
                            typ = cell.attrib.get('t')
                            if typ == 's':
                                cells[col] = shared[int(cell.find('s:v', ns).text)]
                            elif typ == 'inlineStr':
                                cells[col] = ''.join(t.text or '' for t in cell.findall('.//s:t', ns))
                            else:
                                check(typ == 'str', 'certificate evidence remains text')
                                cells[col] = cell.findtext('s:v', default='', namespaces=ns)
                        rows.append(cells)
                    sheets.append(rows)
                return sheets
        for version, button in ((1, 'Retrieve stored original'), (2, 'Retrieve selected version'),
                                (3, 'Retrieve latest issued version')):
            if version == 2:
                browser.fill('[role="dialog"] input[type="number"]', '2')
            browser.button(button)
            browser.expect_text(NUMBER + ' / version ' + str(version))
            pdf_path = Path(downloads) / (NUMBER + '_v' + str(version) + '.pdf')
            wait_for(pdf_path.is_file, 'actual administrator PDF download', seconds=60)
            digest = hashlib.sha256(pdf_path.read_bytes()).hexdigest()
            check(digest == expected['versions'][str(version)], 'administrator PDF is exact stored version')
            browser.button('Export companion workbook for version ' + str(version))
            browser.expect_text('Companion workbook exported for stored certificate version ' + str(version))
            workbook_path = Path(downloads) / (NUMBER + '_v' + str(version) + '_companion.xlsx')
            wait_for(workbook_path.is_file, 'actual administrator workbook download', seconds=60)
            summary, results = workbook_rows(workbook_path)
            check(summary[1].get('B') == NUMBER and summary[2].get('B') == str(version)
                  and summary[3].get('B') == digest, 'workbook binds exact version and fingerprint')
            normalize = lambda s: ' '.join(s.split())
            pdf_text = subprocess.check_output(['pdftotext', str(pdf_path), '-'], text=True, timeout=30)
            rendered = Counter(normalize(line) for line in re.findall(r'(?m)^\\s*Result:[ \\t]*([^\\r\\n]+)', pdf_text))
            exported = Counter(normalize(row['D']) for row in results[1:])
            check(bool(exported) and exported == rendered, 'every reported result matches the corresponding synthetic PDF')
            check(('174.3 mg/L as CaCO3' in exported) == (version != 2)
                  and '149.3 mg/L as CaCO3' not in exported, 'version scope and corrected hardness preserved')
        check(json.loads(sql(evidence_query)) == expected, 'workbook retrieval leaves every artifact immutable')
        print('Actual browser: three version-specific workbooks match stored synthetic PDF result text and fingerprints; no formulas.', flush=True)
        browser.go(ORIGIN + '/completed')
        browser.expect_text('Synthetic hardness')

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

        def select_collection(collection):
            browser.command('POST', '/execute/sync', {'args': [collection], 'script': """
              const select = document.querySelector('[role="dialog"] select');
              if (!select) throw new Error('archive collection selector missing');
              select.value = arguments[0];
              select.dispatchEvent(new Event('change', {bubbles: true}));
            """})
            browser.expect_text('Ready to start')

        def attachment_page(collection, number, expected_type):
            name = 'LAB_RECORDS_' + LAB + '_' + collection + '_page_' + str(number).zfill(5) + '.json'
            target = Path(downloads) / name
            wait_for(target.is_file, 'actual binary archive download', seconds=60)
            outer = json.loads(target.read_text())
            check(outer['schema_version'] == 1 and outer['archive_type'] == expected_type,
                  'binary archive envelope')
            inner = json.loads(outer['archive_page_json'])
            check(inner['exported_by'] == admin and inner['organization_id'] == LAB
                  and inner['collection'] == collection and len(inner['records']) == 1,
                  'binary archive metadata identity')
            return inner, outer['attachment']

        def check_bytes(attachment, bucket, path, data, mime):
            check(attachment['status'] == 'stored' and attachment['bucket'] == bucket
                  and attachment['path'] == LAB + '/' + path and attachment['mime'] == mime
                  and attachment['size'] == len(data)
                  and attachment['sha256'] == hashlib.sha256(data).hexdigest()
                  and base64.b64decode(attachment['base64'], validate=True) == data,
                  'archive includes exact referenced storage bytes and digest')

        select_collection('compliance_documents')
        browser.button('Download page 1')
        inner, attachment = attachment_page('compliance_documents', 1, 'compliance_archive_page')
        check(inner['total_count'] == 3 and inner['records'][0]['record']['name'] == 'CI stored attachment',
              'first compliance row')
        check_bytes(attachment, 'compliance-documents', 'ci-archive.pdf', pdf, 'application/pdf')
        browser.expect_text('1 of 3 records downloaded')
        browser.button('Download page 2')
        browser.expect_text('Archive attachment unavailable. No page was downloaded.')
        check(not (Path(downloads) / ('LAB_RECORDS_' + LAB + '_compliance_documents_page_00002.json')).exists(),
              'missing binary never produces a partial download')
        browser.expect_text('1 of 3 records downloaded')
        # Repair only the synthetic missing object, then retry the same page.
        upload('compliance-documents', 'ci-missing.pdf', pdf, 'application/pdf')
        browser.button('Download page 2')
        second, attachment = attachment_page('compliance_documents', 2, 'compliance_archive_page')
        check(second['after'] == inner['next_cursor'] and second['records'][0]['record']['name'] == 'CI missing attachment',
              'retry preserves exact page boundary')
        check_bytes(attachment, 'compliance-documents', 'ci-missing.pdf', pdf, 'application/pdf')
        browser.expect_text('2 of 3 records downloaded')
        browser.button('Download page 3')
        third, attachment = attachment_page('compliance_documents', 3, 'compliance_archive_page')
        check(third['after'] == second['next_cursor'] and third['next_cursor'] is None
              and attachment == {'status': 'external_reference_not_archived'}
              and third['records'][0]['record']['file_url'] == 'https://archive-fixture.invalid/reference.pdf',
              'external link retained only as metadata')
        browser.expect_text('3 of 3 records downloaded')
        browser.expect_text('collection complete')
        select_collection('organizations')
        browser.button('Download page 1')
        org_page, attachment = attachment_page('organizations', 1, 'organization_logo_archive_page')
        check(org_page['total_count'] == 1 and org_page['records'][0]['record']['id'] == LAB,
              'single authorized logo metadata')
        check_bytes(attachment, 'org-logos', 'ci-archive.png', png, 'image/png')
        browser.expect_text('1 of 1 records downloaded')
        browser.expect_text('collection complete')
        # Compare every ordinary collection exposed by the actual selector with the
        # complete tenant archive. The three attachment/amendment routes above
        # already check original bytes and cursor continuity independently.
        collections = browser.command('POST', '/execute/sync', {'args': [], 'script':
            "return Array.from(document.querySelector('[role=dialog] select').options).map(o => o.value)"})
        expected_collections = {'organizations', 'clients', 'projects', 'samples', 'results', 'departments',
            'parameters', 'parameter_configs', 'methods', 'lab_matrices', 'lab_starter_packs', 'test_packages',
            'test_package_parameters', 'calculation_rule_configs', 'validation_rule_configs', 'validation_errors',
            'compliance_documents', 'user_roles', 'result_calculation_provenance', 'qc_spike_assessments', 'profiles', 'lab_settings',
            'approval_snapshots', 'audit_events', 'issued_certificates', 'certificate_amendments'}
        check(set(collections) == expected_collections, 'all supported archive collections exposed')
        def sorted_records(records):
            return sorted(json.dumps(row, sort_keys=True, ensure_ascii=False) for row in records)
        check(org_page['records'][0]['record'] == lab_archive['organization'], 'exact organization metadata')
        check(sorted_records([p['records'][0]['record'] for p in (inner, second, third)]) ==
              sorted_records(lab_archive['compliance_documents']), 'all exact compliance metadata')
        for collection in sorted(expected_collections - {'organizations', 'compliance_documents', 'certificate_amendments'}):
            select_collection(collection)
            expected_rows = lab_archive[collection]
            rows, previous, seen_keys = [], None, set()
            # At least one request, even for an empty collection; strict
            # progress and finite bound for a one-row-per-page certificate.
            for page_number in range(1, len(expected_rows) + 2):
                browser.button('Download page ' + str(page_number))
                data = read_file('LAB_RECORDS_' + LAB + '_' + collection + '_page_' + str(page_number).zfill(5) + '.json')
                check(data['archive_type'] == 'laboratory_operational_page' and data['collection'] == collection
                      and data['after'] == previous and data['total_count'] == len(expected_rows),
                      'exact archive identity and count: ' + collection)
                for item in data['records']:
                    check(item['key'] not in seen_keys and item['record']['organization_id'] == LAB,
                          'unique own-lab record: ' + collection)
                    seen_keys.add(item['key'])
                    rows.append(item['record'])
                previous = data['next_cursor']
                if previous is None:
                    break
                check(bool(data['records']) and previous == data['records'][-1]['key'],
                      'archive cursor advances: ' + collection)
            check(previous is None and sorted_records(rows) == sorted_records(expected_rows),
                  'paged records equal complete archive: ' + collection)
            browser.expect_text('collection complete')
        print('DATA-08: all 26 supported collection routes exercised; metadata and ordinary paged records compared to tenant archive.', flush=True)
    print('DATA-08 binary archive: exact referenced PDF and logo bytes, missing-object retry without cursor advance, and external metadata-only reference verified.', flush=True)
    check(json.loads(sql(evidence_query)) == expected, 'archive downloads did not mutate released records')
    print('DATA-08 browser: independent administrator downloaded exact tenant and released project records, historical evidence and all stored PDF versions; paged amendments complete. Hosted retention and full backup policy not asserted.', flush=True)


    # REP-06: actual named QA intake against the current verified PDF, with
    # explicit confirmation and reason. This records an investigation only.
    qa_email = 'ci-amendment-intake@lablogic.test'
    request = Request(status['API_URL'].rstrip('/') + '/auth/v1/signup',
                      data=json.dumps({'email': qa_email, 'password': PASSWORD}).encode(),
                      headers={'apikey': key, 'Content-Type': 'application/json'})
    with opener.open(request, timeout=20) as response:
        user = json.loads(response.read())
    qa = (user.get('user') or user).get('id')
    check(isinstance(qa, str) and re.fullmatch(r'[0-9a-f-]{36}', qa), 'synthetic independent QA')
    sql("""
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Amendment Intake QA',has_completed_tour=true
 WHERE id=:'qa'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'qa'::uuid AND email=:'qa_email');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT id,'qa_officer',organization_id FROM public.profiles WHERE id=:'qa'::uuid AND organization_id=:'lab'::uuid;
COMMIT;
""", {'qa': qa, 'qa_email': qa_email})
    check(sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'qa'::uuid AND organization_id=:'lab'::uuid AND role='qa_officer';",
              {'qa': qa}) == '1', 'independent named QA authorization')
    analytical_query = """
SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.id),'[]'::jsonb)
FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
WHERE s.project_id=:'project'::uuid AND r.organization_id=:'lab'::uuid;
"""
    analytical_before = json.loads(sql(analytical_query))
    check(bool(analytical_before), 'nonempty released analytical records')
    reason = 'CI investigate reported analytical value'
    cancellation = 'CI investigation closed without value changes'
    with tempfile.TemporaryDirectory(prefix='lablogic-ci-intake-') as downloads, Browser() as browser:
        browser.command('POST', '/goog/cdp/execute', {'cmd': 'Browser.setDownloadBehavior',
                        'params': {'behavior': 'allow', 'downloadPath': downloads}})
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', qa_email)
        browser.fill('#login-password', PASSWORD)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'independent QA authenticated', seconds=60)
        browser.go(ORIGIN + '/completed')
        browser.expect_text('Synthetic hardness')
        browser.click("//tr[.//a[normalize-space(.)='HARD-01']]//button[normalize-space(.)='Issued certificate']", 'xpath')
        browser.button('Retrieve latest issued version')
        browser.expect_text(NUMBER + ' / version 3')
        target = Path(downloads) / (NUMBER + '_v3.pdf')
        wait_for(target.is_file, 'QA downloaded verified latest', seconds=60)
        check(hashlib.sha256(target.read_bytes()).hexdigest() == expected['versions']['3'], 'QA exact version bytes')
        browser.button('Load correction register')
        browser.expect_text('Record correction request')
        section = 'section[aria-label="Analytical correction request"]'
        def disabled(label):
            return browser.command('POST', '/execute/sync', {'args': [section, label], 'script': """
const root=document.querySelector(arguments[0]);
const b=Array.from(root.querySelectorAll('button')).find(x=>x.textContent.trim()===arguments[1]);
return b ? b.disabled : null;
"""})
        check(disabled('Record correction request') is True, 'no unconfirmed correction request')
        browser.click(section + ' fieldset input[type="checkbox"]')
        browser.fill(section + ' textarea', reason)
        check(disabled('Record correction request') is True, 'reason and result do not replace explicit confirmation')
        browser.click(section + ' fieldset > label input[type="checkbox"]')
        browser.button('Record correction request')
        browser.expect_text('Correction request recorded. No analytical value or certificate has changed.')
        recorded = json.loads(sql("""
SELECT to_jsonb(a) FROM public.analytical_amendment_requests a
WHERE project_id=:'project'::uuid AND organization_id=:'lab'::uuid AND cancelled_at IS NULL;
"""))
        check(recorded['requested_by'] == qa and recorded['reason'] == reason
              and recorded['source_version'] == 3 and recorded['source_pdf_sha256'] == expected['versions']['3']
              and len(recorded['source_rows']) == 1, 'exact issued evidence and authenticated request')
        check(disabled('Cancel correction request') is True, 'cancellation requires reason')
        browser.fill(section + ' textarea', cancellation)
        browser.button('Cancel correction request')
        browser.expect_text('Correction request cancelled. Historical reason and original issued evidence retained.')
    cancelled = json.loads(sql("""
SELECT to_jsonb(a) FROM public.analytical_amendment_requests a WHERE id=:'request'::uuid;
""", {'request': recorded['id']}))
    check(cancelled['cancelled_by'] == qa and cancelled['cancellation_reason'] == cancellation
          and bool(cancelled['cancelled_at']) and cancelled['source_rows'] == recorded['source_rows']
          and cancelled['reason'] == reason, 'cancellation retains original evidence')
    check(json.loads(sql(analytical_query)) == analytical_before and json.loads(sql(evidence_query)) == expected,
          'intake and cancellation preserve all released analytical values and all original PDF versions')
    print('REP-06 intake: real independent QA, exact PDF-bound request, reasoned cancellation, unchanged released records and versions. Correction and reissue not asserted.', flush=True)

    # REP-06: a second measured-only APHA amendment through the actual
    # analyst, supervisor and QA screens. Earlier edge issuance proved v2;
    # this independently checks the UI role routing and linked v3.
    ap = 'f1801000-0000-4000-8000-000000000006'
    al = sql("SELECT organization_id FROM public.projects WHERE id=:'ap' AND code='CI-APHA' AND status='completed';", {'ap': ap})
    check(bool(re.fullmatch(r'[0-9a-f-]{36}', al)), 'isolated APHA project')
    ar = json.loads(sql("""
SELECT to_jsonb(r) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
WHERE s.project_id=:'ap'::uuid AND r.organization_id=:'al'::uuid AND r.status='approved' AND r.canonical_value=1.23;
""", {'ap':ap,'al':al}))
    def ap_versions():
        return json.loads(sql("""
SELECT jsonb_object_agg(v,h) FROM (
 SELECT version v,encode(sha256(pdf_bytes),'hex') h FROM public.issued_certificates WHERE project_id=:'ap' AND organization_id=:'al'
 UNION ALL SELECT version,encode(sha256(pdf_bytes),'hex') FROM public.issued_certificate_amendments WHERE project_id=:'ap' AND organization_id=:'al'
) x;
""", {'ap':ap,'al':al}))
    before_versions = ap_versions()
    check(set(before_versions) == {'1','2'}, 'verified APHA version 2 required')
    email_roles = {'analyst':'ci-browser-invited-analyst@lablogic.test','supervisor':'ci-apha-reviewer@lablogic.test','qa':'ci-apha-qa@lablogic.test'}
    role_names = {'analyst':'wet_chemistry_analyst','supervisor':'lab_supervisor','qa':'qa_officer'}
    ap_actors = {}
    for role, address in email_roles.items():
        actor = sql("""
SELECT p.id FROM public.profiles p JOIN auth.users a ON a.id=p.id
JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=p.organization_id
WHERE p.organization_id=:'al'::uuid AND a.email=:'address' AND u.role=:'grant'::public.lab_role
 AND (SELECT count(*) FROM public.user_roles z WHERE z.user_id=p.id)=1;
""", {'al':al,'address':address,'grant':role_names[role]})
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', actor)), 'distinct APHA role '+role)
        ap_actors[role] = actor
        sql("UPDATE public.profiles SET has_completed_tour=true WHERE id=:'actor'::uuid AND organization_id=:'al'::uuid;", {'actor':actor,'al':al})
    check(len(set(ap_actors.values()))==3 and ar['entered_by']==ap_actors['analyst'], 'exact independent APHA actors')

    def ap_sign(browser,role):
        browser.go(ORIGIN+'/auth')
        browser.fill('#login-email',email_roles[role])
        browser.fill('#login-password','ci-browser-registration-Only-9z!' if role=='analyst' else PASSWORD)
        browser.button('Sign In')
        wait_for(lambda:browser.path()!='/auth','APHA authenticated '+role,seconds=60)
    def ap_certificate(browser):
        browser.go(ORIGIN+'/completed')
        browser.expect_text('CI APHA propagation')
        browser.click("//tr[.//a[normalize-space(.)='CI-APHA']]//button[normalize-space(.)='Issued certificate']", 'xpath')
        browser.button('Retrieve latest issued version')
        browser.expect_text(' / version 2')
        browser.button('Load correction register')
    def ap_choose(browser,selector,key):
        wait_for(lambda:browser.command('POST','/execute/sync',{'args':[selector,key],'script':"""
const e=document.querySelector(arguments[0]);
if(!e || !Array.from(e.options).some(o=>o.value===arguments[1]))return false;
e.value=arguments[1];e.dispatchEvent(new Event('change',{bubbles:true}));return true;
"""}),'exact amendment candidate available')
    def ap_open_review(browser):
        browser.go(ORIGIN+'/review')
        browser.expect_text('CI APHA propagation')
        browser.click("//tr[.//span[normalize-space(.)='CI APHA propagation']]//button[normalize-space(.)='Open review']", 'xpath')
        browser.button('Load correction reviews')

    with tempfile.TemporaryDirectory(prefix='lablogic-apha-correction-') as downloads, Browser() as browser:
        browser.command('POST','/goog/cdp/execute',{'cmd':'Browser.setDownloadBehavior','params':{'behavior':'allow','downloadPath':downloads}})
        ap_sign(browser,'qa')
        ap_certificate(browser)
        root='section[aria-label="Analytical correction request"]'
        browser.expect_text('CI Compact Analyte: 1.24')
        browser.click("//section[@aria-label='Analytical correction request']//label[span[contains(.,'CI Compact Analyte') and contains(.,'1.24')]]/input",'xpath')
        browser.fill(root+' textarea','CI second measured correction investigation')
        browser.click(root+' fieldset > label input[type="checkbox"]')
        browser.button('Record correction request')
        browser.expect_text('Correction request recorded. No analytical value or certificate has changed.')
    req = json.loads(sql("""
SELECT to_jsonb(a) FROM public.analytical_amendment_requests a
WHERE a.project_id=:'ap'::uuid AND a.organization_id=:'al'::uuid AND a.cancelled_at IS NULL AND a.completed_at IS NULL;
""", {'ap':ap,'al':al}))
    check(req['source_version']==2 and req['source_pdf_sha256']==before_versions['2'] and req['requested_by']==ap_actors['qa'], 'exact version 2 UI intake')
    candidate_key=req['id']+':'+ar['id']
    with Browser() as browser:
        ap_sign(browser,'analyst')
        browser.go(ORIGIN+'/results/wet-chemistry?project='+ap)
        browser.button('Load assigned correction work')
        root='section[aria-label="Issued-result correction work"]'
        ap_choose(browser,root+' select',candidate_key)
        browser.fill(root+' input:not([type="checkbox"])','1.25')
        browser.fill(root+' textarea','CI checked original bench record')
        browser.click(root+' input[type="checkbox"]')
        browser.button('Record revised value candidate')
        browser.expect_text('Correction candidate recorded. The released result and certificate have not changed.')
        ap_choose(browser,root+' select',candidate_key)
        browser.fill(root+' textarea','CI submit exact saved candidate')
        browser.click(root+' input[type="checkbox"]')
        browser.button('Submit saved candidate for review')
        browser.expect_text('Correction submitted for independent review. The original remains unchanged.')
    check(ap_versions()==before_versions,'analyst cannot change issued versions')
    with Browser() as browser:
        ap_sign(browser,'supervisor')
        ap_open_review(browser)
        root='section[aria-label="Post-issuance correction review"]'
        ap_choose(browser,root+' select',candidate_key)
        browser.fill(root+' textarea','CI independent supervisory review')
        browser.click(root+' input[type="checkbox"]')
        browser.button('Record supervisory review')
        browser.expect_text('Correction decision recorded. No original result or issued certificate was changed.')
    with tempfile.TemporaryDirectory(prefix='lablogic-apha-v3-') as downloads, Browser() as browser:
        browser.command('POST','/goog/cdp/execute',{'cmd':'Browser.setDownloadBehavior','params':{'behavior':'allow','downloadPath':downloads}})
        ap_sign(browser,'qa')
        ap_open_review(browser)
        root='section[aria-label="Post-issuance correction review"]'
        ap_choose(browser,root+' select',candidate_key)
        browser.fill(root+' textarea','CI independent QA approval')
        browser.click(root+' input[type="checkbox"]')
        browser.button('Record independent QA approval')
        browser.expect_text('Correction decision recorded. No original result or issued certificate was changed.')
        check(ap_versions()==before_versions,'QA approval alone leaves issued artifacts unchanged')
        ap_certificate(browser)
        root='section[aria-label="Analytical correction request"]'
        browser.expect_text('Independently approved; ready for issuance.')
        browser.fill(root+' textarea[maxlength="500"]','CI second analytical correction')
        browser.click("//section[@aria-label='Analytical correction request']//label[contains(.,'Authorize a new linked certificate')]/input",'xpath')
        browser.button('Issue analytical amendment')
        browser.expect_text('Linked amended version 3 issued. Retrieve the latest PDF. Recipient notification remains pending.')
        browser.button('Retrieve latest issued version')
        browser.expect_text(' / version 3')
        target=Path(downloads)/('COA-'+ap.replace('-','').upper()+'_v3.pdf')
        wait_for(target.is_file,'actual browser version 3 download',seconds=60)
        after=ap_versions()
        check(set(after)=={'1','2','3'} and all(after[k]==v for k,v in before_versions.items())
              and hashlib.sha256(target.read_bytes()).hexdigest()==after['3'],'both historical artifacts and exact new download')
        prior=Path(downloads)/('COA-'+ap.replace('-','').upper()+'_v2.pdf')
        wait_for(prior.is_file,'actual browser version 2 download',seconds=60)
        check(hashlib.sha256(prior.read_bytes()).hexdigest()==before_versions['2'],'exact downloaded source artifact')
        text_v2=subprocess.check_output(['pdftotext',str(prior),'-'],text=True,timeout=20)
        text_v3=subprocess.check_output(['pdftotext',str(target),'-'],text=True,timeout=20)
        check('Result: 1.24 mg/L' in text_v2 and 'Result: 1.25 mg/L' in text_v3
              and 'Result: 1.24 mg/L' not in text_v3
              and 'AMENDED CERTIFICATE - supersedes version 2' in text_v3,
              'actual browser download contains revised result and linked version')
        browser.button('Load correction register')
        browser.button('Load version 3 distribution evidence')
        browser.expect_text('Prior-recipient notification evidence pending.')
        dist='div[aria-label="Amended version 3 distribution"]'
        browser.fill(dist+' input[maxlength="1000"]','CI synthetic version 2 dispatch register')
        browser.fill(dist+' textarea','email | first@example.invalid | CI synthetic email receipt\nsecure_portal | CI synthetic portal user | CI synthetic portal receipt')
        browser.click("//div[@aria-label='Amended version 3 distribution']//label[contains(.,'I have reconciled')]/input",'xpath')
        browser.button('Record prior recipient set')
        browser.expect_text('Prior recipient set recorded from the confirmed distribution records.')
        browser.expect_text('Prior-recipient notification evidence pending.')
        # Only a disposable, simulated dispatch receipt. No external message is sent.
        wait_for(lambda:sql("SELECT (clock_timestamp()>recorded_at+interval '2 seconds')::text FROM public.analytical_amendment_distribution WHERE request_id=:'q'::uuid AND organization_id=:'al'::uuid;",{'q':req['id'],'al':al})=='true','post-issuance synthetic dispatch clock')
        def record_synthetic_notice(recipient,receipt):
            browser.button('Record notice for '+recipient)
            browser.fill(dist+' input[maxlength="1000"]',receipt)
            dispatch_iso=sql("SELECT to_char(date_trunc('second',clock_timestamp()) AT TIME ZONE 'UTC','YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"');")
            check(browser.command('POST','/execute/sync',{'args':[dist+' input[type="datetime-local"]',dispatch_iso],'script':"""
const e=document.querySelector(arguments[0]); if(!e)return false;
const d=new Date(arguments[1]); const p=n=>String(n).padStart(2,'0');
const v=d.getFullYear()+'-'+p(d.getMonth()+1)+'-'+p(d.getDate())+'T'+p(d.getHours())+':'+p(d.getMinutes())+':'+p(d.getSeconds());
Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,v);
e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));return e.value!=='';
"""}),'set actual local synthetic dispatch time')
            browser.click("//div[@aria-label='Amended version 3 distribution']//label[contains(.,'I confirm this prior recipient')]/input",'xpath')
            browser.button('Record actual dispatch evidence')
            browser.expect_text('External dispatch evidence recorded. This is a QA attestation, not automated provider delivery confirmation.')
            browser.expect_text(receipt)
        record_synthetic_notice('first@example.invalid','CI synthetic amended email receipt')
        browser.expect_text('Prior-recipient notification evidence pending.')
        record_synthetic_notice('CI synthetic portal user','CI synthetic amended portal receipt')
        browser.expect_text('All reconciled recipient dispatch evidence recorded.')
    dispatch=json.loads(sql("""
SELECT jsonb_build_object('source',d.source_pdf_sha256,'amended',d.amended_pdf_sha256,
 'count',s.recipient_count,'reconciled_by',s.recorded_by,'evidence',
 (SELECT jsonb_agg(jsonb_build_array(r.recipient,r.channel,r.original_dispatch_reference,n.dispatch_reference,n.recorded_by) ORDER BY r.recipient_no)
 FROM public.analytical_amendment_recipients r JOIN public.analytical_amendment_notice_evidence n
 ON n.request_id=r.request_id AND n.recipient_no=r.recipient_no AND n.organization_id=r.organization_id
 WHERE r.request_id=d.request_id AND r.organization_id=d.organization_id AND n.dispatched_at>=d.recorded_at))
FROM public.analytical_amendment_distribution d JOIN public.analytical_amendment_recipient_sets s
 ON s.request_id=d.request_id AND s.organization_id=d.organization_id
WHERE d.request_id=:'q'::uuid AND d.organization_id=:'al'::uuid AND d.version=3;
""",{'q':req['id'],'al':al}))
    check(dispatch=={'source':before_versions['2'],'amended':after['3'],'count':2,'reconciled_by':ap_actors['qa'],
        'evidence':[['first@example.invalid','email','CI synthetic email receipt','CI synthetic amended email receipt',ap_actors['qa']],
         ['CI synthetic portal user','secure_portal','CI synthetic portal receipt','CI synthetic amended portal receipt',ap_actors['qa']]]},
        'exact artifact, prior recipients and independent QA simulated dispatch receipts recorded')
    check(ap_versions()==after,'distribution attestation does not change any certificate version')
    persisted=json.loads(sql("""
SELECT to_jsonb(r) FROM public.results r WHERE r.id=:'ar'::uuid AND r.organization_id=:'al'::uuid;
""", {'ar':ar['id'],'al':al}))
    check(persisted==ar,'released original analytical record remains immutable')
    actors_and_stages=json.loads(sql("""
SELECT jsonb_agg(jsonb_build_array(action,actor_id) ORDER BY event_no)
FROM public.analytical_amendment_events WHERE request_id=:'req'::uuid AND result_id=:'ar'::uuid;
""", {'req':req['id'],'ar':ar['id']}))
    check(actors_and_stages==[['submitted',ap_actors['analyst']],['reviewed',ap_actors['supervisor']],['approved',ap_actors['qa']]],'three actual independent UI decisions')
    print('REP-06 browser: independently authenticated analyst, supervisor and QA screens produced linked v3; v1/v2 and original released analytical evidence unchanged; prior-recipient evidence exercised using simulated local dispatch only.',flush=True)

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
