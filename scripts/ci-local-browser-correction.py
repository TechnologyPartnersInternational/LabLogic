#!/usr/bin/env python3
"""REV-12: actual correction, re-entry and independent reapproval in a new synthetic project."""
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import urlsplit
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for

LAB = 'f3504000-0000-4000-8000-000000000001'
PROJECT = 'f3504100-0000-4000-8000-000000000004'
SAMPLE = 'f3504100-0000-4000-8000-000000000005'
RESULT = 'f3504100-0000-4000-8000-000000000006'
TITLE = 'CI Browser Correction Project'
REASON = 'Synthetic correction of approved transcription'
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
           '-v', 'sample=' + SAMPLE, '-v', 'result=' + RESULT, '-v', 'title=' + TITLE, '-v', 'reason=' + REASON]

    def sql(source, **variables):
        args = cmd.copy()
        for key, value in variables.items():
            args.extend(['-v', key + '=' + value])
        return subprocess.check_output(args, input=source, text=True, timeout=30).strip()

    check(sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == '1', 'disposable registration required')
    check(sql("SELECT count(*) FROM public.samples WHERE project_id='f3504000-0000-4000-8000-000000000004' AND organization_id=:'lab'::uuid AND status='completed';") == '100', 'verified scale fixture required')
    roles = {'admin': 'admin', 'analyst': 'wet_chemistry_analyst', 'supervisor': 'lab_supervisor', 'qa': 'qa_officer'}
    actors = {}
    for role, grant in roles.items():
        actor = sql("""SELECT p.id FROM public.profiles p JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=p.organization_id
 WHERE p.organization_id=:'lab'::uuid AND p.email=:'email' AND p.deactivated_at IS NULL AND u.role=:'grant'::public.lab_role
 AND (SELECT count(*) FROM public.user_roles z WHERE z.user_id=p.id)=1;""", email='ci-scale-' + role + '@lablogic.test', grant=grant)
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', actor)), 'independent fixture actor: ' + role)
        actors[role] = actor
    check(len(set(actors.values())) == 4, 'separate identities')
    # Seed only a new project and its draft. Independent authenticated DB
    # transitions establish the old approved record; all correction actions use the browser.
    sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'project','CI-BROWSER-CORR',:'title','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES(:'sample',:'project','CORR-S1','surface_water',current_date,:'lab');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl)
 SELECT :'result',:'sample',c.id,:'analyst',:'lab','draft','1.2',1.2,'mg/L','mg/L',false
 FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE c.organization_id=:'lab'::uuid AND p.abbreviation='SP1' AND c.matrix='surface_water';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'analyst','role','authenticated')::text,true);
UPDATE public.results SET status='pending_review' WHERE id=:'result'::uuid;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'supervisor','role','authenticated')::text,true);
UPDATE public.results SET status='reviewed' WHERE id=:'result'::uuid;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'qa','role','authenticated')::text,true);
UPDATE public.results SET status='approved' WHERE id=:'result'::uuid;
COMMIT;
""", **actors)

    def result():
        return json.loads(sql("SELECT to_jsonb(r) FROM public.results r WHERE id=:'result'::uuid AND organization_id=:'lab'::uuid;"))

    def snapshots():
        return json.loads(sql("SELECT jsonb_agg(to_jsonb(a) ORDER BY approved_at) FROM public.result_approval_snapshots a WHERE result_id=:'result'::uuid AND organization_id=:'lab'::uuid;"))

    def sample_status():
        return sql("SELECT status FROM public.samples WHERE id=:'sample'::uuid;")

    def sign_in(browser, role):
        browser.go(ORIGIN + '/auth')
        browser.fill('#login-email', 'ci-scale-' + role + '@lablogic.test')
        browser.fill('#login-password', PASSWORD)
        browser.button('Sign In')
        wait_for(lambda: browser.path() != '/auth', 'authenticated ' + role, seconds=60)

    def review(browser):
        browser.go(ORIGIN + '/review')
        browser.expect_text(TITLE)
        browser.click("//tr[.//span[normalize-space(.)='" + TITLE + "']]//button[normalize-space(.)='Open review']", 'xpath')

    old, history = result(), snapshots()
    check(old['status'] == 'approved' and old['canonical_value'] == 1.2 and old['approved_by'] == actors['qa'] and len(history) == 1 and sample_status() == 'completed', 'old approved result and immutable evidence')
    for role in ('admin', 'supervisor'):
        with Browser() as browser:
            sign_in(browser, role)
            review(browser)
            browser.expect_text('No results pending review')
            check(browser.command('POST', '/execute/sync', {'args': [], 'script': "return document.querySelector('#approved-correction-result')===null;"}) is True, 'non-QA correction control absent')
    with Browser() as qa:
        sign_in(qa, 'qa')
        review(qa)
        qa.expect_text('Correct an approved result before release')
        select = qa.element('#approved-correction-result')
        qa.command('POST', '/element/' + select + '/value', {'text': '\ue015\ue007', 'value': ['\ue015', '\ue007']})
        check(qa.command('POST', '/execute/sync', {'args': [], 'script': "return document.querySelector('#approved-correction-result').value;"}) == RESULT, 'exact eligible result selected')
        qa.expect_text('Reason for correction (required)')
        disabled = "return [...document.querySelectorAll('button')].find(b=>b.textContent.trim()==='Return approval for correction')?.disabled;"
        check(qa.command('POST', '/execute/sync', {'args': [], 'script': disabled}) is True, 'blank correction reason blocked')
        qa.fill('#approved-correction-reason', REASON)
        wait_for(lambda: qa.command('POST', '/execute/sync', {'args': [], 'script': disabled}) is False, 'reason enables return')
        qa.button('Return approval for correction')
        wait_for(lambda: result()['status'] == 'draft', 'QA return persisted')
        qa.expect_text('No eligible approved results.')
    reopened = result()
    check(reopened['entered_by'] == actors['analyst'] and reopened['canonical_value'] == 1.2
          and reopened['revision_reason'] == REASON and reopened['revision_number'] == 1 and reopened['approved_at'] is None
          and reopened['updated_at'] != old['updated_at'] and snapshots() == history and sample_status() == 'in_progress', 'return reason, analyst ownership, exact historical evidence and sample rollback')
    with Browser() as analyst:
        sign_in(analyst, 'analyst')
        analyst.go(ORIGIN + '/results/scale-chemistry?project=' + PROJECT)
        selector = 'input[aria-label="CORR-S1 / SP1"]'
        analyst.element(selector)
        analyst.click('button[aria-label="Feedback for CORR-S1 / SP1"]')
        analyst.expect_text(REASON)
        analyst.click('button[aria-label="Feedback for CORR-S1 / SP1"]')
        analyst.fill(selector, '1.5')
        analyst.button('Save All')
        wait_for(lambda: result()['canonical_value'] == 1.5 and result()['status'] == 'draft', 'corrected value persisted')
        analyst.expect_text('All changes saved')
        analyst.click("//button[starts-with(normalize-space(.),'Submit for Review')]", 'xpath')
        analyst.expect_text('Submit Results for Review')
        analyst.click("//*[@role='alertdialog']//button[normalize-space(.)='Submit for Review']", 'xpath')
        wait_for(lambda: result()['status'] == 'pending_review', 'analyst submits corrected revision')
    for role, stage, button in [('supervisor', 'reviewed', 'Approve Selected for QA'), ('qa', 'approved', 'Final Approve Selected')]:
        with Browser() as browser:
            sign_in(browser, role)
            review(browser)
            browser.button('Select eligible (1)')
            browser.button(button)
            browser.expect_text('Authorize 1 selected results.')
            browser.button('Confirm approval')
            wait_for(lambda: result()['status'] == stage, 'independent corrected authorization')
    new, final_history = result(), snapshots()
    check(new['canonical_value'] == 1.5 and new['entered_by'] == actors['analyst'] and new['reviewed_by'] == actors['supervisor'] and new['approved_by'] == actors['qa']
          and new['approved_at'] != old['approved_at'] and len(final_history) == 2 and final_history[0] == history[0]
          and sample_status() == 'completed', 'new independent approval, original snapshot retained, completion without Reports')
    # Release only the synthetic project via the independently bound admin RPC.
    sql("""BEGIN; SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'admin','role','authenticated')::text,true);
SELECT public.release_project_for_actor(:'admin',:'lab',:'project','Synthetic release after corrected independent approval');
COMMIT;""", admin=actors['admin'])
    check(sample_status() == 'released', 'corrected project released')
    with Browser() as qa:
        sign_in(qa, 'qa')
        review(qa)
        qa.expect_text('No results pending review')
        check(qa.command('POST', '/execute/sync', {'args': [], 'script': "return document.querySelector('#approved-correction-result')===null;"}) is True, 'released project correction absent')
    check(result() == new and snapshots() == final_history, 'released analytical values and both approvals immutable')
    print('REV-12: actual QA reasoned correction, original analyst edit/resubmit, independent supervisor/QA reapproval, retained old snapshot, sample status and post-release browser safeguard verified.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local correction browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local correction verification failed: ' + type(exc).__name__)
