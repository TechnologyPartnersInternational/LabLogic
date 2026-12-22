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

    # DASH-05: independent single-role sessions, not a combined-role account.
    # Compare the visible dashboard with exact actor-scoped DB counts; the
    # role/menu expectations below describe implemented access, not SOP signoff.
    for role, actor in actors.items():
        expected = json.loads(sql("""
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'actor','role','authenticated')::text,true);
SELECT jsonb_build_object(
 'Active projects',(SELECT count(*) FROM public.projects WHERE organization_id=:'lab'::uuid AND status='active'),
 'Pending samples',(SELECT count(*) FROM public.samples WHERE organization_id=:'lab'::uuid AND status IN ('received','in_progress')),
 'Completed samples',(SELECT count(*) FROM public.samples WHERE organization_id=:'lab'::uuid AND status='completed'),
 'pipeline',(SELECT count(*) FROM public.results WHERE organization_id=:'lab'::uuid AND status IN ('draft','pending_review','reviewed'))
);
ROLLBACK;
""", actor=actor).splitlines()[-1])
        with Browser() as browser:
            sign_in(browser, role)
            browser.go(ORIGIN + '/')
            browser.element('section[aria-label="Current workflow totals"]')
            wait_for(lambda: browser.command('POST','/execute/sync',{'args':[expected, role], 'script':r"""
const [expected,role]=arguments;
const root=document.querySelector('section[aria-label="Current workflow totals"]');
if(!root)return false;
const numeric=(el)=>{const s=el?.textContent?.trim().replaceAll(',','');return s && /^\d+$/.test(s)?Number(s):null;};
const counts=[...root.querySelectorAll('dt')];
if(!['Active projects','Pending samples','Completed samples'].every(label=>
 numeric(counts.find(e=>e.textContent.trim()===label)?.nextElementSibling)===expected[label]))return false;
if(numeric(root.querySelector('.wfc-hero-value'))!==expected.pipeline)return false;
const review=role!=='analyst', validation=['admin','qa'].includes(role), admin=role==='admin';
const href=(id,path)=>document.querySelector('#'+id)?.getAttribute('href')===path;
const absent=(id)=>!document.querySelector('#'+id);
return href('nav-dashboard','/') && href('nav-projects','/projects') && href('nav-samples','/samples')
 && (review?href('nav-review-approval','/review') && href('nav-reports','/reports'):absent('nav-review-approval') && absent('nav-reports'))
 && (validation?href('nav-validation-dashboard','/validations') && href('nav-audit-history','/audit'):absent('nav-validation-dashboard') && absent('nav-audit-history'))
 && (admin?href('nav-configuration','/config/departments') && href('nav-user-management','/admin/users'):absent('nav-configuration') && absent('nav-user-management'))
 && (role!=='analyst' || href('nav-results-entry','/results/scale-chemistry'))
 && counts.some(e=>e.textContent.trim()==='Projects ready for release')===review
 && !!root.querySelector('a[href="/review"]')===review
 && !!root.querySelector('a[href="/validations"]')===validation;
"""}), 'DASH-05 exact actor counts and navigation: '+role, seconds=60)
            # UX-02: native compact navigation and real screen controls on
            # tablet and phone-sized viewports. Keep the workflow fixtures
            # unchanged; this does not substitute for staff usability signoff.
            width=480 if role in ('analyst','qa') else 820
            browser.command('POST','/window/rect',{'width':width,'height':900})
            toggle='button[aria-label="Open laboratory navigation"]'
            browser.element(toggle)
            check(browser.command('POST','/execute/sync',{'args':[width],'script':
                "return arguments[0]===480 ? innerWidth<=550 : innerWidth>=760&&innerWidth<1024;"}),
                  'actual compact viewport: '+role)

            def compact_route(nav,route,control):
                browser.click(toggle)
                browser.element('[role=dialog]')
                # Use the native click, not a script navigation bypass.
                browser.click('#'+nav)
                wait_for(lambda: browser.path()==route,'compact navigation route: '+route)
                wait_for(lambda: browser.command('POST','/execute/sync',{'args':[], 'script':
                    "return !document.querySelector('[role=dialog]');"}),'compact navigation closes after route')
                browser.element(control)
                wait_for(lambda: browser.command('POST','/execute/sync',{'args':[control],'script':r"""
const e=document.querySelector(arguments[0]);
if(!e)return false;
const r=e.getBoundingClientRect();
return r.width>0 && r.left>=-1 && r.right<=innerWidth+1 &&
 document.documentElement.scrollWidth<=innerWidth+1;
"""}),'compact task control remains in viewport: '+route)

            compact_route('nav-projects','/projects','input[aria-label="Search projects"]')
            browser.fill('input[aria-label="Search projects"]', TITLE)
            browser.click('a[href="/projects/'+PROJECT+'"]')
            wait_for(lambda: browser.path()=='/projects/'+PROJECT,'compact project lookup opens exact project')
            browser.expect_text(TITLE)
            browser.expect_text('CI-BROWSER-CORR')
            wait_for(lambda: browser.command('POST','/execute/sync',{'args':[TITLE], 'script':r"""
const root=document.querySelector('section[aria-label="Selected project"]');
const h=root?.querySelector('h2');
if(!h||h.textContent!==arguments[0]||!root.textContent.includes('CI-BROWSER-CORR'))return false;
const r=h.getBoundingClientRect();
return r.width>0&&r.left>=-1&&r.right<=innerWidth+1&&h.scrollWidth<=h.clientWidth+1;
"""}),'exact visible project identity fits compact viewport: '+role)
            print('UX-02: exact compact project identity verified: '+role,flush=True)
            compact_route('nav-samples','/samples','input[aria-label="Search samples"]')
            browser.fill('input[aria-label="Search samples"]','CORR-S1')
            browser.button('CORR-S1')
            browser.element('[role=dialog]')
            wait_for(lambda: browser.command('POST','/execute/sync',{'args':[], 'script':r"""
const d=document.querySelector('[role=dialog]');
return !!d && [...d.querySelectorAll('h2')].some(h=>h.textContent.trim()==='CORR-S1')
  && d.textContent.includes('CI-BROWSER-CORR')
  && d.getBoundingClientRect().left>=-1 && d.getBoundingClientRect().right<=innerWidth+1;
"""}),'compact exact sample detail visible without horizontal clipping')
            print('UX-02: exact compact sample dialog verified: '+role,flush=True)
            browser.click('[role=dialog] a[href="/projects/'+PROJECT+'"]')
            wait_for(lambda: browser.path()=='/projects/'+PROJECT,'compact sample detail links to exact project')
            wait_for(lambda: browser.command('POST','/execute/sync',{'args':[], 'script':
                "return !document.querySelector('[role=dialog]');"}),'sample detail closes after navigation')
            if role=='analyst':
                compact_route('nav-results-entry','/results/scale-chemistry','[aria-label="Project"]')
                browser.click(toggle)
                browser.element('[role=dialog]')
                check(browser.command('POST','/execute/sync',{'args':[], 'script':
                    "return !document.querySelector('#nav-review-approval,#nav-reports,#nav-configuration,#nav-user-management');"}),
                      'compact analyst menu excludes privileged routes')
                # Route directly to the next screen only after confirming the
                # negative navigation check; no production data is involved.
                browser.go(ORIGIN+'/')
            elif role in ('supervisor','qa'):
                compact_route('nav-review-approval','/review','input[aria-label="Search review projects"]')
                compact_route('nav-reports','/reports','input[aria-label="Search projects"]')
            else:
                compact_route('nav-dashboard','/','section[aria-label="Current workflow totals"]')
            print('UX-02: actual compact workflow navigation and primary controls: '+role+' '+str(width)+'px.',flush=True)
        print('DASH-05: independently authenticated dashboard counts and implemented routes verified: '+role, flush=True)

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
        qa.expect_text('Confirm return for correction')
        qa.expect_text(REASON)
        check(result()['status'] == 'approved', 'no correction before confirmation')
        qa.button('Cancel')
        check(result()['status'] == 'approved', 'cancel preserves approval')
        qa.button('Return approval for correction')
        qa.button('Confirm return')
        wait_for(lambda: result()['status'] == 'draft', 'QA return persisted')
        qa.expect_text('No eligible approved results.')
    reopened = result()
    check(reopened['entered_by'] == actors['analyst'] and reopened['canonical_value'] == 1.2
          and reopened['revision_reason'] == REASON and reopened['revision_number'] == 1 and reopened['approved_at'] is None
          and reopened['updated_at'] != old['updated_at'] and snapshots() == history and sample_status() == 'in_progress', 'return reason, analyst ownership, exact historical evidence and sample rollback')
    verify_status_views(sign_in, 'in_progress', False)
    with Browser() as analyst:
        sign_in(analyst, 'analyst')
        analyst.go(ORIGIN + '/results/scale-chemistry?project=' + PROJECT)
        selector = 'input[aria-label="CORR-S1 / SP1"]'
        analyst.element(selector)
        analyst.click('button[aria-label="Feedback for CORR-S1 / SP1"]')
        analyst.expect_text(REASON)
        analyst.click('button[aria-label="Feedback for CORR-S1 / SP1"]')
        metadata_date = sql("SELECT collection_date::text FROM public.samples WHERE id=:'sample'::uuid;")
        metadata_batch = 'CI-CORR-BATCH-26'
        metadata_instrument = 'CI-CORR-INSTRUMENT-26'
        metadata_trigger = 'button[aria-label="Analysis details for CORR-S1 / SP1"]'
        analyst.click(metadata_trigger)
        analyst.fill('input[aria-label="Batch ID"]', metadata_batch)
        analyst.fill('input[aria-label="Instrument ID"]', metadata_instrument)
        analyst.command('POST', '/execute/sync', {'args': [metadata_date], 'script': "const el=document.querySelector('input[type=date][aria-label]'); Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(el,arguments[0]); el.dispatchEvent(new Event('input',{bubbles:true})); el.dispatchEvent(new Event('change',{bubbles:true}));"})
        analyst.click(metadata_trigger)
        analyst.button('Save All')
        wait_for(lambda: result()['batch_id'] == metadata_batch and result()['instrument_id'] == metadata_instrument and result()['analysis_date'] == metadata_date, 'analysis details persisted')
        check(result()['canonical_value'] == reopened['canonical_value'] and result()['entered_at'] == reopened['entered_at'] and result()['status'] == 'draft', 'metadata-only change preserves measurement evidence')
        analyst.fill(selector, '1.5')
        analyst.expect_text('Reason for changing saved results')
        check(analyst.command('POST','/execute/sync',{'args':[],
              "script":"return [...document.querySelectorAll('button')].some(b=>b.textContent.includes('Save All')&&b.disabled);"}), 'saved change without reason cannot save')
        analyst.fill('textarea[id="saved-draft-change-reason"]','Synthetic instrument reading correction')
        analyst.button('Save All')
        wait_for(lambda: result()['canonical_value'] == 1.5 and result()['status'] == 'draft', 'corrected value persisted')
        analyst.expect_text('All changes saved')
        check(result()['draft_edit_reason']=='Synthetic instrument reading correction' and result()['draft_edit_number']==1, 'saved edit reason retained on actual result')
        analyst.click("//button[starts-with(normalize-space(.),'Submit for Review')]", 'xpath')
        analyst.expect_text('Submit Results for Review')
        analyst.click("//*[@role='alertdialog']//button[normalize-space(.)='Submit for Review']", 'xpath')
        wait_for(lambda: result()['status'] == 'pending_review', 'analyst submits corrected revision')
    # REV-07: exercise a real QA review-deficiency return after the first
    # supervisor review. It must not become an analyst correction or alter any
    # analytical evidence. Separate browser sessions perform the fresh review.
    deficiency = 'Synthetic QA review deficiency: verify method record'
    for role, stage, button in [('supervisor', 'reviewed', 'Approve Selected for QA'),
                                ('qa', 'pending_review', 'Reject Selected'),
                                ('supervisor', 'reviewed', 'Approve Selected for QA'),
                                ('qa', 'approved', 'Final Approve Selected')]:
        with Browser() as browser:
            sign_in(browser, role)
            review(browser)
            detail_trigger = 'button[aria-label^="CORR-S1 · "]'
            browser.click(detail_trigger)
            browser.expect_text('Analysis date: ' + metadata_date)
            browser.expect_text('Batch ID: ' + metadata_batch)
            browser.expect_text('Instrument ID: ' + metadata_instrument)
            if role == 'supervisor' and result().get('rejection_reason') == deficiency:
                browser.expect_text('Last recorded return reason')
                browser.expect_text(deficiency)
                browser.button('Load feedback history')
                browser.expect_text('Returned for supervisory review')
            browser.click(detail_trigger)
            browser.button('Select eligible (1)')
            if stage == 'pending_review':
                reviewed = result()
                check(reviewed['status'] == 'reviewed' and reviewed['reviewed_by'] == actors['supervisor'],
                      'technical review before QA deficiency return')
                browser.button(button)
                browser.expect_text('Reason category and return stage')
                browser.click("//label[contains(normalize-space(.),'Review deficiency - supervisor review')]/input", 'xpath')
                browser.expect_text('without editing values')
                disabled = "return [...document.querySelectorAll('[role=alertdialog] button')].find(b=>b.textContent.trim()==='Reject Selected Results')?.disabled;"
                check(browser.command('POST', '/execute/sync', {'args': [], 'script': disabled}) is True,
                      'blank supervisory return reason refused')
                browser.fill('textarea[aria-label="General rejection reason"]', deficiency)
                wait_for(lambda: browser.command('POST', '/execute/sync', {'args': [], 'script': disabled}) is False,
                         'reason enables supervisory return')
                check(result() == reviewed, 'opening return dialog does not change result')
                browser.button('Cancel')
                check(result() == reviewed, 'cancelled supervisory return does not change result')
                browser.button(button)
                browser.click("//label[contains(normalize-space(.),'Review deficiency - supervisor review')]/input", 'xpath')
                browser.fill('textarea[aria-label="General rejection reason"]', deficiency)
                browser.button('Reject Selected Results')
                wait_for(lambda: result()['status'] == 'pending_review', 'QA returns to technical review')
                returned = result()
                fields = ('entered_by', 'entered_value', 'canonical_value', 'entered_unit',
                          'canonical_unit', 'analysis_date', 'batch_id', 'instrument_id',
                          'revision_number', 'draft_edit_number', 'draft_edit_reason')
                check(all(returned[k] == reviewed[k] for k in fields)
                      and returned['reviewed_by'] is None and returned['reviewed_at'] is None
                      and returned['approved_by'] is None and returned['approved_at'] is None
                      and returned['rejected_by'] == actors['qa'] and returned['rejection_reason'] == deficiency
                      and returned['updated_at'] != reviewed['updated_at'] and snapshots() == history,
                      'supervisory return preserves measurements and old approval, clears review')
                notices = json.loads(sql("""SELECT coalesce(jsonb_agg(jsonb_build_object(
                    'recipient',user_id,'source',source_user_id,'link',link,'message',message)),'[]'::jsonb)
                  FROM public.notifications WHERE organization_id=:'lab'::uuid AND entity_id=:'result'::uuid
                    AND title='Result returned for supervisory review';"""))
                check(len(notices) == 1 and notices[0]['recipient'] == actors['supervisor']
                      and notices[0]['source'] == actors['qa'] and notices[0]['link'] == '/review'
                      and deficiency in notices[0]['message'], 'exact supervisor-only deficiency notification')
                print('REV-07: actual QA supervisory return, immutable measurement evidence and assigned recipient verified.', flush=True)
                continue
            browser.button(button)
            browser.expect_text('Authorize 1 selected results.')
            browser.button('Confirm approval')
            wait_for(lambda: result()['status'] == stage, 'independent corrected authorization')
    new, final_history = result(), snapshots()
    evidence = final_history[-1]['analytical_value']
    check(evidence['analysis_date'] == metadata_date and evidence['batch_id'] == metadata_batch
          and evidence['instrument_id'] == metadata_instrument, 'exact approved analysis metadata retained')
    print('RES-04: browser metadata-only entry, independent reviewer visibility and immutable reapproval evidence verified.', flush=True)
    check(new['canonical_value'] == 1.5 and new['entered_by'] == actors['analyst'] and new['reviewed_by'] == actors['supervisor'] and new['approved_by'] == actors['qa']
          and new['approved_at'] != old['approved_at'] and len(final_history) == 2 and final_history[0] == history[0]
          and sample_status() == 'completed', 'new independent approval, original snapshot retained, completion without Reports')
    verify_status_views(sign_in, 'completed', True)
    # Release only the synthetic project via the independently bound admin RPC.
    sql("""BEGIN; SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'admin','role','authenticated')::text,true);
SELECT public.release_project_for_actor(:'admin',:'lab',:'project','Synthetic release after corrected independent approval');
COMMIT;""", admin=actors['admin'])
    check(sample_status() == 'released', 'corrected project released')
    verify_status_views(sign_in, 'released', False, released=True)
    with Browser() as qa:
        sign_in(qa, 'qa')
        review(qa)
        qa.expect_text('No results pending review')
        check(qa.command('POST', '/execute/sync', {'args': [], 'script': "return document.querySelector('#approved-correction-result')===null;"}) is True, 'released project correction absent')
    check(result() == new and snapshots() == final_history, 'released analytical values and both approvals immutable')
    print('REV-12: actual QA reasoned correction, original analyst edit/resubmit, independent supervisor/QA reapproval, retained old snapshot, sample status and post-release browser safeguard verified.', flush=True)
    # DATA-06/08: preserve corrected metadata and both approvals in released
    # and bounded laboratory exports. Only the disposable fixture is queried.
    archive = json.loads(sql("""BEGIN; SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'admin','role','authenticated')::text,true);
SELECT jsonb_build_object(
 'project',public.export_released_project_records(:'project')::jsonb,
 'results_page',public.export_laboratory_archive_page(:'admin',:'lab','results',:'before_result',1)::jsonb,
 'approvals_page',public.export_laboratory_archive_page(:'admin',:'lab','approval_snapshots',:'result',2)::jsonb);
COMMIT;""", admin=actors['admin'], before_result=RESULT[:-1]).splitlines()[-1])
    project_archive = archive['project']
    check(project_archive['organization_id'] == LAB and project_archive['exported_by'] == actors['admin']
          and project_archive['project']['id'] == PROJECT
          and len(project_archive['results']) == 1 and project_archive['results'][0]['id'] == RESULT,
          'released archive exact laboratory, actor and result')
    fields = ('analysis_date', 'batch_id', 'instrument_id', 'canonical_value', 'revision_reason')
    check(all(project_archive['results'][0][k] == new[k] for k in fields),
          'released archive retains new analytical metadata and correction reason')
    check(len(project_archive['approval_snapshots']) == 2 and
          all(a['result_id'] == RESULT and a['organization_id'] == LAB and
              a['analytical_value'] == b['analytical_value']
              for a,b in zip(project_archive['approval_snapshots'], final_history)),
          'released archive retains both original and corrected analytical snapshots')
    for key, count in (('results_page', 1), ('approvals_page', 2)):
        page = archive[key]
        check(page['organization_id'] == LAB and page['exported_by'] == actors['admin']
              and len(page['records']) == count, 'bounded archive identity and record count: ' + key)
    check(archive['results_page']['records'][0]['key'] == RESULT and
          archive['results_page']['records'][0]['record'] == project_archive['results'][0],
          'paged result matches released archive exactly')
    check([row['record'] for row in archive['approvals_page']['records']] == project_archive['approval_snapshots'],
          'paged approvals match both released archive snapshots exactly')
    check(result() == new and snapshots() == final_history, 'archive retrieval leaves released evidence unchanged')
    print('DATA-06/08: released and paged archives retain corrected metadata, original approval and revised evidence.', flush=True)
    verify_entry_batch(sql, sign_in, actors, status)
    verify_department_work(sql, sign_in, actors, status)
    verify_qc_evidence(sql, sign_in, actors)
    verify_project_register(sql, sign_in, actors)
    verify_unused_test_removal(sql, sign_in, actors)
    verify_microbiology_entry(sql, sign_in, actors, status)
    verify_three_department_review(sql, sign_in, actors)


def verify_three_department_review(sql, sign_in, actors):
    """ROLE-08/17: actual three-department project; only assigned supervision and independent QA can authorize."""
    project = 'f3504900-0000-4000-8000-000000000001'
    sample = 'f3504900-0000-4000-8000-000000000002'
    title = 'CI Three Department Role Scope'
    row_ids = {key: 'f3504900-0000-4000-8000-00000000000' + suffix
               for key, suffix in [('SP1','3'), ('WOB','4'), ('MCFU','5')]}
    ids = {'wet_id':row_ids['SP1'],'instrument_id':row_ids['WOB'],'micro_id':row_ids['MCFU']}
    for key, email in [('instrument','ci-scale-custom-analyst@lablogic.test'),
                       ('micro','ci-scale-microbiologist@lablogic.test')]:
        ids[key] = sql("""SELECT p.id FROM public.profiles p JOIN auth.users u ON u.id=p.id
            WHERE p.organization_id=:'lab'::uuid AND p.deactivated_at IS NULL AND u.email=:'email';""", email=email)
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', ids[key])), 'independent actor '+key)
    check(len({actors['analyst'], ids['instrument'], ids['micro'], actors['supervisor'], actors['qa'], actors['admin']}) == 6,
          'six independently authenticated actors')
    sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'role_project','CI-ROLE-SCOPE',:'role_title','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES(:'role_sample',:'role_project','ROLE-S1','surface_water',current_date,:'lab');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl,analysis_date)
 SELECT v.id::uuid,:'role_sample',c.id,v.actor::uuid,:'lab','draft',v.value,v.value::numeric,c.canonical_unit,c.canonical_unit,false,current_date
 FROM (VALUES (:'wet_id',:'analyst','SP1','2.1'),(:'instrument_id',:'instrument','WOB','3.4'),(:'micro_id',:'micro','MCFU','20')) v(id,actor,abbr,value)
 JOIN public.parameters p ON p.abbreviation=v.abbr AND p.organization_id=:'lab'::uuid
 JOIN public.parameter_configs c ON c.parameter_id=p.id AND c.organization_id=p.organization_id AND c.matrix='surface_water';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'analyst','role','authenticated')::text,true);
UPDATE public.results SET status='pending_review' WHERE id=:'wet_id'::uuid;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'instrument','role','authenticated')::text,true);
UPDATE public.results SET status='pending_review' WHERE id=:'instrument_id'::uuid;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'micro','role','authenticated')::text,true);
UPDATE public.results SET status='pending_review' WHERE id=:'micro_id'::uuid;
COMMIT;
""", role_project=project, role_sample=sample, role_title=title, analyst=actors['analyst'], **ids)

    def rows():
        return json.loads(sql("""SELECT jsonb_object_agg(p.abbreviation,jsonb_build_object('row',to_jsonb(r),'name',p.name,'department',p.department_id))
            FROM public.results r JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=r.organization_id
            JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
            WHERE r.sample_id=:'role_sample'::uuid AND r.organization_id=:'lab'::uuid;""",role_sample=sample))

    initial = rows()
    check(set(initial)==set(row_ids) and len({x['department'] for x in initial.values()})==3
          and all(x['row']['status']=='pending_review' and x['row']['id']==row_ids[k] for k,x in initial.items()),
          'exact three departments with one submitted analytical result each')
    labels = {key:'Select ROLE-S1 / '+x['name'] for key,x in initial.items()}
    def open_project(browser, role):
        sign_in(browser, role)
        browser.go(ORIGIN+'/review')
        browser.expect_text(title)
        browser.click("//tr[.//span[normalize-space(.)='"+title+"']]//button[normalize-space(.)='Open review']",'xpath')

    with Browser() as admin:
        open_project(admin,'admin')
        admin.expect_text('Read-only review stage.')
        wait_for(lambda: admin.command('POST','/execute/sync',{'args':[list(labels.values())],'script':"""
const all=Array.from(document.querySelectorAll('input[type=checkbox][aria-label]'));
const buttons=Array.from(document.querySelectorAll('button'));
return arguments[0].every(label=>all.some(e=>e.getAttribute('aria-label')===label&&e.disabled))
 && !buttons.some(b=>['Approve Selected for QA','Final Approve Selected','Reject Selected'].includes(b.textContent.trim()));
"""}), 'administrator sees all submitted cells read-only')
    check(rows()==initial,'administrator-only review does not alter any result')
    with Browser() as supervisor:
        open_project(supervisor,'supervisor')
        supervisor.button('Select eligible (1)')
        wait_for(lambda: supervisor.command('POST','/execute/sync',{'args':[labels['SP1'],[labels['WOB'],labels['MCFU']]],'script':"""
const all=Array.from(document.querySelectorAll('input[type=checkbox][aria-label]'));
const one=all.find(e=>e.getAttribute('aria-label')===arguments[0]);
return !!one && one.checked && !one.disabled && arguments[1].every(label=>{
 const e=all.find(e=>e.getAttribute('aria-label')===label);return !e || (e.disabled&&!e.checked);
});
"""}), 'assigned supervisor selects only wet chemistry result')
        supervisor.button('Approve Selected for QA')
        supervisor.expect_text('Authorize 1 selected results.')
        supervisor.button('Confirm approval')
        wait_for(lambda: rows()['SP1']['row']['status']=='reviewed','actual scoped supervisory transition')
    reviewed = rows()
    check(reviewed['SP1']['row']['reviewed_by']==actors['supervisor'] and all(reviewed[k]==initial[k] for k in ('WOB','MCFU')),
          'technical review leaves both other departments byte-for-byte unchanged')
    with Browser() as qa:
        open_project(qa,'qa')
        qa.button('Select eligible (1)')
        qa.button('Final Approve Selected')
        qa.expect_text('Authorize 1 selected results.')
        qa.button('Confirm approval')
        wait_for(lambda: rows()['SP1']['row']['status']=='approved','independent QA approves reviewed result')
    final = rows()
    r = final['SP1']['row']
    check(r['entered_by']==actors['analyst'] and r['reviewed_by']==actors['supervisor'] and r['approved_by']==actors['qa']
          and r['approved_at'] and r['canonical_value']==initial['SP1']['row']['canonical_value']
          and all(final[k]==initial[k] for k in ('WOB','MCFU')), 'independent QA and unchanged unrelated department evidence')
    print('ROLE-08/17: real three-department review; admin read-only, assigned supervisor and independent QA authorize only the reviewed result.',flush=True)


def verify_status_views(sign_in, sample_state, ready, released=False):
    """REV-10/PRJ-08/REP-01: compare recorded lifecycle and ready actions across actual views."""
    finished = int(sample_state in ('completed', 'released'))
    status_label = sample_state.replace('_', ' ')
    project_state = 'completed' if released else 'active'
    with Browser() as admin:
        sign_in(admin, 'admin')
        admin.go(ORIGIN + '/')
        def dashboard_ready():
            return admin.command('POST', '/execute/sync', {'args': [], 'script': r"""
const d=[...document.querySelectorAll('section[aria-label="Current workflow totals"] dt')]
 .find(e=>e.textContent.trim()==='Projects ready for release');
const n=d?.nextElementSibling?.textContent?.trim().replaceAll(',','');
return n && /^\d+$/.test(n) ? {count:Number(n)} : null;
"""})
        ready_count = wait_for(dashboard_ready, 'dashboard authoritative ready count')['count']
        if not released:
            admin.fill('input[aria-label="Search active projects"]', 'CI-BROWSER-CORR')
            wait_for(lambda: admin.command('POST', '/execute/sync', {'args': [TITLE, finished], 'script': r"""
const row=[...document.querySelectorAll('section[aria-label="Active work"] tbody tr')]
 .find(r=>r.querySelector('a')?.textContent.trim()===arguments[0]);
const progress=row?.querySelector('.wfc-progress-label');
return progress?.textContent.replace(/\s/g,'')===String(arguments[1])+'/1'+String(100*arguments[1])+'%';
"""}), 'dashboard target sample completion')
        admin.go(ORIGIN + '/projects')
        admin.fill('input[aria-label="Search projects"]', 'CI-BROWSER-CORR')
        wait_for(lambda: admin.command('POST', '/execute/sync', {'args': [TITLE, finished, project_state], 'script': r"""
const row=[...document.querySelectorAll('tbody tr')].find(r=>r.querySelector('a')?.textContent.trim()===arguments[0]);
return row?.querySelector('.workspace-progress .font-medium')?.textContent.trim()===String(arguments[1])+' / 1'
 && row?.querySelector('.status-badge')?.textContent.trim().toLowerCase()===arguments[2];
"""}), 'project register agrees with lifecycle')
        admin.go(ORIGIN + '/projects/' + PROJECT)
        admin.expect_text(f'{finished}/1 completed / released (recorded sample status)')
        wait_for(lambda: admin.command('POST', '/execute/sync', {'args': [status_label], 'script': r"""
const row=[...document.querySelectorAll('tbody tr')].find(r=>r.cells[0]?.textContent.trim()==='CORR-S1');
return row?.querySelector('.status-badge')?.textContent.trim().toLowerCase()===arguments[0];
"""}), 'project detail sample status')
        admin.go(ORIGIN + '/samples?project=' + PROJECT)
        wait_for(lambda: admin.command('POST', '/execute/sync', {'args': [status_label], 'script': r"""
const row=[...document.querySelectorAll('tbody tr')].find(r=>r.querySelector('button.workspace-identity')?.textContent.trim()==='CORR-S1');
return row?.querySelector('.status-badge')?.textContent.trim().toLowerCase()===arguments[0];
"""}), 'sample register agrees with lifecycle')
        admin.go(ORIGIN + '/reports')
        wait_for(lambda: admin.command('POST', '/execute/sync', {'args': [TITLE, ready_count, ready, released], 'script': r"""
const metrics=[...document.querySelectorAll('[aria-label="Release readiness"] button strong')];
if(metrics.length!==3 || !metrics.every(m=>/^\d+$/.test(m.textContent.trim())))return false;
const rows=[...document.querySelectorAll('tbody tr')];
if(rows.length!==Number(metrics[0].textContent))return false;
const buttons=rows.flatMap(r=>[...r.querySelectorAll('button')].filter(b=>b.textContent.trim()==='Release to Client'));
const target=rows.find(r=>r.cells[0]?.querySelector('span')?.textContent.trim()===arguments[0]);
if(Number(metrics[1].textContent)!==arguments[1] || buttons.length!==rows.length || buttons.filter(b=>!b.disabled).length!==arguments[1])return false;
if(arguments[3])return !target;
const action=[...(target?.querySelectorAll('button')||[])].find(b=>b.textContent.trim()==='Release to Client');
return !!action && action.disabled===!arguments[2];
"""}), 'report count and enabled release actions agree with dashboard and target lifecycle')
    with Browser() as analyst:
        sign_in(analyst, 'analyst')
        analyst.go(ORIGIN + '/results/scale-chemistry?project=' + PROJECT)
        analyst.element('input[aria-label="CORR-S1 / SP1"]')
        analyst.click("//summary[normalize-space(.)='Sample status and visible approval progress']", 'xpath')
        analyst.expect_text(f'{finished}/1 visible samples completed / released')
        analyst.expect_text(f'{100 * finished}% of visible results approved')
        check(analyst.command('POST', '/execute/sync', {'args': [], 'script': "return document.querySelector('input[aria-label=\"CORR-S1 / SP1\"]').disabled;"}) == bool(finished), 'assigned analyst editability agrees with workflow')
    if finished:
        for role in ('admin', 'supervisor'):
            with Browser() as viewer:
                sign_in(viewer, role)
                viewer.go(ORIGIN + '/results/scale-chemistry?project=' + PROJECT)
                viewer.element('input[aria-label="CORR-S1 / SP1"]')
                check(viewer.command('POST', '/execute/sync', {'args': [], 'script': """
const e=document.querySelector('input[aria-label="CORR-S1 / SP1"]');
return !!e && e.disabled && e.value==='1.5';
"""}) is True, 'approved or released result is read-only for ' + role)
        print('REV-13: assigned supervisor and administrator see the unchanged approved value but cannot edit it.', flush=True)
    print('REV-10/PRJ-08/REP-01: cross-view sample and release status verified for ' + sample_state, flush=True)


def verify_incomplete_review(sign_in, open_review, rows, target, actors, resubmitted, others_unchanged):
    """REV-02/08 and UX-03: positive and negative confirmation for a partial project."""
    selection = 'input[aria-label^="Select QENT-2 / "]'
    before = resubmitted
    for role, complete, button, next_status in (
        ('supervisor', 4, 'Approve Selected for QA', 'reviewed'),
        ('qa', 1, 'Final Approve Selected', 'approved'),
    ):
        with Browser() as browser:
            sign_in(browser, role)
            open_review(browser)
            browser.click(selection)
            browser.button(button)
            browser.expect_text('Authorize 1 selected results.')
            browser.expect_text(f'{complete} complete samples, {6-complete} incomplete samples. This is not project release.')
            browser.click("//*[@role='alertdialog']//button[normalize-space(.)='Cancel']", 'xpath')
            wait_for(lambda: browser.command('POST', '/execute/sync', {'args': [], 'script': "return !document.querySelector('[role=alertdialog]');"}), 'approval cancellation closes confirmation')
            check(rows() == before, 'cancelled ' + role + ' approval preserves every result')
            browser.button(button)
            browser.expect_text(f'{complete} complete samples, {6-complete} incomplete samples. This is not project release.')
            browser.button('Confirm approval')
            wait_for(lambda: rows()[target]['status'] == next_status, 'selected result reaches ' + next_status)
        after = rows()
        others_unchanged(before, after, 'unselected records unchanged after ' + role + ' approval')
        check(after[target]['canonical_value'] == before[target]['canonical_value'] and after[target]['entered_by'] == actors['analyst'], 'review does not change analytical evidence')
        check(after[target]['reviewed_by'] == actors['supervisor'], 'independent supervisor retained')
        if role == 'qa':
            check(after[target]['approved_by'] == actors['qa'], 'independent QA approver recorded')
        before = after
    print('REV-02/08 and UX-03: exact incomplete-project warning, cancellation and independent selected approval verified without changing unselected rows.', flush=True)


def verify_entry_batch(sql, sign_in, actors, status):
    """Actual browser coverage for #19/#25/#27/#29 on an independent project."""
    import http.client
    endpoint = urlsplit(status['API_URL'])
    check(endpoint.scheme == 'http' and endpoint.hostname in ('127.0.0.1', 'localhost')
          and endpoint.port and not endpoint.username and not endpoint.password
          and not endpoint.path.strip('/'), 'local API only')
    project = 'f3504200-0000-4000-8000-000000000001'
    project_title = 'CI Browser Quantitation Project'
    conn = http.client.HTTPConnection(endpoint.hostname, endpoint.port, timeout=20)
    try:
        conn.request('POST', '/auth/v1/signup', json.dumps({
            'email': 'ci-scale-colleague@lablogic.test', 'password': PASSWORD,
        }), {'apikey': status.get('ANON_KEY') or status['PUBLISHABLE_KEY'], 'Content-Type': 'application/json'})
        response = conn.getresponse()
        check(response.status == 200, 'synthetic colleague signup')
        payload = json.loads(response.read())
    finally:
        conn.close()
    colleague = (payload.get('user') or payload).get('id')
    check(isinstance(colleague, str) and bool(re.fullmatch(r'[0-9a-f-]{36}', colleague))
          and colleague not in actors.values(), 'independent colleague')
    sql("""
BEGIN;
UPDATE public.profiles SET organization_id=:'lab',full_name='Synthetic Entry Colleague',has_completed_tour=true WHERE id=:'colleague';
INSERT INTO public.user_roles(user_id,role,department_id,organization_id)
 VALUES(:'colleague','wet_chemistry_analyst','f3504000-0000-4000-8000-000000000002',:'lab');
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'entry_project','CI-ENTRY-BATCH',:'entry_title','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type)
 VALUES('f3504200-0000-4000-8000-000000000002','Synthetic bounded concentration','QENTRY','wet_chemistry','Physico-Chemical',
 'f3504000-0000-4000-8000-000000000002',:'lab','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,min_value,max_value,organization_id)
 VALUES('f3504200-0000-4000-8000-000000000003','f3504200-0000-4000-8000-000000000002','surface_water',
 'f3504000-0000-4000-8000-000000000005','mg/L',0.1,0.5,3,0,10,:'lab');
INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id)
 SELECT :'entry_project','QENT-'||i,'surface_water',current_date,:'lab' FROM generate_series(1,6) i;
INSERT INTO public.results(sample_id,parameter_config_id,organization_id,status,entered_by,entered_value,canonical_value,entered_unit,canonical_unit,entered_at,is_below_mdl)
 SELECT id,'f3504200-0000-4000-8000-000000000003',organization_id,'draft',
 CASE WHEN sample_id='QENT-6' THEN :'colleague'::uuid ELSE :'analyst'::uuid END,
 CASE WHEN sample_id='QENT-6' THEN '3.2' END,
 CASE WHEN sample_id='QENT-6' THEN 3.2 END,
 CASE WHEN sample_id='QENT-6' THEN 'mg/L' END,
 CASE WHEN sample_id='QENT-6' THEN 'mg/L' END,
 CASE WHEN sample_id='QENT-6' THEN now() END,false
 FROM public.samples WHERE project_id=:'entry_project'::uuid AND organization_id=:'lab'::uuid;
COMMIT;
""", entry_project=project, entry_title=project_title, colleague=colleague, analyst=actors['analyst'])

    def rows():
        data = json.loads(sql("""
SELECT jsonb_object_agg(s.sample_id,to_jsonb(r))
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 WHERE s.project_id=:'entry_project'::uuid AND s.organization_id=:'lab'::uuid;
""", entry_project=project))
        check(set(data) == {'QENT-' + str(i) for i in range(1, 7)}, 'exact entry fixture')
        return data

    def selector(i):
        return 'input[aria-label="QENT-' + str(i) + ' / QENTRY"]'

    def cell_value(browser, i):
        return browser.command('GET', '/element/' + browser.element(selector(i)) + '/property/value')

    def cell_text(browser, i):
        target = browser.element('//td[.//input[@aria-label="QENT-' + str(i) + ' / QENTRY"]]', 'xpath')
        return browser.command('GET', '/element/' + target + '/text')

    def choose(browser, title):
        browser.click('[aria-label="Project"]')
        browser.click("//*[@role='option' and contains(normalize-space(.),'" + title + "')]", 'xpath')

    def install_draft_probe(browser, mode):
        browser.command('POST', '/execute/sync', {'args': [mode], 'script': """
            const original = window.fetch;
            const probe = {calls:0, release:null, mode:arguments[0], status:null};
            window.__ciDraftProbe = probe;
            window.__ciDraftRestore = () => {window.fetch=original;};
            window.fetch = async function(input, init) {
              const url = new URL(typeof input==='string'?input:input instanceof URL?input.href:input.url, location.href);
              if (!['127.0.0.1','localhost'].includes(url.hostname) ||
                  !url.pathname.endsWith('/rpc/save_draft_results_for_actor'))
                return original.call(this,input,init);
              probe.calls++;
              if (probe.mode==='delay') await new Promise(resolve=>{probe.release=resolve;});
              const response=await original.call(this,input,init);
              probe.status=response.status;
              if (probe.mode==='drop' && response.ok) throw new TypeError('Synthetic lost draft acknowledgement');
              return response;
            };
        """})

    def restore_draft_probe(browser):
        browser.command('POST','/execute/sync',{'args':[],'script':
            'window.__ciDraftProbe.release?.();window.__ciDraftRestore();delete window.__ciDraftProbe;delete window.__ciDraftRestore;'})

    original = rows()
    check(all(original['QENT-' + str(i)]['entered_value'] is None for i in range(1, 6))
          and original['QENT-6']['entered_by'] == colleague and original['QENT-6']['canonical_value'] == 3.2,
          'five blank own drafts and one filled colleague draft')
    with Browser() as other:
        sign_in(other, 'colleague')
        other.go(ORIGIN + '/results/scale-chemistry?project=' + project)
        check(cell_value(other, 6) == '3.2', 'colleague independently retrieves own recorded draft')
    with Browser() as browser:
        sign_in(browser, 'analyst')
        browser.go(ORIGIN + '/results/scale-chemistry?project=' + project)
        browser.element(selector(1))
        # Existing read RLS deliberately exposes own entered values and assigned
        # empty placeholders, not another analyst's filled draft. Do not widen
        # the read policy merely to satisfy an incorrect UI assumption.
        check(browser.command('POST', '/execute/sync', {'args': [selector(6)],
              'script': 'return document.querySelector(arguments[0]) === null;'}) is True,
              'colleague filled draft is not exposed to this analyst')
        print('Entry browser: five own draft cells loaded; colleague filled draft excluded by read policy.', flush=True)
        browser.fill(selector(1), '0.05')
        for invalid, message in [('12,5', 'Enter a complete number'), ('abc', 'Enter a complete number'),
                                 ('-1', 'Result is below the configured minimum.'), ('11', 'Result exceeds the configured maximum.'),
                                 ('9007199254740992', 'Enter a complete number')]:
            browser.fill(selector(2), invalid)
            wait_for(lambda: message in cell_text(browser, 2), 'current cell error: ' + message)
            check(browser.command('GET', '/element/' + browser.element(selector(2)) + '/attribute/aria-invalid') == 'true',
                  'invalid current value identified')
            browser.button('Save All')
            browser.expect_text('Correct the listed results before saving. Nothing was submitted.')
            check(rows() == original and cell_value(browser, 1) == '0.05' and cell_value(browser, 2) == invalid,
                  'invalid batch does not persist even its valid row, and both edits survive')
        browser.fill(selector(2), '0.2')
        browser.fill(selector(3), 'ND')
        browser.fill(selector(4), '<0.1')
        browser.fill(selector(5), '1.23456')
        wait_for(lambda: 'Below MDL' in cell_text(browser, 1) and 'Below LOQ' in cell_text(browser, 2)
                 and 'Below MDL' in cell_text(browser, 3) and 'Below MDL' in cell_text(browser, 4)
                 and 'Below MDL' not in cell_text(browser, 5) and 'Below LOQ' not in cell_text(browser, 5),
                 'qualifiers belong to exact current cells, not the grid legend')
        print('Entry browser: invalid batch refusal and current per-cell qualifiers verified.', flush=True)
        choose(browser, TITLE)
        browser.expect_text('Discard unsaved changes?')
        browser.button('Stay here')
        check(cell_value(browser, 1) == '0.05' and cell_value(browser, 5) == '1.23456'
              and rows() == original, 'cancelling project switch preserves all pending edits')
        # #27 UX-04: delay an actual browser save before dispatch. The pending
        # controls and exact edits must survive until the request is released.
        install_draft_probe(browser, 'delay')
        try:
            browser.button('Save All')
            wait_for(lambda: browser.command('POST','/execute/sync',{'args':[],
                'script':'return typeof window.__ciDraftProbe.release==="function";'}), 'actual delayed draft request')
            browser.expect_text('Saving changes…')
            check(rows() == original and cell_value(browser, 1) == '0.05' and cell_value(browser, 5) == '1.23456',
                  'slow request retains both edits before database dispatch')
            check(browser.command('POST','/execute/sync',{'args':[selector(1)],'script':
                "return document.querySelector(arguments[0]).disabled && [...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Save All'&&b.disabled);"}),
                'slow save disables editing and duplicate save')
            browser.command('POST','/execute/sync',{'args':[],'script':'window.__ciDraftProbe.release();'})
            wait_for(lambda: rows()['QENT-5']['canonical_value'] == 1.23456, 'valid batch persisted')
            browser.expect_text('All changes saved')
            check(browser.command('POST','/execute/sync',{'args':[],'script':
                'return window.__ciDraftProbe.calls===1 && window.__ciDraftProbe.status===200;'}), 'one successful delayed save')
        finally:
            restore_draft_probe(browser)
        print('RES-10/UX-04: delayed actual browser save retains entries, disables duplicate writes and commits exactly once.', flush=True)
        print('Entry browser: valid batch persisted after cancelling project switch.', flush=True)
        saved = rows()
        for i, raw, number, qualifier, below in [
            (1, '0.05', 0.05, 'below_mdl', True), (2, '0.2', 0.2, 'below_loq', False),
            (3, 'ND', None, 'ND', True), (4, '<0.1', None, '<', True),
            (5, '1.23456', 1.23456, None, False),
        ]:
            row = saved['QENT-' + str(i)]
            check(row['entered_value'] == raw and row['canonical_value'] == number and row['qualifier'] == qualifier
                  and row['is_below_mdl'] is below and row['entered_unit'] == row['canonical_unit'] == 'mg/L'
                  and row['entered_by'] == actors['analyst'] and row['status'] == 'draft'
                  and row['updated_at'] != original['QENT-' + str(i)]['updated_at'], 'exact result evidence row ' + str(i))
        check(saved['QENT-6'] == original['QENT-6'], 'colleague unchanged after batch save')
        # Explicit discard must not leak an edit into the next selected project.
        browser.fill(selector(5), '2.7')
        choose(browser, TITLE)
        browser.expect_text('Discard unsaved changes?')
        browser.button('Discard and continue')
        browser.element('input[aria-label="CORR-S1 / SP1"]')
        choose(browser, project_title)
        browser.element(selector(5))
        check(cell_value(browser, 5) == '1.23456' and rows() == saved, 'confirmed discard does not persist')
        # Clear one saved result via actual keyboard events in the controlled input.
        cell = browser.element(selector(5))
        browser.command('POST', '/element/' + cell + '/value', {'text': '\ue009a\ue000\ue003',
            'value': ['\ue009', 'a', '\ue000', '\ue003']})
        wait_for(lambda: cell_value(browser, 5) == '', 'cleared input')
        browser.fill('textarea[id="saved-draft-change-reason"]','Synthetic correction: clear prior reading')
        # Lose only the acknowledgement of a genuinely committed clear. Verify
        # the actual recovery UI, authorized readback, and no automatic replay.
        install_draft_probe(browser, 'drop')
        try:
            browser.button('Save All')
            browser.expect_text('Save outcome not confirmed')
            wait_for(lambda: rows()['QENT-5']['entered_value'] is None, 'cleared stored result despite lost acknowledgement')
            browser.button('Check stored values')
            browser.expect_text('1 of 1 rows currently match the proposed fields. 0 rows are unavailable.')
            browser.expect_text('At least one revision changed, is locked, or is unavailable.')
            check(browser.command('POST','/execute/sync',{'args':[],'script':
                "return window.__ciDraftProbe.calls===1 && window.__ciDraftProbe.status===200 && [...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Save All'&&b.disabled) && ![...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Resume editing');"}),
                'committed uncertain save is not replayable')
        finally:
            restore_draft_probe(browser)
        cleared = rows()
        choose(browser, TITLE)
        browser.expect_text('Discard unsaved changes?')
        browser.button('Discard and continue')
        browser.element('input[aria-label="CORR-S1 / SP1"]')
        choose(browser, project_title)
        browser.element(selector(5))
        check(cell_value(browser, 5) == '' and rows() == cleared, 'discard retains the exact committed clear')
        browser.expect_text('All changes saved')
        print('RES-10: committed browser write with lost acknowledgement, exact fresh readback, blocked replay and safe discard verified.', flush=True)
        check(all(cleared['QENT-5'][field] is None for field in
                  ('entered_value', 'canonical_value', 'entered_unit', 'canonical_unit', 'qualifier', 'entered_at'))
              and cleared['QENT-5']['is_below_mdl'] is False, 'clear removes quantitative evidence')
        # Save a note independently of the numerical value before submission.
        ordinary_note = 'Synthetic quantitation comment before review'
        comment_trigger = 'button[aria-label="Comment for QENT-2 / QENTRY"]'

        def click_current_comment():
            # Saving invalidates the grid queries; the previous element can
            # become stale. Center it away from the sticky entry footer and
            # use a freshly resolved native WebDriver click on each attempt.
            browser.command('POST', '/execute/sync', {'args': [comment_trigger],
                'script': "document.querySelector(arguments[0])?.scrollIntoView({block:'center',inline:'nearest'});"})
            return browser._click(browser.element(comment_trigger))

        wait_for(click_current_comment, 'open current ordinary comment')
        browser.fill('textarea[aria-label="Analyst comment"]', ordinary_note)
        browser.button('Save All changes')
        wait_for(lambda: rows()['QENT-2']['analyst_notes'] == ordinary_note, 'ordinary note persisted')
        browser.expect_text('All changes saved')
        noted = rows()
        check(all(noted['QENT-2'][k] == cleared['QENT-2'][k] for k in
                  ('entered_by', 'entered_at', 'entered_value', 'canonical_value', 'status')),
              'note-only save preserves numerical evidence and entry time')
        check(all(noted[k] == cleared[k] for k in cleared if k != 'QENT-2'), 'note does not edit any other row')
        def close_comment():
            expanded = browser.command('POST', '/execute/sync', {'args': [comment_trigger],
                'script': "return document.querySelector(arguments[0])?.getAttribute('aria-expanded') ?? null;"})
            if expanded == 'false':
                return True
            if expanded == 'true':
                click_current_comment()
            return False

        wait_for(close_comment, 'close saved ordinary comment')
        # RES-18: seed a recorded warning in the disposable CI laboratory,
        # then exercise the real first-submission confirmation and reviewer view.
        warning_id = 'f3504200-0000-4000-8000-000000000099'
        warning_reason = 'Synthetic warning checked against independent bench record'
        sql("""INSERT INTO public.validation_errors(id,result_id,organization_id,error_code,message,severity)
 VALUES(:'flag',:'result_id',:'lab','CI-RES18','Synthetic first-submission warning','warning');""",
            flag=warning_id, result_id=noted['QENT-1']['id'])
        wait_for(lambda: browser._click(browser.element(
            "//button[starts-with(normalize-space(.),'Submit for Review')]", 'xpath')), 'open current submission')
        browser.expect_text('Submit Results for Review')
        browser.expect_text('4 of your own saved result(s)')
        browser.expect_text('Visible blank drafts: 1.')
        browser.expect_text('Visible filled drafts owned by other users: 0.')
        browser.expect_text('Synthetic first-submission warning')
        disabled = "return [...document.querySelectorAll('[role=alertdialog] button')].find(b=>b.textContent.trim()==='Submit for Review')?.disabled;"
        check(browser.command('POST','/execute/sync',{'args':[],'script':disabled}) is True,
              'first submission blocked without warning explanation')
        check(rows() == noted, 'unexplained warning has not changed any result')
        browser.fill('textarea[id="submission-warning-reason"]', warning_reason)
        wait_for(lambda: browser.command('POST','/execute/sync',{'args':[],'script':disabled}) is False,
                 'reasoned first submission enabled')
        browser.click("//*[@role='alertdialog']//button[normalize-space(.)='Submit for Review']", 'xpath')
        wait_for(lambda: all(rows()['QENT-' + str(i)]['status'] == 'pending_review' for i in range(1, 5)),
                 'only selected valid drafts submitted')
    final = rows()
    explanation = final['QENT-1']['submission_warning_explanation']
    check(explanation['reason']==warning_reason and explanation['actorId']==actors['analyst']
          and explanation['sourceRevision']==noted['QENT-1']['updated_at']
          and [flag['id'] for flag in explanation['flags']]==[warning_id]
          and bool(explanation['recordedAt']), 'server records exact warning, actor, reason and source revision')
    check(sql("SELECT (resolved IS NOT TRUE)::text FROM public.validation_errors WHERE id=:'flag' AND organization_id=:'lab';",
              flag=warning_id)=='true', 'analyst explanation does not resolve warning')
    check(final['QENT-5'] == cleared['QENT-5'] and final['QENT-6'] == original['QENT-6'],
          'blank and colleague drafts excluded without revision changes')
    print('Actual browser: range/grammar feedback, atomic invalid batch refusal, numeric/ND/limit qualifiers, exact stored precision, guarded project switch, clear and selective submission verified.', flush=True)

    # #29: prove an actual independent reviewer rejection, stored analyst reply
    # and resubmission with accessible immutable feedback history. Use only one
    # selected result and compare all other rows at each step.
    general = 'Synthetic supervisor clarification required'
    specific = 'Confirm the recorded quantitation result'
    reply = 'Synthetic analyst response: original instrument record checked'
    entry_route = ORIGIN + '/results/scale-chemistry?project=' + project
    target = 'QENT-2'
    cell_feedback = 'button[aria-label^="QENT-2 · "]'
    analyst_feedback = 'button[aria-label="Feedback for QENT-2 / QENTRY"]'

    def open_review(browser):
        browser.go(ORIGIN + '/review')
        browser.expect_text(project_title)
        browser.click("//tr[.//span[normalize-space(.)='" + project_title + "']]//button[normalize-space(.)='Open review']", 'xpath')

    def others_unchanged(before, after, label):
        check(all(before[k] == after[k] for k in before if k != target), label)

    with Browser() as supervisor:
        sign_in(supervisor, 'supervisor')
        open_review(supervisor)
        warning_cell = 'button[aria-label^="QENT-1 · "]'
        supervisor.click(warning_cell)
        supervisor.expect_text(warning_reason)
        supervisor.expect_text('Synthetic first-submission warning')
        print('RES-18: first submission blocks unexplained recorded warning; exact actor, revision and reason retained and visible to independent supervisor.', flush=True)
    # Exercise the existing rejection workflow in a fresh reviewer session:
    # closing one Radix popover can leave focus restoration pending.
    with Browser() as supervisor:
        sign_in(supervisor, 'supervisor')
        open_review(supervisor)
        supervisor.click('input[aria-label^="Select QENT-2 / "]')
        supervisor.click(cell_feedback)
        supervisor.expect_text(ordinary_note)
        supervisor.fill('textarea[aria-label="Feedback draft"]', specific)
        wait_for(lambda: supervisor.command('POST', '/execute/sync', {
            'args': [specific], 'script': 'return document.querySelector(\'textarea[aria-label="Feedback draft"]\')?.value === arguments[0];'}),
            'specific feedback input contains the complete intended text')
        supervisor.button('Save draft')
        wait_for(lambda: supervisor.command('POST', '/execute/sync', {
            'args': [cell_feedback], 'script': 'return document.querySelector(arguments[0])?.getAttribute("aria-expanded") === "false";'}),
            'saved reviewer feedback popover closed')
        supervisor.button('Reject Selected')
        supervisor.expect_text('This will return 1 selected results to the analyst for correction and renewed review.')
        supervisor.expect_text('Individual comments (1):')
        supervisor.expect_text(specific)
        supervisor.fill('textarea[aria-label="General rejection reason"]', general)
        supervisor.button('Reject Selected Results')
        wait_for(lambda: rows()[target]['status'] == 'draft', 'only selected result returned')
    rejected = rows()
    check(general in (rejected[target]['rejection_reason'] or ''), 'general rejection reason retained')
    check(specific in (rejected[target]['rejection_reason'] or ''), 'individual rejection reason retained')
    check(rejected[target]['analyst_notes'] == ordinary_note, 'rejection retains original analyst note')
    check(rejected[target]['entered_by'] == actors['analyst'], 'rejection retains original analyst identity')
    others_unchanged(final, rejected, 'unselected results unchanged after rejection')

    with Browser() as analyst:
        sign_in(analyst, 'analyst')
        analyst.go(entry_route)
        analyst.element(selector(2))
        # Re-resolve a potentially refreshed grid trigger on each native click attempt.
        wait_for(lambda: analyst._click(analyst.element(analyst_feedback)), 'open returned analyst feedback')
        analyst.expect_text(general)
        print('Entry browser: returned feedback opened.', flush=True)
        analyst.expect_text(specific)
        analyst.button('Load feedback history')
        analyst.expect_text('Returned by reviewer')
        print('Entry browser: recorded return history loaded.', flush=True)
        analyst.fill('textarea[aria-label="Analyst response"]', reply)
        analyst.button('Save All changes')
        wait_for(lambda: rows()[target]['analyst_notes'] == reply, 'analyst reply persisted')
        analyst.expect_text('All changes saved')
        replied = rows()
        check(all(replied[target][k] == rejected[target][k] for k in
                  ('entered_by', 'entered_at', 'entered_value', 'canonical_value', 'status', 'rejection_reason')),
              'reply changes neither the numerical record nor rejection evidence')
        others_unchanged(rejected, replied, 'unselected results unchanged by reply')
        print('Entry browser: exact returned-result reply persisted.', flush=True)
        # Expanded history can position the popover over its own trigger. Close
        # through the actual Escape key on the focused dialog rather than
        # retrying a click on an obscured trigger; verify it really closes.
        expanded = lambda: analyst.command('POST', '/execute/sync', {
            'args': [analyst_feedback], 'script': 'return document.querySelector(arguments[0])?.getAttribute("aria-expanded") === "true";'})
        if expanded():
            active = analyst.command('GET', '/element/active')
            active_id = next(iter(active.values()))
            analyst.command('POST', '/element/' + active_id + '/value', {'text': '\ue00c', 'value': ['\ue00c']})
        wait_for(lambda: not expanded(), 'returned feedback popover closed')
        analyst.click("//button[starts-with(normalize-space(.),'Submit for Review')]", 'xpath')
        analyst.expect_text('1 of your own saved result(s)')
        analyst.click("//*[@role='alertdialog']//button[normalize-space(.)='Submit for Review']", 'xpath')
        wait_for(lambda: rows()[target]['status'] == 'pending_review', 'returned result resubmitted')
    resubmitted = rows()
    check(resubmitted[target]['analyst_notes'] == reply and resubmitted[target]['rejection_reason'] == rejected[target]['rejection_reason'],
          'reply and rejection retained at resubmission')
    others_unchanged(replied, resubmitted, 'other result revisions unchanged on resubmission')

    with Browser() as supervisor:
        sign_in(supervisor, 'supervisor')
        open_review(supervisor)
        wait_for(lambda: supervisor.command('POST', '/execute/sync', {'args': [cell_feedback, '[aria-label="Has comment"]'],
                 'script': 'return !!document.querySelector(arguments[0])?.querySelector(arguments[1]);'}),
                 'reviewer sees comment indicator on resubmitted result')
        supervisor.click(cell_feedback)
        supervisor.expect_text(reply)
        supervisor.expect_text(general)
        supervisor.button('Load feedback history')
        supervisor.expect_text('Returned by reviewer')
        supervisor.expect_text('Analyst note saved')
        supervisor.expect_text('Resubmitted — note at submission')
        supervisor.expect_text(specific)
    print('RES-19/21 REV-04/05: actual note-only save, independent selective rejection, analyst reply and resubmission, exact reviewer comment indicator and durable history verified.', flush=True)
    verify_incomplete_review(sign_in, open_review, rows, target, actors, resubmitted, others_unchanged)

    # RES-14: use a separate supervisor and receiving analyst through the
    # actual UI. The previous colleague remained protected until authorization.
    handover_target = 'QENT-6'
    before_handover = rows()
    check(before_handover[handover_target]['entered_by'] == colleague
          and before_handover[handover_target]['entered_value'] == '3.2'
          and before_handover[handover_target]['status'] == 'draft', 'original colleague measurement before handover')
    handover_reason = 'Synthetic authorized shift handover'
    with Browser() as supervisor:
        sign_in(supervisor, 'supervisor')
        supervisor.go(entry_route)
        supervisor.button('Transfer draft')
        supervisor.expect_text('Controlled analyst handover')
        supervisor.click('select[aria-label="Saved draft"]')
        supervisor.click("//select[@aria-label='Saved draft']/option[contains(.,'QENT-6')]", 'xpath')
        supervisor.click('select[aria-label="Receiving analyst"]')
        supervisor.click("//select[@aria-label='Receiving analyst']/option[@value='"+actors['analyst']+"']", 'xpath')
        confirm = "return [...document.querySelectorAll('[role=dialog] button')].find(b=>b.textContent.trim()==='Authorize handover')?.disabled;"
        check(supervisor.command('POST','/execute/sync',{'args':[],'script':confirm}) is True,'handover requires reason')
        supervisor.fill('textarea[aria-label="Handover reason"]', handover_reason)
        supervisor.button('Authorize handover')
        wait_for(lambda: rows()[handover_target]['entered_by'] == actors['analyst'], 'authorized draft custody transfer')
    handed = rows()
    old = before_handover[handover_target]
    transferred = handed[handover_target]
    check(all(old[k] == transferred[k] for k in ('entered_value','canonical_value','entered_at','status','analyst_notes')), 'transfer does not rewrite the measurement')
    history = transferred['draft_handover_history']
    check(len(history)==1 and history[0]['from_actor']==colleague and history[0]['to_actor']==actors['analyst']
          and history[0]['authorized_by']==actors['supervisor'] and history[0]['reason']==handover_reason,
          'original actor, receiving actor, independent authorizer and reason preserved')
    check(all(handed[k]==before_handover[k] for k in handed if k!=handover_target),'transfer changes only selected draft')
    with Browser() as receiver:
        sign_in(receiver,'analyst')
        receiver.go(entry_route)
        receiver.element(selector(6))
        check(cell_value(receiver,6)=='3.2','receiving analyst sees exact original value')
        receiver.click("//td[.//input[@aria-label='QENT-6 / QENTRY']]//summary[contains(.,'Analyst handover history')]", 'xpath')
        receiver.expect_text(handover_reason)
        receiver.expect_text('Synthetic Entry Colleague')
        receiver.fill(selector(6),'3.4')
        receiver.fill('textarea[id="saved-draft-change-reason"]','Synthetic receiving analyst correction')
        receiver.button('Save All')
        wait_for(lambda: rows()[handover_target]['entered_value']=='3.4','receiving analyst correction persisted')
    corrected = rows()
    check(corrected[handover_target]['draft_handover_history']==history and corrected[handover_target]['entered_by']==actors['analyst']
          and corrected[handover_target]['draft_edit_reason']=='Synthetic receiving analyst correction','corrected draft preserves handover and actual correcting identity')
    check(all(corrected[k]==handed[k] for k in corrected if k!=handover_target),'correction changes only selected draft')
    print('RES-14: actual supervisor-authorized handover, original and receiving identities, exact unchanged source measurement and receiving analyst reasoned correction verified.',flush=True)



def verify_department_work(sql, sign_in, actors, status):
    """RES-22/23: actual department-specific work orders and commencement."""
    project = 'f3504400-0000-4000-8000-000000000001'
    dept_a = 'f3504000-0000-4000-8000-000000000002'
    # Create the actual custom department and its analytical parameter through
    # the authenticated admin UI, then use those exact persisted IDs downstream.
    with Browser() as admin:
        sign_in(admin, 'admin')
        admin.go(ORIGIN + '/config/departments')
        admin.expect_text('Department Management')
        admin.button('Add Department')
        admin.fill('input[placeholder="e.g. Wet Chemistry"]', 'Scale Instrumentation')
        admin.fill('input[placeholder="e.g. Heavy Metals, Hydrocarbons, Organics"]', 'Physico-Chemical')
        admin.button('Create')
        admin.expect_text('Scale Instrumentation')
        dept_b = sql("SELECT id FROM public.departments WHERE organization_id=:'lab'::uuid AND slug='scale-instrumentation' AND is_active;")
        check(bool(re.fullmatch(r'[0-9a-f-]{36}', dept_b)), 'actual custom department persisted')
        admin.go(ORIGIN + '/config/parameters')
        admin.expect_text('Parameter Library')
        admin.button('Add Parameter')
        admin.expect_text('Add New Parameter')
        for name, value in [('name','Synthetic instrumental assignment'),('abbreviation','WOB'),('analyte_group','Physico-Chemical')]:
            admin.fill('[role=dialog] input[name="'+name+'"]', value)
        for name, value in [('department_id',dept_b),('configs.0.matrix','surface_water'),
                            ('configs.0.method_id','f3504000-0000-4000-8000-000000000005')]:
            wait_for(lambda: admin.command('POST','/execute/sync',{'args':['[role=dialog] select[name="'+name+'"]',value], 'script':
                "const [s,v]=arguments,e=document.querySelector(s);if(!e||e.disabled||!Array.from(e.options).some(o=>o.value===v&&!o.disabled))return false;Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype,'value').set.call(e,v);e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));return e.value===v;"}), 'exact native configuration selection '+name)
        for name, value in [('canonical_unit','mg/L'),('mdl','0.1'),('loq','0.5')]:
            admin.fill('[role=dialog] input[name="configs.0.'+name+'"]',value)
        admin.button('Create Parameter & Matrices')
        wait_for(lambda: admin.command('POST','/execute/sync',{'args':[], 'script':
            "return !document.querySelector('[role=dialog]');"}), 'custom parameter creation completed')
        admin.fill('input[aria-label="Search parameters"]','Synthetic instrumental assignment')
        admin.expect_text('Synthetic instrumental assignment')
        admin.expect_text('Scale Instrumentation')
    config_b = sql("""
SELECT c.id FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE c.organization_id=:'lab'::uuid AND p.department_id=:'dept_b'::uuid AND p.name='Synthetic instrumental assignment'
 AND p.abbreviation='WOB' AND p.lab_section='wet_chemistry' AND c.matrix='surface_water'
 AND c.method_id='f3504000-0000-4000-8000-000000000005' AND c.canonical_unit='mg/L' AND c.mdl=0.1 AND c.loq=0.5;
""", dept_b=dept_b)
    check(bool(re.fullmatch(r'[0-9a-f-]{36}', config_b)), 'exact UI-created custom department parameter and method/limits persisted')
    sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'work_project','CI-WORK-DEPTS','CI Department Work Project','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id)
 SELECT :'work_project',v,'surface_water',current_date,:'lab' FROM unnest(ARRAY['WORK-A','WORK-B','WORK-AB','WORK-NONE']) v;
INSERT INTO public.results(sample_id,parameter_config_id,organization_id,entered_by,status)
 SELECT s.id,c.id,s.organization_id,:'admin','draft'
 FROM public.samples s JOIN public.parameter_configs c ON c.organization_id=s.organization_id AND c.matrix=s.matrix
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE s.project_id=:'work_project'::uuid AND (
   (s.sample_id IN ('WORK-A','WORK-AB') AND p.abbreviation='SP1' AND p.department_id=:'dept_a'::uuid)
   OR (s.sample_id IN ('WORK-B','WORK-AB') AND p.abbreviation='WOB' AND p.department_id=:'dept_b'::uuid));
COMMIT;
""", work_project=project, dept_a=dept_a, dept_b=dept_b, admin=actors['admin'])

    def samples():
        return json.loads(sql("""
SELECT jsonb_object_agg(sample_id,to_jsonb(s)) FROM public.samples s
 WHERE project_id=:'work_project'::uuid AND organization_id=:'lab'::uuid;
""", work_project=project))

    def results():
        return json.loads(sql("""
SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM public.results r
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 WHERE s.project_id=:'work_project'::uuid AND s.organization_id=:'lab'::uuid;
""", work_project=project))

    original = samples()
    evidence = results()
    check(set(original) == {'WORK-A','WORK-B','WORK-AB','WORK-NONE'} and len(evidence) == 4,
          'four independent synthetic assignments across two departments')
    check(all(s['status'] == 'received' and s['department_analysis_starts'] == {} for s in original.values()),
          'no prior commencement')

    def route(browser, slug):
        browser.go(ORIGIN + '/results/' + slug + '?project=' + project)
        browser.expect_text('Results Entry')
        browser.expect_text('CI Department Work Project')

    def table_rows(browser, label):
        return browser.command('POST', '/execute/sync', {'args': [label], 'script':
            'return Array.from(document.querySelectorAll("table")).filter(t=>t.getAttribute("aria-label")===arguments[0]).flatMap(t=>Array.from(t.querySelectorAll("tbody tr")).map(r=>Array.from(r.cells).map(c=>c.innerText)));'})

    def work_order(browser, expected, parameter):
        browser.button('Work Order')
        browser.expect_text('2 samples · 2 assigned tests')
        data = table_rows(browser, 'Department work order assignments')
        check(len(data) == 2 and {row[0].splitlines()[0] for row in data} == expected
              and all(parameter in row[2] and 'CI-SCALE-M' in row[3] and 'mg/L' in row[3] for row in data),
              'complete department-only work order assignments, method and unit')
        # Exercise the actual print-document path with a disposable in-page
        # document and a stub printer: no OS print dialog or physical printing.
        browser.command('POST', '/execute/sync', {'args': [], 'script': """
            window.__ciPrintEvidence = null;
            window.__ciOriginalOpen = window.open;
            const frame = document.createElement('iframe');
            frame.hidden = true;
            document.body.appendChild(frame);
            window.__ciPrintFrame = frame;
            window.open = () => {
              const doc = frame.contentDocument;
              return {document:doc, opener:null, closed:false, focus(){},
                print(){window.__ciPrintEvidence = Array.from(doc.querySelectorAll('tbody tr')).map(r=>Array.from(r.cells).map(c=>c.textContent));},
                close(){this.closed=true;}};
            };
        """})
        try:
            browser.button('Print')
            captured = wait_for(lambda: browser.command('POST', '/execute/sync',
                {'args': [], 'script': 'return window.__ciPrintEvidence;'}), 'department print document produced')
            check(len(captured) == 2 and {row[0] for row in captured} == {x + '—' for x in expected}
                  and all(parameter in row[2] and 'CI-SCALE-M' in row[3] for row in captured),
                  'printed document contains only the intended assignments')
        finally:
            browser.command('POST', '/execute/sync', {'args': [], 'script':
                'window.open=window.__ciOriginalOpen;window.__ciPrintFrame?.remove();delete window.__ciPrintFrame;delete window.__ciOriginalOpen;delete window.__ciPrintEvidence;'})
        browser.click("//div[@role='dialog']//button[normalize-space(.)='Close']", 'xpath')

    def start(browser, expected):
        browser.button('Start Analysis')
        browser.expect_text('2 eligible sample(s) in this department.')
        data = table_rows(browser, 'Department analysis commencement')
        check(len(data) == 2 and {row[0] for row in data} == expected and all('Ready to start' in row[1] for row in data),
              'exact department-specific eligible sample set')
        browser.button('Start 2 Sample(s)')
        browser.expect_text('Start recorded')
        wait_for(lambda: all('Start recorded' in row[1] and row[2] != '—'
                            for row in table_rows(browser, 'Department analysis commencement'))
                 and len(table_rows(browser, 'Department analysis commencement')) == 2,
                 'recorded commencement and visible dates')

    with Browser() as analyst:
        sign_in(analyst, 'analyst')
        route(analyst, 'scale-chemistry')
        check(not analyst.command('POST', '/execute/sync', {'args': [], 'script':
              "return [...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Start Analysis');"}),
              'analyst-only has no supervisor commencement action')
        work_order(analyst, {'WORK-A','WORK-AB'}, 'SP1')
    check(samples() == original and results() == evidence, 'work order does not mutate sample or result evidence')

    with Browser() as supervisor:
        sign_in(supervisor, 'supervisor')
        route(supervisor, 'scale-chemistry')
        start(supervisor, {'WORK-A','WORK-AB'})
    first = samples()
    for key in ('WORK-A','WORK-AB'):
        doc = first[key]['department_analysis_starts']
        check(set(doc) == {dept_a} and doc[dept_a]['started_by'] == actors['supervisor']
              and bool(doc[dept_a]['started_at']) and first[key]['status'] == 'in_progress',
              'A commencement exact actor, time and sample status')
    check(first['WORK-B'] == original['WORK-B'] and first['WORK-NONE'] == original['WORK-NONE'],
          'B-only and unassigned samples unaffected by A')
    check(results() == evidence, 'commencement does not change analytical evidence')

    with Browser() as admin:
        sign_in(admin, 'admin')
        route(admin, 'scale-instrumentation')
        work_order(admin, {'WORK-B','WORK-AB'}, 'WOB')
        start(admin, {'WORK-B','WORK-AB'})
    second = samples()
    check(second['WORK-A'] == first['WORK-A'] and second['WORK-NONE'] == original['WORK-NONE'],
          'B commencement leaves A-only and unassigned samples untouched')
    for key in ('WORK-B','WORK-AB'):
        doc = second[key]['department_analysis_starts']
        check(set(doc) == ({dept_a,dept_b} if key == 'WORK-AB' else {dept_b})
              and doc[dept_b]['started_by'] == actors['admin'] and bool(doc[dept_b]['started_at'])
              and second[key]['status'] == 'in_progress', 'B commencement independent actor and date')
    check(second['WORK-AB']['department_analysis_starts'][dept_a] == first['WORK-AB']['department_analysis_starts'][dept_a]
          and results() == evidence, 'shared sample preserves A start and all analytical records')
    print('RES-22/23: actual department work order and generated print document, role-specific start action, exact independent commencement dates and preserved analytical evidence verified.', flush=True)

    import http.client
    endpoint = urlsplit(status['API_URL'])
    check(endpoint.scheme == 'http' and endpoint.hostname in ('127.0.0.1', 'localhost')
          and endpoint.port and not endpoint.username and not endpoint.password
          and not endpoint.path.strip('/'), 'local department API only')

    def request(path, payload, jwt=None):
        headers = {'apikey': status.get('ANON_KEY') or status['PUBLISHABLE_KEY'], 'Content-Type': 'application/json'}
        if jwt:
            headers['Authorization'] = 'Bearer ' + jwt
        conn = http.client.HTTPConnection(endpoint.hostname, endpoint.port, timeout=20)
        try:
            conn.request('POST', path, json.dumps(payload), headers)
            response = conn.getresponse()
            return response.status, json.loads(response.read())
        finally:
            conn.close()

    # Give the custom analyst a different legacy role from the parameter
    # to prove authorization uses the explicit department ID.
    credentials = {'email':'ci-scale-custom-analyst@lablogic.test','password':PASSWORD}
    code, account = request('/auth/v1/signup', credentials)
    custom_actor = (account.get('user') or account).get('id')
    check(code == 200 and isinstance(custom_actor,str) and bool(re.fullmatch(r'[0-9a-f-]{36}', custom_actor))
          and custom_actor not in actors.values(), 'independent custom department analyst')
    sql("""BEGIN;
UPDATE public.profiles SET organization_id=:'lab',full_name='Synthetic Custom Department Analyst',has_completed_tour=true
 WHERE id=:'actor'::uuid AND organization_id IS NULL;
INSERT INTO public.user_roles(user_id,role,department_id,organization_id)
 SELECT id,'instrumentation_analyst',:'dept_b',organization_id FROM public.profiles
 WHERE id=:'actor'::uuid AND organization_id=:'lab'::uuid;
COMMIT;""", actor=custom_actor, dept_b=dept_b)
    check(sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'actor'::uuid AND department_id=:'dept_b'::uuid;", actor=custom_actor, dept_b=dept_b)=='1',
          'exact custom department assignment')
    # Use the real authenticated RPC, not service-role impersonation.
    code, auth = request('/auth/v1/token?grant_type=password', credentials)
    check(code == 200 and auth.get('access_token') and auth['user']['id']==custom_actor, 'custom analyst sign-in')
    forbidden = next(r for r in evidence if r['parameter_config_id'] != config_b)
    response_code, response_body = request('/rest/v1/rpc/save_draft_results_for_actor', {
        '_expected_actor':custom_actor,'_expected_lab':LAB,'_project_id':project,
        '_updates':[{'id':forbidden['id'],'expectedUpdatedAt':forbidden['updated_at'], 'patch':{
            'entered_value':'9.1','canonical_value':9.1,'entered_unit':'mg/L','canonical_unit':'mg/L','qualifier':None,'is_below_mdl':False}}]}, auth['access_token'])
    check(response_code in (400,403,409) and isinstance(response_body,dict) and response_body.get('code')
          and results()==evidence, 'foreign department write refused with all evidence unchanged')
    with Browser() as custom:
        sign_in(custom, 'custom-analyst')
        custom.go(ORIGIN + '/results/scale-chemistry?project=' + project)
        custom.expect_text('Department access restricted')
        check(custom.command('POST','/execute/sync',{'args':[],'script':
              "return !document.querySelector('input[aria-label=\"WORK-A / SP1\"]');"}), 'foreign entry control absent')
        route(custom, 'scale-instrumentation')
        custom.fill('input[aria-label="WORK-B / WOB"]','3.4')
        custom.fill('input[aria-label="WORK-AB / WOB"]','4.5')
        custom.button('Save All')
        wait_for(lambda: sum(r['entered_by']==custom_actor and r['canonical_value'] in (3.4,4.5) for r in results())==2,
                 'custom department analyst exact entry')
        custom.expect_text('All changes saved')
        custom.click("//button[starts-with(normalize-space(.),'Submit for Review')]", 'xpath')
        custom.expect_text('2 of your own saved result(s)')
        custom.click("//*[@role='alertdialog']//button[normalize-space(.)='Submit for Review']", 'xpath')
        wait_for(lambda: sum(r['entered_by']==custom_actor and r['status']=='pending_review' for r in results())==2,
                 'custom department submission')
        custom.click("//summary[normalize-space(.)='Sample status and visible approval progress']", 'xpath')
        custom.expect_text('By visible department:')
        check(custom.command('POST','/execute/sync',{'args':[],'script':
              "return [...document.querySelectorAll('details[open]')].some(d=>d.innerText.includes('By visible department:')&&d.innerText.includes('Scale Instrumentation')&&d.querySelector('[role=progressbar]')&&!d.innerText.includes('Scale Chemistry'));"}),
              'custom department progress visible without foreign department breakdown')
    current = {r['id']:r for r in results()}
    check(all(current[r['id']]==r for r in evidence if r['parameter_config_id']!=config_b),
          'custom department workflow preserved foreign analytical records')
    with Browser() as admin:
        sign_in(admin, 'admin')
        admin.go(ORIGIN+'/')
        admin.click("//summary[.//span[normalize-space(.)=\"Activity and today's summary\"]]", 'xpath')
        admin.expect_text('Lab Activity, Last 7 Days')
        wait_for(lambda: admin.command('POST','/execute/sync',{'args':[],'script':
            "return [...document.querySelectorAll('.recharts-legend-item-text')].some(e=>e.textContent==='Scale Instrumentation');"}), 'custom department activity chart series')
    print('ROLE-03/04 CFG-03: independent custom department entry, direct foreign route and API refusal, selective submission, scoped progress and chart series verified.', flush=True)


def verify_qc_evidence(sql, sign_in, actors):
    """SMP-09/RES-24: real independent QC pairing, evidence and source invalidation."""
    project = 'f3504401-0000-4000-8000-000000000001'
    title = 'CI Browser QC Project'
    native = 'f3504401-0000-4000-8000-000000000002'
    duplicate = 'f3504401-0000-4000-8000-000000000003'
    spike = 'f3504401-0000-4000-8000-000000000004'
    blank = 'f3504401-0000-4000-8000-000000000005'
    reason = 'Synthetic documented QC pairing'
    sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'qc_project','CI-BROWSER-QC',:'qc_title','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id,sample_type)
 VALUES(:'native',:'qc_project','BQC-NATIVE','surface_water',current_date,:'lab','grab'),
 (:'duplicate',:'qc_project','BQC-DUP','surface_water',current_date,:'lab','DUP'),
 (:'spike',:'qc_project','BQC-MS','surface_water',current_date,:'lab','MS'),
 (:'blank',:'qc_project','BQC-FB','surface_water',current_date,:'lab','FB');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type)
 VALUES('f3504401-0000-4000-8000-000000000006','Synthetic QC analyte','BQC','wet_chemistry','Physico-Chemical',
 'f3504000-0000-4000-8000-000000000002',:'lab','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,qc_spike_min_recovery,qc_spike_max_recovery,qc_limit_reference,organization_id)
 VALUES('f3504401-0000-4000-8000-000000000007','f3504401-0000-4000-8000-000000000006','surface_water',
 'f3504000-0000-4000-8000-000000000005','mg/L',0.1,0.2,2,90,110,'Synthetic browser QC SOP',:'lab');
INSERT INTO public.results(sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl,batch_id)
 SELECT s.id,'f3504401-0000-4000-8000-000000000007',:'analyst',:'lab','draft',v.amount::text,v.amount,'mg/L','mg/L',false,'BQC-BATCH'
 FROM public.samples s JOIN (VALUES ('BQC-NATIVE',40::numeric),('BQC-DUP',44::numeric),('BQC-MS',50::numeric),('BQC-FB',0.7::numeric)) v(code,amount)
 ON s.sample_id=v.code WHERE s.project_id=:'qc_project'::uuid AND s.organization_id=:'lab'::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'analyst','role','authenticated')::text,true);
UPDATE public.results SET status='pending_review' WHERE sample_id IN (:'native',:'duplicate',:'spike',:'blank');
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'supervisor','role','authenticated')::text,true);
UPDATE public.results SET status='reviewed' WHERE sample_id IN (:'native',:'duplicate',:'spike',:'blank');
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'qa','role','authenticated')::text,true);
UPDATE public.results SET status='approved' WHERE sample_id IN (:'native',:'duplicate',:'spike',:'blank');
COMMIT;
""", qc_project=project, qc_title=title, native=native, duplicate=duplicate, spike=spike, blank=blank, **actors)

    def sample_rows():
        return json.loads(sql("SELECT jsonb_object_agg(sample_id,to_jsonb(s)) FROM public.samples s WHERE project_id=:'qc_project'::uuid AND organization_id=:'lab'::uuid;", qc_project=project))

    def snapshots():
        return json.loads(sql("""SELECT jsonb_agg(to_jsonb(a) ORDER BY a.result_id,a.approved_at)
 FROM public.result_approval_snapshots a JOIN public.results r ON r.id=a.result_id AND r.organization_id=a.organization_id
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 WHERE s.project_id=:'qc_project'::uuid AND s.organization_id=:'lab'::uuid;""", qc_project=project))

    def page(browser):
        browser.go(ORIGIN + '/samples?project=' + project)
        browser.expect_text('BQC-NATIVE')
        browser.expect_text('BQC-DUP')
        browser.expect_text('BQC-MS')
        browser.expect_text('BQC-FB')

    def row_action(browser, sample_id, label):
        browser.click("//tr[.//button[normalize-space(.)='" + sample_id + "']]//button[normalize-space(.)='" + label + "']", 'xpath')

    history = snapshots()
    check(len(history) == 4, 'all QC evidence independently approved')
    initial = sample_rows()
    check({k: v['sample_type'] for k,v in initial.items()} == {'BQC-NATIVE':'grab','BQC-DUP':'DUP','BQC-MS':'MS','BQC-FB':'FB'}, 'exact QC classifications')

    with Browser() as admin:
        sign_in(admin, 'admin')
        page(admin)
        for code, sample_id in [('BQC-DUP',duplicate),('BQC-MS',spike)]:
            row_action(admin, code, 'Unpaired QC sample')
            admin.expect_text('QC relationship — ' + code)
            admin.click('button[aria-label="Native sample"]')
            admin.click("//*[@role='option' and contains(normalize-space(.),'BQC-NATIVE')]", 'xpath')
            admin.fill('#qc-reason-' + sample_id, reason)
            admin.button('Record relationship')
            wait_for(lambda: sample_rows()[code]['qc_parent_sample_id'] == native, 'pair persisted')
            wait_for(lambda: admin.command('POST','/execute/sync',{'args':[],'script':"return document.querySelector('[role=dialog]')===null;"}), 'pair dialog closes')
            page(admin)
        saved = sample_rows()
        for code in ('BQC-DUP','BQC-MS'):
            check(saved[code]['qc_paired_by'] == actors['admin'] and saved[code]['qc_pair_reason'] == reason and bool(saved[code]['qc_paired_at']), 'pair actor, reason and time')

    with Browser() as qa:
        sign_in(qa, 'qa')
        page(qa)
        row_action(qa, 'BQC-DUP', 'QC pair details')
        qa.expect_text('9.5238')
        qa.expect_text('Not assessed: approved acceptance limit not configured')
        check('Record relationship' not in qa.text(), 'QA-only cannot change pairing')
        qa.click("//div[@role='dialog']//button[normalize-space(.)='Close']", 'xpath')
        row_action(qa, 'BQC-MS', 'QC pair details')
        qa.expect_text('Native: 40 mg/L; spike: 50 mg/L; batch: BQC-BATCH')
        qa.expect_text('Approved range: 90–110%')
        qa.expect_text('No recorded assessment for these exact approval revisions')
        qa.fill('input[placeholder="Enter documented concentration"]', '0')
        qa.expect_text('Enter a supported positive numerical concentration')
        qa.fill('input[placeholder="Enter documented concentration"]', '10')
        qa.fill('input[placeholder="Record preparation evidence"]', 'Synthetic prepared spike dose')
        qa.button('Record QA assessment')
        qa.expect_text('Recorded dose: 10 mg/L')
        qa.expect_text('— pass')
        qa.click("//div[@role='dialog']//button[normalize-space(.)='Close']", 'xpath')
        page(qa)
        row_action(qa, 'BQC-MS', 'QC pair details')
        qa.expect_text('Recorded dose: 10 mg/L')
        qa.fill('input[placeholder="Enter documented concentration"]', '8')
        qa.fill('input[placeholder="Record preparation evidence"]', 'Synthetic corrected preparation record')
        qa.button('Record QA assessment')
        qa.expect_text('Recorded dose: 8 mg/L')
        qa.expect_text('— fail')
        qa.click("//div[@role='dialog']//button[normalize-space(.)='Close']", 'xpath')
        row_action(qa, 'BQC-FB', 'Blank evidence')
        qa.expect_text('0.7')
        qa.expect_text('Not assessed: approved blank limit not configured')
        qa.click("//div[@role='dialog']//button[normalize-space(.)='Close']", 'xpath')
        # A controlled correction invalidates the old native evidence. A fresh
        # browser check must not treat the previous approval as current.
        sql("""BEGIN; SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'qa','role','authenticated')::text,true);
SELECT public.reopen_approval_for_actor(:'qa',:'lab',:'qc_project',r.id,r.updated_at,r.approved_at,'Synthetic QC source correction')
 FROM public.results r WHERE r.sample_id=:'native'::uuid AND r.organization_id=:'lab'::uuid;
COMMIT;""", qa=actors['qa'], qc_project=project, native=native)
        page(qa)
        row_action(qa, 'BQC-DUP', 'QC pair details')
        qa.expect_text('Synthetic QC analyte')
        check('9.5238' not in qa.text(), 'superseded RPD is not displayed')
        qa.click("//div[@role='dialog']//button[normalize-space(.)='Close']", 'xpath')
        row_action(qa, 'BQC-MS', 'QC pair details')
        qa.expect_text('Synthetic QC analyte')
        check('Final added concentration' not in qa.text() and 'Recorded dose:' not in qa.text(), 'superseded spike evidence cannot be reused')
    check(snapshots() == history, 'QC views and correction retain immutable approval history')
    print('SMP-09/RES-24: independent QC classifications, browser pairing, QA-only RPD, blank evidence with no inferred limits, persisted spike pass/fail, source invalidation and immutable approval history verified.', flush=True)


def verify_project_register(sql, sign_in, actors):
    """PRJ-01/02/03/05/06/07/09: real admin project and client workflow."""
    company = 'CI Browser Commercial Client'
    full_code, quick_code = 'CI-BROWSER-FULL', 'CI-BROWSER-QUICK'
    full_title, quick_title = 'CI Commercial Full Project', 'CI Commercial Quick Project'
    qc_code, qc_project = 'CI-BROWSER-QC', 'f3504401-0000-4000-8000-000000000001'

    def clients():
        return json.loads(sql("""SELECT coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.contact_name),'[]'::jsonb)
 FROM public.clients c WHERE c.organization_id=:'lab'::uuid AND c.name=:'company';""", company=company))

    def projects():
        return json.loads(sql("""SELECT coalesce(jsonb_object_agg(code,to_jsonb(p)),'{}'::jsonb)
 FROM public.projects p WHERE p.organization_id=:'lab'::uuid AND p.code IN (:'full',:'quick');""",
                               full=full_code, quick=quick_code))

    check(not clients() and not projects(), 'fresh commercial fixtures')
    with Browser() as admin:
        sign_in(admin, 'admin')
        def settled():
            return admin.command('POST','/execute/sync',{'args':[],'script':
                "return !document.querySelector('[role=dialog],[role=alertdialog]') && getComputedStyle(document.body).pointerEvents !== 'none';"})
        def click(selector, using='css selector'):
            wait_for(lambda: admin._click(admin.element(selector,using)), 'fresh commercial click ' + selector)
        def fill_field(name, value):
            admin.fill('input[name="' + name + '"]', value)
        def set_date(name, value):
            selector = 'input[type=date][name="' + name + '"]'
            admin.element(selector)
            check(admin.command('POST','/execute/sync',{'args':[selector,value],'script':
                "const e=document.querySelector(arguments[0]); Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,arguments[1]); e.dispatchEvent(new Event('input',{bubbles:true})); e.dispatchEvent(new Event('change',{bubbles:true})); return e.value===arguments[1];"}),
                'date entered in real form: ' + name)
        def add_client(contact, email, expected_count):
            click('button[aria-label="Add new client"]')
            admin.expect_text('Add New Client')
            fill_field('name', company)
            fill_field('contact_name', contact)
            fill_field('email', email)
            fill_field('phone', '+1 555 0100')
            fill_field('address', 'Synthetic test address')
            if expected_count == 2:
                admin.expect_text('A client with this company name already exists.')
            admin.button('Add Client')
            wait_for(lambda: len(clients()) == expected_count, 'client saved')
            wait_for(settled, 'client dialog closed')
        admin.go(ORIGIN + '/projects/new')
        admin.expect_text('Quick Project Setup')
        admin.expect_text('Create a project with minimal information. You can add more details later.')
        add_client('Alpha Synthetic', 'alpha@lablogic.test', 1)
        add_client('Beta Synthetic', 'beta@lablogic.test', 2)
        saved_clients = clients()
        check(len({row['id'] for row in saved_clients}) == 2 and all(
            row['created_by'] == actors['admin'] and row['phone'] == '+1 555 0100'
            and row['address'] == 'Synthetic test address' for row in saved_clients)
            and [row['email'] for row in saved_clients] == ['alpha@lablogic.test','beta@lablogic.test'],
            'both complete client records retained under the same name')
        click("//*[@role='tab' and contains(normalize-space(.),'Full Details')]", 'xpath')
        admin.expect_text('Chain of Custody Information')
        fill_field('code', full_code)
        fill_field('title', full_title)
        fill_field('location', 'Synthetic facility')
        set_date('sample_collection_date','2020-01-02')
        set_date('sample_receipt_date','2020-01-01')
        admin.button('Create Project')
        admin.expect_text('Receipt date cannot be earlier than collection date.')
        check(not projects(), 'invalid chronology creates no project')
        set_date('sample_receipt_date','2020-01-03')
        fill_field('sampler_name','Synthetic sampler')
        fill_field('sampler_company','Synthetic field team')
        fill_field('relinquished_by','Synthetic courier')
        fill_field('received_by','Synthetic receiver')
        admin.fill('textarea[name="special_instructions"]','Synthetic handling instruction')
        admin.fill('textarea[name="receipt_discrepancies"]','Synthetic receipt note')
        admin.fill('textarea[name="notes"]','Synthetic project note')
        click("//button[@role='combobox' and contains(normalize-space(.),'Select TAT')]",'xpath')
        click("//*[@role='option' and normalize-space(.)='24 Hours']", 'xpath')
        admin.button('Create Project')
        wait_for(lambda: full_code in projects(), 'full project saved')
        full = projects()[full_code]
        wait_for(lambda: admin.path() == '/projects/' + full['id'], 'full project opened')
        check(full['client_id'] == saved_clients[1]['id'] and full['created_by'] == actors['admin']
              and full['sample_collection_date']=='2020-01-02' and full['sample_receipt_date']=='2020-01-03'
              and full['tat']=='24h' and full['title']==full_title and full['location']=='Synthetic facility'
              and full['sampler_name']=='Synthetic sampler' and full['sampler_company']=='Synthetic field team'
              and full['relinquished_by']=='Synthetic courier' and full['received_by']=='Synthetic receiver'
              and full['special_instructions']=='Synthetic handling instruction'
              and full['receipt_discrepancies']=='Synthetic receipt note' and full['notes']=='Synthetic project note',
              'exact client, chronology, COC metadata and turnaround persisted')

        admin.go(ORIGIN + '/projects/new')
        admin.expect_text('Quick Project Setup')
        fill_field('code',full_code)
        fill_field('title',quick_title)
        click("//button[@role='combobox' and contains(normalize-space(.),'Select client')]",'xpath')
        # Use the existing scale fixture client, identified by its unique name.
        scale_client = sql("SELECT name FROM public.clients WHERE id='f3504000-0000-4000-8000-000000000003' AND organization_id=:'lab'::uuid;")
        check(bool(scale_client) and "'" not in scale_client,'known synthetic client label')
        click("//*[@role='option' and normalize-space(.)='" + scale_client + "']", 'xpath')
        admin.button('Create Project')
        admin.expect_text('That project code is unavailable.')
        check(projects()=={full_code:full},'duplicate code creates no replacement')
        fill_field('code',quick_code)
        admin.button('Create Project')
        wait_for(lambda: quick_code in projects(),'corrected explicit code saved')
        quick=projects()[quick_code]
        wait_for(lambda:admin.path()=='/projects/'+quick['id'],'quick project opened')
        check(quick['id']!=full['id'] and quick['title']==quick_title and quick['client_id']=='f3504000-0000-4000-8000-000000000003'
              and quick['created_by']==actors['admin'],'second distinct project')

        admin.go(ORIGIN+'/projects')
        admin.expect_text(full_title)
        row = "//tr[.//a[normalize-space(.)='" + full_title + "']]"
        check('Overdue (calendar estimate)' in admin.command('GET','/element/'+admin.element(row,'xpath')+'/text'),
              'elapsed turnaround visible in correct project row')
        click('a[aria-label="Open project '+full_code+'"]')
        wait_for(lambda:admin.path()=='/projects/'+full['id'],'open action navigates to exact project')
        admin.go(ORIGIN+'/projects')
        click('button[aria-label="Quick view '+qc_code+'"]')
        admin.expect_text('CI Browser QC Project')
        click("//div[@role='dialog']//a[normalize-space(.)='View samples']", 'xpath')
        wait_for(lambda:admin.path()=='/samples','quick view sample action navigates')
        admin.expect_text('BQC-NATIVE')
        wait_for(lambda: admin.command('POST','/execute/sync',{'args':[qc_project],'script':
            "return new URLSearchParams(location.search).get('project')===arguments[0] && document.querySelector('[aria-label=\"Sample status in selected projects\"] button:first-child strong')?.textContent==='4' && document.querySelectorAll('tbody tr').length===4;"}),
            'project filter limits both table and metric')
        check(admin.command('POST','/execute/sync',{'args':[],'script':
            "return [...document.querySelectorAll('tbody tr button.workspace-identity')].map(b=>b.textContent.trim()).sort();"})
              == ['BQC-DUP','BQC-FB','BQC-MS','BQC-NATIVE'],'exact selected project samples')

        admin.go(ORIGIN+'/projects')
        click('button[aria-label="Delete project '+qc_code+'"]')
        admin.expect_text('This project has associated samples and cannot be deleted.')
        check(admin.command('POST','/execute/sync',{'args':[],'script':
            "return [...document.querySelectorAll('[role=alertdialog] button')].some(b=>b.textContent.trim()==='Delete'&&b.disabled);"}),
            'delete disabled for nonempty project')
        admin.button('Cancel')
        wait_for(settled,'nonempty delete dialog closed')
        check(sql("SELECT count(*) FROM public.samples WHERE project_id=:'qc_project'::uuid AND organization_id=:'lab'::uuid;",qc_project=qc_project)=='4',
              'nonempty project preserved')
        click('button[aria-label="Delete project '+quick_code+'"]')
        admin.expect_text('Permanently delete empty project')
        admin.button('Delete')
        wait_for(lambda:quick_code not in projects(),'confirmed empty project deleted')
        check(projects()=={full_code:full},'unrelated full project unchanged')

        # Real browser leaves the reference blank; the database allocates it.
        admin.go(ORIGIN+'/projects/new')
        admin.expect_text('Quick Project Setup')
        auto_title = 'CI Browser Automatic Project'
        fill_field('title', auto_title)
        click("//button[@role='combobox' and contains(normalize-space(.),'Select client')]",'xpath')
        click("//*[@role='option' and normalize-space(.)='" + scale_client + "']", 'xpath')
        admin.button('Create Project')

        def automatic_project():
            return json.loads(sql("""SELECT coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb)
 FROM public.projects p WHERE p.organization_id=:'lab'::uuid AND p.title=:'title';""", title=auto_title))
        wait_for(lambda: len(automatic_project())==1,'automatic project saved')
        automatic = automatic_project()[0]
        wait_for(lambda: admin.path()=='/projects/'+automatic['id'],'automatically numbered project opened')
        year = sql("SELECT extract(year FROM (statement_timestamp() AT TIME ZONE 'UTC'))::integer;")
        prefix = 'PRJ-'+year+'-'
        check(automatic['code'].startswith(prefix) and len(automatic['code'][len(prefix):])>=4
              and automatic['code'][len(prefix):].isdigit() and automatic['created_by']==actors['admin'],
              'automatic reference allocated in actual authenticated browser')
        check(projects()=={full_code:full},'automatic creation preserves previous manual reference')

    print('PRJ-01/02/03/05/06/07/09: actual browser client creation and duplicate warning, full/quick projects, invalid dates and duplicate code refused, overdue flag, exact action routes and sample counts, nonempty deletion refusal and empty deletion verified.',flush=True)


def verify_unused_test_removal(sql, sign_in, actors):
    """SMP-06: real admin removal, measured evidence and final assignment retained."""
    project = 'f3504500-0000-4000-8000-000000000001'
    sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'rem_project','CI-REMOVE-TEST','CI Browser Assignment Removal','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type)
 VALUES('f3504500-0000-4000-8000-000000000002','Synthetic unused test','REM1','wet_chemistry','Physico-Chemical',
 'f3504000-0000-4000-8000-000000000002',:'lab','numeric'),
 ('f3504500-0000-4000-8000-000000000003','Synthetic measured test','REM2','wet_chemistry','Physico-Chemical',
 'f3504000-0000-4000-8000-000000000002',:'lab','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id)
 VALUES('f3504500-0000-4000-8000-000000000004','f3504500-0000-4000-8000-000000000002','surface_water',
 'f3504000-0000-4000-8000-000000000005','mg/L',0.1,0.5,3,:'lab'),
 ('f3504500-0000-4000-8000-000000000005','f3504500-0000-4000-8000-000000000003','surface_water',
 'f3504000-0000-4000-8000-000000000005','mg/L',0.1,0.5,3,:'lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES('f3504500-0000-4000-8000-000000000006',:'rem_project','REM-S1','surface_water',current_date,:'lab'),
 ('f3504500-0000-4000-8000-000000000007',:'rem_project','REM-S2','surface_water',current_date,:'lab');
INSERT INTO public.results(id,sample_id,parameter_config_id,organization_id,status,entered_by,entered_value,canonical_value,entered_unit,canonical_unit,entered_at,is_below_mdl)
 VALUES('f3504500-0000-4000-8000-000000000008','f3504500-0000-4000-8000-000000000006','f3504500-0000-4000-8000-000000000004',:'lab','draft',NULL,NULL,NULL,NULL,NULL,NULL,false),
 ('f3504500-0000-4000-8000-000000000009','f3504500-0000-4000-8000-000000000006','f3504500-0000-4000-8000-000000000005',:'lab','draft',:'analyst','3.2',3.2,'mg/L','mg/L',now(),false),
 ('f3504500-0000-4000-8000-000000000010','f3504500-0000-4000-8000-000000000007','f3504500-0000-4000-8000-000000000004',:'lab','draft',NULL,NULL,NULL,NULL,NULL,NULL,false);
COMMIT;
""", rem_project=project, analyst=actors['analyst'])

    def rows():
        return json.loads(sql("""
SELECT coalesce(jsonb_object_agg(r.id,to_jsonb(r)),'{}'::jsonb)
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 WHERE s.project_id=:'rem_project'::uuid AND r.organization_id=:'lab'::uuid;
""", rem_project=project))

    unused = 'f3504500-0000-4000-8000-000000000008'
    before = rows()
    check(len(before)==3 and before[unused]['entered_value'] is None,'unused test fixture')
    with Browser() as admin:
        sign_in(admin, 'admin')
        admin.go(ORIGIN+'/projects/'+project)
        admin.button('Remove Unused Tests')
        admin.expect_text('REM-S1 — Synthetic unused test')
        check(admin.command('POST','/execute/sync',{'args':[],'script':
            "return [...document.querySelectorAll('[role=dialog] button')].filter(b=>b.textContent.includes('Synthetic')).map(b=>b.textContent.trim());"})
            and not admin.command('POST','/execute/sync',{'args':[],'script':
            "return [...document.querySelectorAll('[role=dialog] button')].some(b=>b.textContent.includes('Synthetic measured test')||b.textContent.includes('REM-S2'));"}),
            'measured and final assignments not offered')
        admin.click("//div[@role='dialog']//button[contains(normalize-space(.),'REM-S1 — Synthetic unused test')]",'xpath')
        admin.button('Confirm removal')
        wait_for(lambda: unused not in rows(),'confirmed unused assignment deletion')
        admin.expect_text('Unused test assignment removed.')
        check(rows()=={key:value for key,value in before.items() if key!=unused},'other analytical rows unchanged')
        check(sql("SELECT count(*) FROM public.audit_logs WHERE entity_type='results' AND entity_id=:'unused'::uuid AND organization_id=:'lab'::uuid AND previous_value IS NOT NULL AND new_value IS NULL;",unused=unused)=='1','deletion audit retains original assignment')
        # Re-add the previously unused assignment using the existing native UI.
        admin.go(ORIGIN+'/projects/'+project)
        admin.button('Add Parameters')
        sample_selector = "//label[.//span[normalize-space(.)='REM-S1']]//*[@role='checkbox']"
        admin.click(sample_selector, 'xpath')
        admin.expect_text('1 of 2 samples selected')
        check(admin.command('GET','/element/'+admin.element(sample_selector,'xpath')+'/attribute/aria-checked')=='true',
              'exact sample selected before loading parameters')
        admin.button('Next: Select Parameters')
        # The scale fixture has many catalogue entries. Scroll the exact
        # target into the dialog viewport before using a native click.
        target_id = 'add-param-f3504500-0000-4000-8000-000000000004'
        try:
            wait_for(lambda: admin.command('POST','/execute/sync',{'args':[target_id],'script':
                "const target=document.getElementById(arguments[0]);if(!target)return false;target.scrollIntoView({block:'center',inline:'nearest'});return true;"}),
                'exact synthetic configuration rendered')
            selector = '[role="checkbox"][id="'+target_id+'"]'
            admin.click(selector)
            check(admin.command('GET','/element/'+admin.element(selector)+'/attribute/aria-checked')=='true',
                  'exact previously removed configuration selected')
        except (AssertionError, DriverError):
            print('SMP-06 add-parameter dialog diagnostic: '+str(admin.command('POST','/execute/sync',{'args':[target_id],'script':
                "const d=document.querySelector('[role=dialog]');const t=document.getElementById(arguments[0]);return {dialog:d?.innerText?.slice(0,1200),target:!!t,rect:t?.getBoundingClientRect().toJSON(),checkboxes:d?.querySelectorAll('[role=checkbox]').length};"})),flush=True)
            raise
        admin.button('Add 1 Parameter(s)')
        wait_for(lambda: len(rows())==3,'unused assignment can be added again')
        after_add=rows()
        added=[row for ident,row in after_add.items() if ident not in before]
        check(len(added)==1 and added[0]['sample_id']=='f3504500-0000-4000-8000-000000000006'
              and added[0]['parameter_config_id']=='f3504500-0000-4000-8000-000000000004'
              and added[0]['status']=='draft' and added[0]['entered_value'] is None
              and unused not in after_add,'new assignment distinct from audited deletion')
        check(all(after_add[ident]==row for ident,row in before.items() if ident!=unused),
              're-add preserves measured and unrelated assignment')
        # Correct the other sample's labels through the actual Samples dialog.
        sample_id='f3504500-0000-4000-8000-000000000007'
        def sample_record():
            return json.loads(sql("SELECT to_jsonb(s) FROM public.samples s WHERE id=:'sample_id'::uuid AND organization_id=:'lab'::uuid;",sample_id=sample_id))
        old_sample=sample_record()
        admin.go(ORIGIN+'/samples?project='+project)
        admin.click("//button[normalize-space(.)='REM-S2']", 'xpath')
        admin.button('Correct registration labels')
        admin.fill('#correction-field','REM-FIELD-2')
        admin.fill('#correction-station','Synthetic corrected station')
        admin.fill('#correction-depth','2 m')
        admin.button('Confirm correction')
        wait_for(lambda: sample_record()['field_id']=='REM-FIELD-2','corrected sample field label persisted')
        admin.expect_text('Sample registration corrected.')
        updated=sample_record()
        check(updated['location']=='Synthetic corrected station' and updated['depth']=='2 m'
              and updated['updated_at']!=old_sample['updated_at']
              and all(updated[key]==value for key,value in old_sample.items()
                      if key not in ('field_id','location','depth','updated_at')),
              'only three labels and revision changed')
        check(rows()==after_add,'correction preserves every analytical assignment')
        check(sql("""SELECT count(*) FROM public.audit_logs WHERE entity_type='samples' AND action='update'
 AND entity_id=:'sample_id'::uuid AND organization_id=:'lab'::uuid AND user_id=:'admin'::uuid
 AND new_value->>'field_id'='REM-FIELD-2' AND created_at IS NOT NULL;""",sample_id=sample_id,admin=actors['admin'])=='1',
              'exact correction actor and timestamp audited')
    print('SMP-06/11: actual administrator add/remove, evidence and final test retained, pre-analysis sample correction and audit verified.',flush=True)



def verify_microbiology_entry(sql, sign_in, actors, status):
    """RES-09: independently assigned microbiology actor, exact measured and qualitative evidence through real review."""
    import http.client
    endpoint = urlsplit(status['API_URL'])
    check(endpoint.scheme == 'http' and endpoint.hostname in ('127.0.0.1', 'localhost')
          and endpoint.port and not endpoint.username and not endpoint.password
          and not endpoint.path.strip('/'), 'local microbiology API only')
    project = 'f3504600-0000-4000-8000-000000000001'
    dept = 'f3504600-0000-4000-8000-000000000002'
    title = 'CI Browser Microbiology Project'
    email = 'ci-scale-microbiologist@lablogic.test'
    conn = http.client.HTTPConnection(endpoint.hostname, endpoint.port, timeout=20)
    try:
        conn.request('POST', '/auth/v1/signup', json.dumps({'email': email, 'password': PASSWORD}),
                     {'apikey': status.get('ANON_KEY') or status['PUBLISHABLE_KEY'], 'Content-Type': 'application/json'})
        response = conn.getresponse()
        check(response.status == 200, 'synthetic microbiology signup')
        payload = json.loads(response.read())
    finally:
        conn.close()
    micro = (payload.get('user') or payload).get('id')
    check(isinstance(micro, str) and bool(re.fullmatch(r'[0-9a-f-]{36}', micro))
          and micro not in actors.values(), 'independent microbiology analyst identity')
    sql("""
BEGIN;
INSERT INTO public.departments(id,name,slug,organization_id)
 VALUES(:'dept','Scale Microbiology','scale-microbiology',:'lab');
UPDATE public.profiles SET organization_id=:'lab',full_name='Synthetic Microbiology Analyst',has_completed_tour=true
 WHERE id=:'micro' AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'micro' AND email=:'micro_email');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id)
 SELECT id,'microbiology_analyst',:'dept',organization_id FROM public.profiles
 WHERE id=:'micro' AND organization_id=:'lab';
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'micro_project','CI-MICRO-ENTRY',:'micro_title','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type)
 VALUES('f3504600-0000-4000-8000-000000000003','Synthetic Colony Count','MCFU','microbiology','Synthetic microbiology',:'dept',:'lab','cfu'),
 ('f3504600-0000-4000-8000-000000000004','Synthetic Probable Number','MMPN','microbiology','Synthetic microbiology',:'dept',:'lab','mpn'),
 ('f3504600-0000-4000-8000-000000000005','Synthetic Presence Test','MPA','microbiology','Synthetic microbiology',:'dept',:'lab','presence_absence');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id)
 VALUES('f3504600-0000-4000-8000-000000000006','f3504600-0000-4000-8000-000000000003','surface_water',
 'f3504000-0000-4000-8000-000000000005','CFU/100 mL',1,2,:'lab'),
 ('f3504600-0000-4000-8000-000000000007','f3504600-0000-4000-8000-000000000004','surface_water',
 'f3504000-0000-4000-8000-000000000005','MPN/100 mL',1,2,:'lab'),
 ('f3504600-0000-4000-8000-000000000008','f3504600-0000-4000-8000-000000000005','surface_water',
 'f3504000-0000-4000-8000-000000000005','Presence/Absence',0,0,:'lab');
INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id)
 SELECT :'micro_project',v,'surface_water',current_date,:'lab' FROM unnest(ARRAY['MICRO-1','MICRO-2','MICRO-3']) v;
INSERT INTO public.results(sample_id,parameter_config_id,organization_id,entered_by,status)
 SELECT s.id,c.id,s.organization_id,:'micro','draft' FROM public.samples s
 JOIN public.parameter_configs c ON c.organization_id=s.organization_id AND c.matrix=s.matrix
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE s.project_id=:'micro_project'::uuid AND p.department_id=:'dept'::uuid;
COMMIT;
""", dept=dept, micro=micro, micro_email=email, micro_project=project, micro_title=title)
    check(sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'micro'::uuid;", micro=micro) == '1',
          'microbiology analyst has exactly one assigned role')

    def rows():
        return json.loads(sql("""
SELECT jsonb_object_agg(s.sample_id || '/' || p.abbreviation,to_jsonb(r)) FROM public.results r
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=r.organization_id
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE s.project_id=:'micro_project'::uuid AND s.organization_id=:'lab'::uuid;
""", micro_project=project))

    values = {
        'MICRO-1/MCFU': ('7.50x10^1',75,None,False,'CFU/100 mL'),
        'MICRO-2/MCFU': ('<1',None,'<',True,'CFU/100 mL'),
        'MICRO-1/MMPN': ('TNTC',None,'TNTC',False,'MPN/100 mL'),
        'MICRO-2/MMPN': ('12',12,None,False,'MPN/100 mL'),
        'MICRO-1/MPA': ('Present',None,'present',False,'Presence/Absence'),
        'MICRO-2/MPA': ('Absent',None,'absent',False,'Presence/Absence'),
        'MICRO-3/MCFU': ('Nil',None,'Nil',False,'CFU/100 mL'),
        'MICRO-3/MMPN': ('ND',None,'ND',True,'MPN/100 mL'),
        'MICRO-3/MPA': ('Present',None,'present',False,'Presence/Absence'),
    }

    def selector(key):
        return 'input[aria-label="' + key.replace('/', ' / ') + '"]'

    initial = rows()
    check(set(initial) == set(values) and all(r['entered_value'] is None for r in initial.values()),
          'nine exact blank microbiology assignments')
    with Browser() as browser:
        sign_in(browser, 'microbiologist')
        browser.go(ORIGIN + '/results/scale-microbiology?project=' + project)
        browser.element(selector('MICRO-1/MCFU'))
        # RES-22: verify the third department's actual generated work order,
        # including the three samples and each of the three configured test types.
        browser.button('Work Order')
        browser.expect_text('3 samples · 9 assigned tests')
        browser.command('POST','/execute/sync',{'args':[],'script':"""
            window.__ciMicroPrint=null;
            const original=window.open;
            const frame=document.createElement('iframe');
            frame.hidden=true;document.body.appendChild(frame);
            window.__ciMicroRestore=()=>{window.open=original;frame.remove();};
            window.open=()=>({document:frame.contentDocument,opener:null,closed:false,focus(){},
                print(){window.__ciMicroPrint=[...frame.contentDocument.querySelectorAll('tbody tr')].map(r=>[...r.cells].map(c=>c.textContent));},
                close(){this.closed=true;}});
        """})
        try:
            browser.button('Print')
            printed=wait_for(lambda:browser.command('POST','/execute/sync',{'args':[],'script':'return window.__ciMicroPrint;'}),'microbiology print document')
            expected={(key.split('/')[0]+'—',key.split('/')[1],item[4]) for key,item in values.items()}
            observed={(row[0],row[2].split('(')[-1].rstrip(')'),row[3].removeprefix('CI-SCALE-M')) for row in printed}
            check(len(printed)==9 and observed==expected,'exact microbiology work order sample, test and unit assignments')
        finally:
            browser.command('POST','/execute/sync',{'args':[],'script':'window.__ciMicroRestore();delete window.__ciMicroRestore;delete window.__ciMicroPrint;'})
        browser.click("//div[@role='dialog']//button[normalize-space(.)='Close']",'xpath')
        check(rows()==initial,'work order printing leaves all analytical evidence unchanged')
        print('RES-22: third department actual print document verified with nine exact sample/test/unit assignments.',flush=True)
        for key, hint in [('MICRO-1/MCFU','Count / ND / TNTC / Nil'),('MICRO-1/MMPN','Count / ND / TNTC / Nil'),
                          ('MICRO-1/MPA','Present / Absent')]:
            check(browser.command('GET','/element/' + browser.element(selector(key)) + '/attribute/placeholder') == hint,
                  'configured result type guides the actual entry cell')
        # The work-order dialog has an animated close and returns focus to its
        # trigger. Wait for the actual editable grid, rather than asking the
        # WebDriver to clear a field while the dialog is still modal.
        wait_for(lambda: browser.command('POST', '/execute/sync', {'args': [selector('MICRO-1/MCFU')], 'script':
            "const e=document.querySelector(arguments[0]);return !!e && !e.disabled && !e.readOnly && !e.closest('[inert]') && !document.querySelector('[role=dialog]') && getComputedStyle(e).pointerEvents!=='none';"}),
            'microbiology work order closed and analytical entry editable')
        browser.fill(selector('MICRO-1/MCFU'), values['MICRO-1/MCFU'][0])
        for key, invalid in [('MICRO-1/MMPN','-2'),('MICRO-1/MPA','Nil')]:
            browser.fill(selector(key), invalid)
            wait_for(lambda: browser.command('GET','/element/' + browser.element(selector(key)) + '/attribute/aria-invalid') == 'true',
                     'invalid microbiology value identified on the correct cell')
            browser.button('Save All')
            browser.expect_text('Correct the listed results before saving. Nothing was submitted.')
            check(rows() == initial, 'invalid microbiology batch writes nothing')
            browser.fill(selector(key), values[key][0])
        for key, (raw,_,_,_,_) in values.items():
            browser.fill(selector(key), raw)
        browser.button('Save All')
        wait_for(lambda: all(rows()[key]['entered_value'] == value[0] for key,value in values.items()),
                 'nine exact microbiology values saved')
        browser.expect_text('All changes saved')
        saved = rows()
        for key, (raw,number,qualifier,below,unit) in values.items():
            r = saved[key]
            check(r['entered_value'] == raw and r['canonical_value'] == number
                  and r['qualifier'] == qualifier and r['is_below_mdl'] is below
                  and r['entered_unit'] == unit and r['canonical_unit'] == unit
                  and r['entered_by'] == micro and r['status'] == 'draft',
                  'exact microbiology analytical evidence: ' + key)
        browser.click("//button[starts-with(normalize-space(.),'Submit for Review')]", 'xpath')
        browser.expect_text('9 of your own saved result(s)')
        browser.click("//*[@role='alertdialog']//button[normalize-space(.)='Submit for Review']", 'xpath')
        wait_for(lambda: all(r['status'] == 'pending_review' for r in rows().values()), 'all nine assigned results submitted')

    # A separately authenticated supervisor is department-scoped. Grant
    # the existing single-role supervisor a temporary assignment only if it
    # is independently authorized; instead here exercise the assigned
    # reviewer path using a new actor with exactly one role.
    supervisor_email = 'ci-scale-micro-supervisor@lablogic.test'
    conn = http.client.HTTPConnection(endpoint.hostname, endpoint.port, timeout=20)
    try:
        conn.request('POST', '/auth/v1/signup', json.dumps({'email': supervisor_email, 'password': PASSWORD}),
                     {'apikey': status.get('ANON_KEY') or status['PUBLISHABLE_KEY'], 'Content-Type': 'application/json'})
        response = conn.getresponse()
        check(response.status == 200, 'synthetic microbiology supervisor signup')
        payload = json.loads(response.read())
    finally:
        conn.close()
    supervisor = (payload.get('user') or payload).get('id')
    check(isinstance(supervisor,str) and bool(re.fullmatch(r'[0-9a-f-]{36}',supervisor))
          and supervisor != micro and supervisor not in actors.values(), 'independent assigned supervisor')
    sql("""
BEGIN;
UPDATE public.profiles SET organization_id=:'lab',full_name='Synthetic Microbiology Supervisor',has_completed_tour=true
 WHERE id=:'supervisor' AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'supervisor' AND email=:'supervisor_email');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id)
 SELECT id,'lab_supervisor',:'dept',organization_id FROM public.profiles
 WHERE id=:'supervisor' AND organization_id=:'lab';
COMMIT;
""", dept=dept, supervisor=supervisor, supervisor_email=supervisor_email)
    for role, stage, button in [('micro-supervisor','reviewed','Approve Selected for QA'),('qa','approved','Final Approve Selected')]:
        with Browser() as browser:
            sign_in(browser,role)
            browser.go(ORIGIN + '/review')
            browser.expect_text(title)
            browser.click("//tr[.//span[normalize-space(.)='" + title + "']]//button[normalize-space(.)='Open review']", 'xpath')
            for key,(raw,_,_,_,unit) in values.items():
                sample = key.split('/')[0]
                # Confirm each exact recorded value in a result-specific
                # feedback/detail button, not incidental page text.
                wait_for(lambda: browser.command('POST','/execute/sync',{'args':[sample,raw,unit],
                    'script':"return [...document.querySelectorAll('button[aria-label]')].some(b=>b.getAttribute('aria-label').startsWith(arguments[0]+' · ')&&b.getAttribute('aria-label').includes(' · '+arguments[1]+' · Feedback')&&b.textContent.includes(arguments[2]));"}),
                    'independent reviewer sees recorded microbiology value ' + key)
            browser.button('Select eligible (9)')
            browser.button(button)
            browser.expect_text('Authorize 9 selected results.')
            browser.button('Confirm approval')
            wait_for(lambda: all(r['status'] == stage for r in rows().values()), 'independent microbiology ' + stage)
    final = rows()
    snapshots = json.loads(sql("""
SELECT jsonb_object_agg(s.sample_id||'/'||p.abbreviation,a.analytical_value)
 FROM public.result_approval_snapshots a JOIN public.results r ON r.id=a.result_id AND r.organization_id=a.organization_id
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=r.organization_id
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE s.project_id=:'micro_project'::uuid AND s.organization_id=:'lab'::uuid;
""", micro_project=project))
    check(set(snapshots) == set(values), 'immutable snapshots for all nine result records')
    for key,(raw,number,qualifier,below,unit) in values.items():
        r=final[key]; a=snapshots[key]
        check(r['entered_by']==micro and r['reviewed_by']==supervisor and r['approved_by']==actors['qa']
              and a['entered_value']==raw and a['canonical_value']==number and a['qualifier']==qualifier
              and a['is_below_mdl'] is below and a['entered_unit']==a['canonical_unit']==unit,
              'approved immutable microbiology evidence ' + key)
    print('RES-09: actual typed microbiology input, invalid batch refusal, exact saved and independently approved evidence verified.', flush=True)


    # SEC-10: render each persisted text field through the actual application.
    # Use only the already-proven disposable CI laboratory, not live data.
    literal_project = 'f3504700-0000-4000-8000-000000000001'
    literal_sample = 'f3504700-0000-4000-8000-000000000002'
    def literal(field):
        return '='+field+' <script id="ci-sec10-'+field+'">window.__ciSec10Executed=true</script> & text'
    title, location, notes, lab_name = (literal(field) for field in ('title','location','notes','lab'))
    original_name = sql("SELECT name FROM public.organizations WHERE id=:'lab'::uuid;")
    check(bool(original_name), 'synthetic laboratory original name')
    sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id,notes)
 VALUES(:'literal_project','CI-SEC10-LITERAL',:'literal_title','f3504000-0000-4000-8000-000000000003',:'lab',:'literal_notes');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id,location)
 VALUES(:'literal_sample',:'literal_project','SEC10-LITERAL-S1','surface_water',current_date,:'lab',:'literal_location');
COMMIT;
""",literal_project=literal_project,literal_sample=literal_sample,literal_title=title,literal_notes=notes,literal_location=location)
    def assert_literal(browser, value):
        browser.expect_text(value)
        check(browser.command('POST','/execute/sync',{'args':[], 'script':
            "return !document.querySelector('[id^=ci-sec10-]') && window.__ciSec10Executed !== true;"}),
              'persisted content is literal text, never a script element')
    try:
        with Browser() as browser:
            sign_in(browser,'admin')
            browser.go(ORIGIN+'/projects')
            browser.fill('input[aria-label="Search projects"]','CI-SEC10-LITERAL')
            assert_literal(browser,title)
            browser.go(ORIGIN+'/projects/'+literal_project)
            assert_literal(browser,notes)
            assert_literal(browser,location)
            browser.go(ORIGIN+'/samples')
            browser.fill('input[aria-label="Search samples"]','SEC10-LITERAL-S1')
            assert_literal(browser,location)
            browser.go(ORIGIN+'/admin/users')
            browser.expect_text(original_name)
            browser.click('button[aria-label="Edit Laboratory Name"]')
            browser.fill('#lab-setting-lab_name',lab_name)
            browser.click('button[aria-label="Save Laboratory Name"]')
            wait_for(lambda:sql("SELECT name FROM public.organizations WHERE id=:'lab'::uuid;")==lab_name,
                     'literal laboratory name saved by actual administrator')
            assert_literal(browser,lab_name)
            browser.go(ORIGIN+'/admin/users')
            assert_literal(browser,lab_name)
            browser.click('button[aria-label="Edit Laboratory Name"]')
            browser.fill('#lab-setting-lab_name',original_name)
            browser.click('button[aria-label="Save Laboratory Name"]')
            wait_for(lambda:sql("SELECT name FROM public.organizations WHERE id=:'lab'::uuid;")==original_name,
                     'synthetic laboratory name restored by administrator')
            browser.expect_text(original_name)
    finally:
        # Restore fixtures even if a browser assertion fails. All rows here
        # are disposable and the local-only CI guard has already passed.
        sql("""
BEGIN;
UPDATE public.organizations SET name=:'original_name' WHERE id=:'lab'::uuid;
UPDATE public.lab_settings SET setting_value=:'original_name'
 WHERE organization_id=:'lab'::uuid AND setting_key='lab_name';
DELETE FROM public.samples WHERE id=:'literal_sample'::uuid AND organization_id=:'lab'::uuid;
DELETE FROM public.projects WHERE id=:'literal_project'::uuid AND organization_id=:'lab'::uuid;
COMMIT;
""",original_name=original_name,literal_project=literal_project,literal_sample=literal_sample)
    print('SEC-10: actual project register, detail, sample register and laboratory settings show literal persisted formula/script text; no injected DOM or script execution.',flush=True)


    # RES-03: an actual administrator reorders configured groups and the
    # independently authenticated analyst sees the new order and exact tests.
    # All identifiers and values are synthetic and the lab fixture was checked
    # against the disposable local runtime at the start of this script.
    group_dept='f3504000-0000-4000-8000-000000000002'
    group_project='f3504800-0000-4000-8000-000000000001'
    group_sample='f3504800-0000-4000-8000-000000000002'
    original_group_config=sql("SELECT analyte_groups FROM public.departments WHERE id=:'dept'::uuid AND organization_id=:'lab'::uuid;",dept=group_dept)
    group_dept_name=sql("SELECT name FROM public.departments WHERE id=:'dept'::uuid AND organization_id=:'lab'::uuid;",dept=group_dept)
    check(bool(group_dept_name) and isinstance(json.loads(original_group_config),list),'disposable department catalogue required')
    group_a={'key':'ci_group_a','label':'Synthetic group Alpha'}
    group_b={'key':'ci_group_b','label':'Synthetic group Beta'}
    try:
        sql("""
BEGIN;
UPDATE public.departments SET analyte_groups=:'groups'::jsonb WHERE id=:'dept'::uuid AND organization_id=:'lab'::uuid;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'project_id','CI-GROUP-ORDER','Synthetic group order project','f3504000-0000-4000-8000-000000000003',:'lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES(:'sample_id',:'project_id','GROUP-S1','surface_water',current_date,:'lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type)
 VALUES('f3504800-0000-4000-8000-000000000003','Synthetic group Alpha analyte','GRPA','wet_chemistry','ci_group_a',:'dept',:'lab','numeric'),
 ('f3504800-0000-4000-8000-000000000004','Synthetic group Beta analyte','GRPB','wet_chemistry','ci_group_b',:'dept',:'lab','numeric'),
 ('f3504800-0000-4000-8000-000000000005','Synthetic unlisted analyte','GRPC','wet_chemistry','Unlisted synthetic group',:'dept',:'lab','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id)
 VALUES('f3504800-0000-4000-8000-000000000006','f3504800-0000-4000-8000-000000000003','surface_water','f3504000-0000-4000-8000-000000000005','mg/L',0.1,0.5,3,:'lab'),
 ('f3504800-0000-4000-8000-000000000007','f3504800-0000-4000-8000-000000000004','surface_water','f3504000-0000-4000-8000-000000000005','mg/L',0.1,0.5,3,:'lab'),
 ('f3504800-0000-4000-8000-000000000008','f3504800-0000-4000-8000-000000000005','surface_water','f3504000-0000-4000-8000-000000000005','mg/L',0.1,0.5,3,:'lab');
INSERT INTO public.results(sample_id,parameter_config_id,organization_id,status,entered_by,is_below_mdl)
 SELECT :'sample_id'::uuid,c.id,:'lab'::uuid,'draft',:'analyst'::uuid,false FROM public.parameter_configs c
 WHERE c.id IN ('f3504800-0000-4000-8000-000000000006','f3504800-0000-4000-8000-000000000007','f3504800-0000-4000-8000-000000000008');
COMMIT;
""",groups=json.dumps([group_a,group_b]),dept=group_dept,project_id=group_project,sample_id=group_sample,analyst=actors['analyst'])
        def observed_group_config():
            return json.loads(sql("SELECT analyte_groups FROM public.departments WHERE id=:'dept'::uuid AND organization_id=:'lab'::uuid;",dept=group_dept))
        with Browser() as administrator:
            sign_in(administrator,'admin')
            administrator.go(ORIGIN+'/config/departments')
            administrator.click('button[aria-label="Edit '+group_dept_name+'"]')
            administrator.fill('#department-analyte-groups',group_b['label']+', '+group_a['label'])
            administrator.button('Update')
            wait_for(lambda:observed_group_config()==[group_b,group_a], 'administrator saves group order without changing keys')
        with Browser() as analyst:
            sign_in(analyst,'analyst')
            analyst.go(ORIGIN+'/results/scale-chemistry?project='+group_project)
            wait_for(lambda:analyst.command('POST','/execute/sync',{'args':[[group_b['label'],group_a['label'],'Unlisted synthetic group']],'script':
                "return JSON.stringify([...document.querySelectorAll('[role=tab]')].map(e=>e.textContent.trim()))===JSON.stringify(arguments[0]);"}),'assigned analyst sees configured group order and unlisted test')
            analyst.element('input[aria-label="GROUP-S1 / GRPB"]')
            analyst.click("//*[@role='tab' and normalize-space(.)='Synthetic group Alpha']", 'xpath')
            analyst.element('input[aria-label="GROUP-S1 / GRPA"]')
            analyst.click("//*[@role='tab' and normalize-space(.)='Unlisted synthetic group']", 'xpath')
            analyst.element('input[aria-label="GROUP-S1 / GRPC"]')
        check(sql("SELECT count(*) FROM public.results WHERE sample_id=:'sample_id'::uuid AND organization_id=:'lab'::uuid AND status='draft' AND entered_value IS NULL;",sample_id=group_sample)=='3','no analytical mutations during tab configuration and navigation')
    finally:
        sql("UPDATE public.departments SET analyte_groups=:'groups'::jsonb WHERE id=:'dept'::uuid AND organization_id=:'lab'::uuid;",groups=original_group_config,dept=group_dept)
    print('RES-03: actual administrator group order, preserved identities and independent analyst visibility of every test verified.',flush=True)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local correction browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local correction verification failed: ' + type(exc).__name__)
