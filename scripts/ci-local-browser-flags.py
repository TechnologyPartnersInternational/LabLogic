#!/usr/bin/env python3
"""VAL-05/06: browser acknowledgement of stored flags, isolated synthetic CI only."""
import io
import json
import zipfile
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
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit,analyst_notes)
 VALUES(:'result','f6010000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',auth.uid(),:'lab','1.2',1.2,'mg/L','mg/L','Synthetic recorded analyst observation');
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES(:'flag',:'result','BROWSER-FLAG-1','Synthetic first recorded warning','warning',:'lab'),
 ('f6010000-0000-4000-8000-000000000018',:'result','BROWSER-FLAG-2','Synthetic second recorded warning','warning',:'lab');
SELECT public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),:'project','f6000000-0000-4000-8000-000000000007',
 jsonb_build_array(jsonb_build_object('id',:'result','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id=:'result'::uuid),
 'warningExplanation',jsonb_build_object('reason','Synthetic explanation before review','sourceRevision',(SELECT updated_at FROM public.results WHERE id=:'result'::uuid),
 'flagIds',jsonb_build_array(:'flag','f6010000-0000-4000-8000-000000000018'),'advisories','[]'::jsonb))));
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
    review_meta = json.loads(sql("""SELECT jsonb_build_object('analyst',p.full_name,'mdl',c.mdl,'loq',c.loq,'unit',c.canonical_unit)
 FROM public.results r JOIN public.profiles p ON p.id=r.entered_by AND p.organization_id=r.organization_id
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=r.organization_id
 WHERE r.id=:'result'::uuid;"""))
    check(review_meta['analyst'] and review_meta['unit']=='mg/L', 'recorded analyst and configured unit available')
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
        verify_review_flag_evidence(browser, supervisor=False, review_meta=review_meta)
        verify_analytics_qa(browser, sql, actor)
    # A separate supervisor-only session can inspect QA evidence but cannot
    # act at the QA stage. Never grant a combined role for this verification.
    supervisor_email = 'ci-browser-flags-supervisor@lablogic.test'
    signup = Request(status['API_URL'].rstrip('/') + '/auth/v1/signup',
                     data=json.dumps({'email': supervisor_email, 'password': PASSWORD}).encode(),
                     headers={'apikey': key, 'Content-Type': 'application/json'})
    with opener.open(signup, timeout=20) as response:
        payload = json.loads(response.read())
    supervisor = (payload.get('user') or payload).get('id')
    check(isinstance(supervisor, str) and re.fullmatch(r'[0-9a-f-]{36}', supervisor)
          and supervisor != actor, 'independent synthetic supervisor identity')
    sql("""
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,has_completed_tour=true
 WHERE id=:'supervisor'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'supervisor'::uuid AND email=:'supervisor_email');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT id,'lab_supervisor',organization_id FROM public.profiles
 WHERE id=:'supervisor'::uuid AND organization_id=:'lab'::uuid;
COMMIT;
""", supervisor=supervisor, supervisor_email=supervisor_email)
    check(sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'supervisor'::uuid;", supervisor=supervisor) == '1'
          and sql("SELECT count(*) FROM public.user_roles WHERE user_id=:'supervisor'::uuid AND organization_id=:'lab'::uuid AND role='lab_supervisor';",
                  supervisor=supervisor) == '1', 'supervisor-only actor')
    with Browser() as reviewer:
        reviewer.go(ORIGIN + '/auth')
        reviewer.fill('#login-email', supervisor_email)
        reviewer.fill('#login-password', PASSWORD)
        reviewer.button('Sign In')
        wait_for(lambda: reviewer.path() != '/auth', 'independent supervisor sign-in', seconds=60)
        verify_review_flag_evidence(reviewer, supervisor=True, review_meta=review_meta)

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
        foreign.go(ORIGIN + '/analytics')
        foreign.expect_text('Analytics & Intelligence')
        wait_for(lambda: analytics_export_ready(foreign), 'foreign analytics loaded')
        check(not analytics_has_project(foreign, PROJECT), 'foreign admin cannot see analytics project')
        check(analytics_commercial(foreign), 'admin has commercial tab in own lab')
    print('VAL-05/06: actual independent QA browser stored warning acknowledgement, required reason, retained revision/audit, second open flag and cross-lab denial verified. Automatic scientific warning generation and acceptance policy remain separate.', flush=True)
    verify_rule_configuration(sql,status,opener)





def analytics_export_ready(browser):
    return browser.command('POST','/execute/sync',{'args':[],'script':
        "return [...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Excel'&&!b.disabled);"}) is True


def analytics_has_project(browser, project):
    return browser.command('POST','/execute/sync',{'args':[project],'script':
        "return [...document.querySelectorAll('select option')].some(o=>o.value===arguments[0]);"}) is True


def analytics_commercial(browser):
    return browser.command('POST','/execute/sync',{'args':[],'script':
        "return [...document.querySelectorAll('button')].some(b=>b.textContent.trim()==='Commercial');"}) is True


def capture_analytics_excel(browser):
    # Capture the actual generated XLSX in this disposable browser, suppress
    # the file save, and inspect its ZIP/XML bytes without logging records.
    browser.command('POST','/execute/sync',{'args':[],'script':"""
      window.__analyticsBytes=null;window.__analyticsDownloads=0;
      const make=URL.createObjectURL.bind(URL);
      URL.createObjectURL=function(blob){
        if(blob.type==='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'){
          blob.arrayBuffer().then(buf=>{window.__analyticsBytes=Array.from(new Uint8Array(buf));});
        }
        return make(blob);
      };
      const click=HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click=function(){
        if(this.download==='lablogic-analytics.xlsx'){window.__analyticsDownloads++;return;}
        return click.call(this);
      };
    """})


def verify_analytics_qa(browser, sql, actor):
    browser.go(ORIGIN+'/analytics')
    browser.expect_text('Analytics & Intelligence')
    wait_for(lambda: analytics_export_ready(browser), 'QA analytics loaded')
    check(analytics_has_project(browser, PROJECT), 'QA sees own-lab analytics project')
    check(not analytics_commercial(browser), 'QA-only cannot access commercial analytics')
    selected=browser.command('POST','/execute/sync',{'args':[PROJECT],'script':
        "const s=[...document.querySelectorAll('select')].find(e=>[...e.options].some(o=>o.value===arguments[0]));"
        "if(!s)return false;s.value=arguments[0];s.dispatchEvent(new Event('change',{bubbles:true}));return true;"})
    check(selected is True,'QA analytics project filter available')
    capture_analytics_excel(browser)
    browser.button('Excel')
    exported=wait_for(lambda: browser.command('POST','/execute/sync',{'args':[],'script':
        'return window.__analyticsDownloads===1&&window.__analyticsBytes?window.__analyticsBytes:null;'}),
        'QA scoped XLSX generation')
    with zipfile.ZipFile(io.BytesIO(bytes(exported))) as workbook:
        xml=workbook.read('xl/sharedStrings.xml').decode()
        check('Custom A' in xml and 'LabLogic analytics' in xml and 'Client activity' not in xml,
              'actual filtered QA XLSX contains own-lab workload, not commercial view')
    # Grant then revoke only the synthetic QA actor's additional admin role.
    # Keep the QA role and all existing data unchanged.
    sql("INSERT INTO public.user_roles(user_id,role,organization_id) VALUES(:'actor','admin',:'lab');", actor=actor)
    try:
        browser.go(ORIGIN+'/analytics')
        browser.expect_text('Analytics & Intelligence')
        wait_for(lambda: analytics_export_ready(browser) and analytics_commercial(browser), 'combined synthetic admin analytics loaded')
        browser.button('Commercial')
        browser.expect_text('Client activity')
        capture_analytics_excel(browser)
        sql("DELETE FROM public.user_roles WHERE user_id=:'actor'::uuid AND organization_id=:'lab'::uuid AND role='admin';", actor=actor)
        clicked=browser.command('POST','/execute/sync',{'args':[],'script':"""
          const buttons=[...document.querySelectorAll('button')];
          const commercial=buttons.find(b=>b.textContent.trim()==='Commercial'&&b.getAttribute('aria-pressed')==='true');
          const excel=buttons.find(b=>b.textContent.trim()==='Excel'&&!b.disabled);
          if(!commercial||!excel)return false;excel.click();return true;
        """})
        if clicked:
            wait_for(lambda: not analytics_commercial(browser) or 'Analytics export could not be created' in browser.text(),
                     'revoked commercial access refused',seconds=45)
        else:
            wait_for(lambda: not analytics_commercial(browser),'revoked role removed from view',seconds=45)
        check(browser.command('POST','/execute/sync',{'args':[],'script':
            'return window.__analyticsDownloads===0&&window.__analyticsBytes===null;'}), 'no stale commercial XLSX after revocation')
    finally:
        sql("DELETE FROM public.user_roles WHERE user_id=:'actor'::uuid AND organization_id=:'lab'::uuid AND role='admin';", actor=actor)
    print('Analytics: actual QA own-tenant export, denied commercial role, same-account admin revocation and foreign project isolation verified.',flush=True)

def verify_review_flag_evidence(browser, supervisor, review_meta):
    """VAL-06: both independent review roles see the exact retained QA evidence."""
    browser.go(ORIGIN + '/review')
    browser.fill('input[aria-label="Search review projects"]', 'WF-BROWSER')
    browser.click("//tr[.//span[normalize-space(.)='WF-BROWSER']]//button[normalize-space(.)='Open review']", 'xpath')
    if supervisor:
        browser.button('Reviewed (QA Pending)')
        browser.expect_text('Read-only review stage.')
    else:
        browser.expect_text('Pending QA approval')
    selector = 'button[aria-label="WF-BROWSER-S1 · Workflow parameter · 1.2 · Feedback"]'
    browser.click(selector)
    # REV-01: compare actual popover fields to the recorded fixture, not to a mock.
    for label, expected in (
        ('Source', 'Measured'),
        ('Analyst (current name)', review_meta['analyst']),
        ('Stored canonical value (not a reporting decision)', '1.2 mg/L'),
        ('MDL / LOQ', f"{review_meta['mdl']:g} / {review_meta['loq']:g} mg/L"),
    ):
        check(browser.command('POST', '/execute/sync', {'args': [label, expected], 'script':
              "const d=[...document.querySelectorAll('dt')].find(x=>x.textContent.trim()===arguments[0]);return !!d&&d.nextElementSibling?.innerText.includes(arguments[1]);"}) is True,
              'review field matches persisted result: '+label)
    browser.expect_text('Recorded actor: f6000000-0000-4000-8000-000000000003')
    browser.expect_text('Synthetic recorded analyst observation')
    browser.expect_text('Analyst warning explanation')
    browser.expect_text('Synthetic explanation before review')
    browser.expect_text('Recorded result validation flags')
    browser.expect_text('Recorded reason: ' + REASON)
    browser.expect_text('Acknowledged at this result revision')
    browser.expect_text('Recorded resolution:')
    browser.expect_text(NAME)
    browser.expect_text('Acknowledged revision:')
    browser.expect_text('Synthetic second recorded warning')
    browser.expect_text('Open recorded flag')
    if supervisor:
        check('Final Approve Selected' not in browser.text(), 'supervisor cannot act at QA stage')
    print('VAL-06: exact result review evidence visible to ' + ('supervisor-only' if supervisor else 'QA-only') + ' session.', flush=True)


def verify_rule_configuration(sql, status, opener):
    """CFG-16/VAL-05: one disposable lab, independent real admin and analyst."""
    lab='f6020000-0000-4000-8000-000000000001'
    project='f6020000-0000-4000-8000-000000000004'
    password='ci-local-only-Rule-Config-9z!'
    users={}
    for role in ('admin','analyst'):
        email='ci-validation-config-'+role+'@lablogic.test'
        request=Request(status['API_URL'].rstrip('/')+'/auth/v1/signup',
            data=json.dumps({'email':email,'password':password}).encode(),
            headers={'apikey':status.get('ANON_KEY') or status['PUBLISHABLE_KEY'],'Content-Type':'application/json'})
        with opener.open(request,timeout=20) as response:
            payload=json.loads(response.read())
        actor=(payload.get('user') or payload).get('id')
        check(isinstance(actor,str) and re.fullmatch(r'[0-9a-f-]{36}',actor),'separate rule fixture actor')
        users[role]=(actor,email)
    check(users['admin'][0]!=users['analyst'][0],'independent configuration and entry actors')
    sql("""
BEGIN;
INSERT INTO public.organizations(id,name,slug) VALUES(:'rule_lab','CI Validation Configuration Laboratory','ci-validation-config');
UPDATE public.profiles SET organization_id=:'rule_lab'::uuid,has_completed_tour=true
 WHERE id IN (:'admin'::uuid,:'analyst'::uuid) AND organization_id IS NULL;
INSERT INTO public.departments(id,name,slug,organization_id)
 VALUES('f6020000-0000-4000-8000-000000000002','Rule Chemistry','rule-chemistry',:'rule_lab');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 (:'admin','admin',NULL,:'rule_lab'),
 (:'analyst','wet_chemistry_analyst','f6020000-0000-4000-8000-000000000002',:'rule_lab');
INSERT INTO public.clients(id,name,organization_id) VALUES('f6020000-0000-4000-8000-000000000003','Synthetic Rule Client',:'rule_lab');
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'rule_project','CI-RULE-CFG','Synthetic Rule Configuration Project','f6020000-0000-4000-8000-000000000003',:'rule_lab');
INSERT INTO public.methods(id,code,name,organization,organization_id)
 VALUES('f6020000-0000-4000-8000-000000000005','CI-RULE-M','Synthetic oxygen demand method','EPA',:'rule_lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type) VALUES
 ('f6020000-0000-4000-8000-000000000006','Chemical Oxygen Demand','COD','wet_chemistry','Physico-Chemical','f6020000-0000-4000-8000-000000000002',:'rule_lab','numeric'),
 ('f6020000-0000-4000-8000-000000000007','Biochemical Oxygen Demand','BOD5','wet_chemistry','Physico-Chemical','f6020000-0000-4000-8000-000000000002',:'rule_lab','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f6020000-0000-4000-8000-000000000008','f6020000-0000-4000-8000-000000000006','wastewater','f6020000-0000-4000-8000-000000000005','mg/L',0.1,0.5,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000009','f6020000-0000-4000-8000-000000000007','wastewater','f6020000-0000-4000-8000-000000000005','mg/L',0.1,0.5,2,:'rule_lab');
INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id)
 SELECT :'rule_project',v,'wastewater',current_date,:'rule_lab' FROM unnest(ARRAY['CFG-WARN-A','CFG-WARN-B','CFG-RATIO-C']) v;
INSERT INTO public.results(sample_id,parameter_config_id,organization_id,status,entered_by,entered_value,canonical_value,entered_unit,canonical_unit,entered_at,is_below_mdl)
 SELECT s.id,v.config::uuid,:'rule_lab','draft',:'analyst',v.amount::text,v.amount,'mg/L','mg/L',now(),false
 FROM public.samples s JOIN (VALUES
 ('CFG-WARN-A','f6020000-0000-4000-8000-000000000008',80::numeric),
 ('CFG-WARN-A','f6020000-0000-4000-8000-000000000009',40::numeric),
 ('CFG-WARN-B','f6020000-0000-4000-8000-000000000008',100::numeric),
 ('CFG-WARN-B','f6020000-0000-4000-8000-000000000009',60::numeric),
 ('CFG-RATIO-C','f6020000-0000-4000-8000-000000000008',300::numeric),
 ('CFG-RATIO-C','f6020000-0000-4000-8000-000000000009',100::numeric)
 ) v(code,config,amount) ON s.sample_id=v.code WHERE s.project_id=:'rule_project'::uuid AND s.organization_id=:'rule_lab'::uuid;
-- This disposable fixture represents a laboratory with no saved settings.
DELETE FROM public.validation_rule_configs WHERE organization_id=:'rule_lab'::uuid;
COMMIT;
""",rule_lab=lab,rule_project=project,admin=users['admin'][0],analyst=users['analyst'][0])

    def config_rows():
        return json.loads(sql("SELECT coalesce(jsonb_object_agg(rule_id,to_jsonb(v)),'{}') FROM public.validation_rule_configs v WHERE organization_id=:'rule_lab'::uuid;",rule_lab=lab))
    def sign_in(browser,role):
        browser.go(ORIGIN+'/auth')
        browser.fill('#login-email',users[role][1])
        browser.fill('#login-password',password)
        browser.button('Sign In')
        wait_for(lambda: browser.path()!='/auth','configuration fixture sign-in',seconds=60)
    def dashboard(browser,third=False,disabled=False):
        browser.go(ORIGIN+'/validations')
        if disabled:
            browser.expect_text('No warnings returned')
            check('CFG-WARN-A' not in browser.text() and 'CFG-WARN-B' not in browser.text(),'disabled advisories absent from dashboard')
        else:
            browser.expect_text('CFG-WARN-A')
            browser.expect_text('CFG-WARN-B')
            browser.expect_text('Synthetic Rule Configuration Project')
            if third: browser.expect_text('CFG-RATIO-C')
            else: check('CFG-RATIO-C' not in browser.text(),'normal ratio not reported at original threshold')
            browser.button('Expand All')
            browser.expect_text('OD_001')
            browser.expect_text('OD_002')
    def entry(third=False,disabled=False,initial_edit=False):
        with Browser() as analyst:
            sign_in(analyst,'analyst')
            analyst.go(ORIGIN+'/results/rule-chemistry?project='+project)
            analyst.element('input[aria-label="CFG-WARN-A / COD"]')
            analyst.expect_text('Scientific Validation')
            if initial_edit:
                analyst.expect_text('No cross-parameter warnings returned.')
                analyst.fill('input[aria-label="CFG-WARN-A / COD"]','20')
                analyst.fill('input[aria-label="CFG-WARN-B / COD"]','30')
                analyst.expect_text('2 warnings')
                analyst.fill('#saved-draft-change-reason','Synthetic bench recheck before rule configuration test')
                analyst.button('Save All')
                wait_for(lambda: sql("""SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
 WHERE s.project_id=:'rule_project'::uuid AND r.organization_id=:'rule_lab'::uuid
 AND r.parameter_config_id='f6020000-0000-4000-8000-000000000008'::uuid
 AND ((s.sample_id='CFG-WARN-A' AND r.canonical_value=20) OR (s.sample_id='CFG-WARN-B' AND r.canonical_value=30));""",
                    rule_project=project,rule_lab=lab)=='2','two actual changed results persisted')
                analyst.expect_text('All changes saved')
            if disabled:
                analyst.expect_text('No cross-parameter warnings returned.')
            else:
                analyst.expect_text('2 warnings')
                analyst.click("//div[contains(@class,'lab-section-card') and .//h3[contains(.,'Scientific Validation')]]//button[normalize-space(.)='Expand All']", 'xpath')
                analyst.expect_text('OD_001')
                analyst.expect_text('OD_002')
                if third: analyst.expect_text('Typical range for wastewater is 1.5-2.5.')
                else: analyst.expect_text('Typical range for wastewater is 1.5-4.')
    check(config_rows()=={},'no saved laboratory rule configuration')
    entry(initial_edit=True)
    with Browser() as admin:
        sign_in(admin,'admin')
        dashboard(admin)
        admin.go(ORIGIN+'/config/validations')
        admin.expect_text('8 existing engine rules have no saved laboratory settings.')
        admin.button('Initialize missing rules')
        wait_for(lambda: len(config_rows())==8,'eight exact initialized rule categories')
        admin.expect_text('COD and BOD consistency')
        original=config_rows()
        check(original['cod_bod_ratio']['thresholds']=={'typical_ratio_min':1.5,'typical_ratio_max':4},'existing engine defaults initialized without substitution')
        dashboard(admin)
        admin.go(ORIGIN+'/config/validations')
        ident=original['cod_bod_ratio']['id']
        field='[id="'+ident+'-typical_ratio_max"]'
        wait_for(lambda: admin.command('POST','/execute/sync',{'args':[field],'script':
            "const e=document.querySelector(arguments[0]);if(!e||e.disabled)return false;e.scrollIntoView({block:'center'});Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,'2.5');e.dispatchEvent(new Event('input',{bubbles:true}));return e.value==='2.5';"}),'edit exact enabled threshold')
        admin.button('Save Thresholds')
        wait_for(lambda: config_rows()['cod_bod_ratio']['thresholds']=={'typical_ratio_min':1.5,'typical_ratio_max':2.5},'threshold persisted')
        dashboard(admin,third=True)
    entry(third=True)
    with Browser() as admin:
        sign_in(admin,'admin')
        admin.go(ORIGIN+'/config/validations')
        selector='[data-rule-id="cod_bod_ratio"] [role="switch"]'
        wait_for(lambda: admin.command('POST','/execute/sync',{'args':[selector],'script':
            "const e=document.querySelector(arguments[0]);if(!e||e.disabled)return false;e.scrollIntoView({block:'center'});return true;"}),'exact rule switch ready')
        admin.click(selector)
        wait_for(lambda: config_rows()['cod_bod_ratio']['enabled'] is False,'exact rule disabled')
        dashboard(admin,disabled=True)
    entry(disabled=True)
    current=config_rows()
    check(all(current[k]==v for k,v in original.items() if k!='cod_bod_ratio'),'unrelated settings preserved exactly')
    check(sql("""SELECT count(*) FROM public.audit_logs WHERE entity_type='validation_rule_configs' AND entity_id=:'rule_id'::uuid
 AND organization_id=:'rule_lab'::uuid AND action='update' AND user_id=:'admin'::uuid AND created_at IS NOT NULL;""",rule_id=current['cod_bod_ratio']['id'],rule_lab=lab,admin=users['admin'][0])=='2','threshold and toggle retain exact audit actor')
    print('CFG-16/VAL-05: existing advisory defaults without saved settings, explicit initialization, independent analyst entry, actual dashboard, threshold and toggle, and accountable audit verified.',flush=True)

    # Re-enable the existing rule and exercise the first-submission prompt with
    # actual persisted COD/BOD warnings, using the independent analyst session.
    with Browser() as admin:
        sign_in(admin,'admin')
        admin.go(ORIGIN+'/config/validations')
        selector='[data-rule-id="cod_bod_ratio"] [role="switch"]'
        wait_for(lambda: admin.command('POST','/execute/sync',{'args':[selector],'script':
            "const e=document.querySelector(arguments[0]);if(!e||e.disabled)return false;e.scrollIntoView({block:'center'});return true;"}),'rule switch ready for submission')
        admin.click(selector)
        wait_for(lambda: config_rows()['cod_bod_ratio']['enabled'] is True,'rule enabled for submission')
    with Browser() as analyst:
        sign_in(analyst,'analyst')
        analyst.go(ORIGIN+'/results/rule-chemistry?project='+project)
        analyst.expect_text('2 warnings')
        wait_for(lambda: analyst._click(analyst.element("//button[starts-with(normalize-space(.),'Submit for Review')]", 'xpath')), 'open warning confirmation')
        analyst.expect_text('Explain unresolved warnings before submitting.')
        analyst.expect_text('OD_001')
        confirm="return [...document.querySelectorAll('[role=alertdialog] button')].find(b=>b.textContent.trim()==='Submit for Review')?.disabled;"
        check(analyst.command('POST','/execute/sync',{'args':[],'script':confirm}) is True,'warning submission blocked before explanation')
        analyst.fill('#submission-warning-reason','Synthetic independent bench verification of oxygen demand')
        wait_for(lambda: analyst.command('POST','/execute/sync',{'args':[],'script':confirm}) is False,'warning explanation enables confirmation')
        analyst.click("//div[@role='alertdialog']//button[normalize-space(.)='Submit for Review']", 'xpath')
        wait_for(lambda: sql("""SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
 WHERE s.project_id=:'rule_project'::uuid AND r.status='pending_review'
 AND r.submission_warning_explanation->>'reason'='Synthetic independent bench verification of oxygen demand'
 AND jsonb_array_length(r.submission_warning_explanation->'advisories')>0;""",rule_project=project)=='4','four warned results retain explanation')
        check(sql("""SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
 WHERE s.project_id=:'rule_project'::uuid AND r.status='pending_review';""",rule_project=project)=='6','all six selected results submitted')
    verify_calculation_configuration(sql,lab,users,sign_in)


def verify_calculation_configuration(sql,lab,users,sign_in):
    """CFG-17/CALC-04/05/06: actual admin settings and independent analyst previews."""
    project='f6020000-0000-4000-8000-000000000020'
    water='f6020000-0000-4000-8000-000000000021'
    soil='f6020000-0000-4000-8000-000000000022'
    sql("""
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES(:'calc_project','CI-CALC-CFG','Synthetic Calculation Configuration','f6020000-0000-4000-8000-000000000003',:'rule_lab');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES
 (:'water',:'calc_project','CFG-EC-WATER','seawater',current_date,:'rule_lab'),
 (:'soil',:'calc_project','CFG-EC-SOIL','soil',current_date,:'rule_lab');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type) VALUES
 ('f6020000-0000-4000-8000-000000000023','Specific Conductance','EC25','wet_chemistry','Physico-Chemical','f6020000-0000-4000-8000-000000000002',:'rule_lab','numeric'),
 ('f6020000-0000-4000-8000-000000000024','Total Dissolved Solids','TDS','wet_chemistry','Physico-Chemical','f6020000-0000-4000-8000-000000000002',:'rule_lab','numeric'),
 ('f6020000-0000-4000-8000-000000000030','Calcium','Ca','wet_chemistry','Physico-Chemical','f6020000-0000-4000-8000-000000000002',:'rule_lab','numeric'),
 ('f6020000-0000-4000-8000-000000000031','Magnesium','Mg','wet_chemistry','Physico-Chemical','f6020000-0000-4000-8000-000000000002',:'rule_lab','numeric'),
 ('f6020000-0000-4000-8000-000000000032','Total Hardness','TH','wet_chemistry','Physico-Chemical','f6020000-0000-4000-8000-000000000002',:'rule_lab','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f6020000-0000-4000-8000-000000000025','f6020000-0000-4000-8000-000000000023','seawater','f6020000-0000-4000-8000-000000000005','mS/cm',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000026','f6020000-0000-4000-8000-000000000024','seawater','f6020000-0000-4000-8000-000000000005','mg/L',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000027','f6020000-0000-4000-8000-000000000023','soil','f6020000-0000-4000-8000-000000000005','mS/cm',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000028','f6020000-0000-4000-8000-000000000024','soil','f6020000-0000-4000-8000-000000000005','mg/kg',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000033','f6020000-0000-4000-8000-000000000030','seawater','f6020000-0000-4000-8000-000000000005','ug/L',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000034','f6020000-0000-4000-8000-000000000031','seawater','f6020000-0000-4000-8000-000000000005','mg/L',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000035','f6020000-0000-4000-8000-000000000032','seawater','f6020000-0000-4000-8000-000000000005','mg/L as CaCO3',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000036','f6020000-0000-4000-8000-000000000030','soil','f6020000-0000-4000-8000-000000000005','mg/kg',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000037','f6020000-0000-4000-8000-000000000031','soil','f6020000-0000-4000-8000-000000000005','mg/kg',0,0,2,:'rule_lab'),
 ('f6020000-0000-4000-8000-000000000038','f6020000-0000-4000-8000-000000000032','soil','f6020000-0000-4000-8000-000000000005','mg/kg',0,0,2,:'rule_lab');
INSERT INTO public.results(sample_id,parameter_config_id,organization_id,status,entered_by,entered_value,canonical_value,entered_unit,canonical_unit,entered_at,is_below_mdl)
 SELECT s.id,c.id,:'rule_lab','draft',:'analyst',NULL,NULL,NULL,c.canonical_unit,NULL,false
 FROM public.samples s JOIN public.parameter_configs c ON c.matrix=s.matrix AND c.organization_id=s.organization_id
 JOIN (VALUES ('f6020000-0000-4000-8000-000000000025',1::numeric),('f6020000-0000-4000-8000-000000000026',600::numeric),
 ('f6020000-0000-4000-8000-000000000027',1::numeric),('f6020000-0000-4000-8000-000000000028',600::numeric),
 ('f6020000-0000-4000-8000-000000000033',40000::numeric),('f6020000-0000-4000-8000-000000000034',12::numeric),
 ('f6020000-0000-4000-8000-000000000035',150::numeric),('f6020000-0000-4000-8000-000000000036',40::numeric),
 ('f6020000-0000-4000-8000-000000000037',12::numeric),('f6020000-0000-4000-8000-000000000038',150::numeric)) v(config,amount) ON c.id=v.config::uuid
 WHERE s.project_id=:'calc_project'::uuid AND s.organization_id=:'rule_lab'::uuid;
COMMIT;
""",calc_project=project,water=water,soil=soil,rule_lab=lab,analyst=users['analyst'][0])

    def config():
        return json.loads(sql("SELECT coalesce((SELECT to_jsonb(c) FROM public.calculation_rule_configs c WHERE organization_id=:'rule_lab'::uuid AND rule_id='CALC_TDS_EC'),'null');",rule_lab=lab))
    def measured():
        return sql("""SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
 WHERE s.project_id=:'calc_project'::uuid AND r.organization_id=:'rule_lab'::uuid;""",calc_project=project,rule_lab=lab)
    check(len(json.loads(measured()))==10,'exact ten assigned records')
    with Browser() as analyst:
        sign_in(analyst,'analyst')
        analyst.go(ORIGIN+'/results/rule-chemistry?project='+project)
        for sample, values in [('CFG-EC-WATER',{'EC25':'1','TDS':'600','Ca':'40000','Mg':'12','TH':'150'}),
                               ('CFG-EC-SOIL',{'EC25':'1','TDS':'600','Ca':'40','Mg':'12','TH':'150'})]:
            for abbreviation, value in values.items():
                analyst.fill('input[aria-label="'+sample+' / '+abbreviation+'"]',value)
        analyst.button('Save All')
        def saved():
            records=json.loads(measured())
            expected={'f6020000-0000-4000-8000-000000000025':1,'f6020000-0000-4000-8000-000000000026':600,
              'f6020000-0000-4000-8000-000000000027':1,'f6020000-0000-4000-8000-000000000028':600,
              'f6020000-0000-4000-8000-000000000033':40000,'f6020000-0000-4000-8000-000000000034':12,
              'f6020000-0000-4000-8000-000000000035':150,'f6020000-0000-4000-8000-000000000036':40,
              'f6020000-0000-4000-8000-000000000037':12,'f6020000-0000-4000-8000-000000000038':150}
            return len(records)==10 and all(row['canonical_value']==expected.get(row['parameter_config_id'])
                and not row['is_calculated'] for row in records)
        wait_for(saved,'actual measured entry in both matrices persisted with no calculated substitution')
        analyst.expect_text('All changes saved')
    original=measured()
    card='[data-rule-id="CALC_TDS_EC"]'
    def set_profile(factor,initial=False):
        with Browser() as admin:
            sign_in(admin,'admin')
            admin.go(ORIGIN+'/config/calculations')
            admin.fill('input[aria-label="Search rules"]','CALC_TDS_EC')
            admin.expect_text('TDS from Conductivity')
            wait_for(lambda: config() and config()['enabled'],'calculation configuration available')
            admin.click("//div[@data-rule-id='CALC_TDS_EC']//button[normalize-space(.)='seawater']",using='xpath')
            ident=config()['id']
            values={'ec_factor_seawater':factor}
            if initial: values.update(ec_min_seawater='0',ec_max_seawater='2000',ec_tolerance_seawater='0.1')
            for key,value in values.items():
                field='[id="'+ident+'-'+key+'"]'
                wait_for(lambda: admin.command('POST','/execute/sync',{'args':[field,value],'script':
                  "const e=document.querySelector(arguments[0]);if(!e||e.disabled)return false;e.scrollIntoView({block:'center'});Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,arguments[1]);e.dispatchEvent(new Event('input',{bubbles:true}));return e.value===arguments[1];"}),'edit synthetic EC profile '+key)
            admin.button('Save Parameters')
            wait_for(lambda: config()['overrides'].get('ec_factor_seawater')==float(factor),'saved synthetic EC factor')
            check(config()['overrides'].get('ec_max_seawater')==2000 and config()['overrides'].get('ec_tolerance_seawater')==0.1,'range and tolerance retained')
    def preview(expected=None):
        with Browser() as analyst:
            sign_in(analyst,'analyst')
            analyst.go(ORIGIN+'/results/rule-chemistry?project='+project)
            analyst.expect_text('Automated Calculations')
            selector='[data-calculation-rule="CALC_TDS_EC"]'
            if expected is not None:
                wait_for(lambda: analyst.command('POST','/execute/sync',{'args':[selector,'CFG-EC-WATER',str(expected)],'script':
                  "const cards=[...document.querySelectorAll(arguments[0])];return cards.length===1&&cards[0].dataset.calculationSample===arguments[1]&&cards[0].innerText.includes(arguments[2]+' mg/L')&&cards[0].innerText.includes('Measured: 600 mg/L')&&cards[0].innerText.includes('CFG-EC-WATER')&&cards[0].innerText.includes('estimated');"}),'unit-converted water estimate and separate measured TDS; no soil estimate')
            else:
                analyst.expect_text('Why calculations were withheld')
                analyst.click("//summary[contains(.,'Why calculations were withheld')]",using='xpath')
                analyst.expect_text('CALC_TDS_EC: disabled')
                check(analyst.command('POST','/execute/sync',{'args':[selector],'script':'return document.querySelectorAll(arguments[0]).length===0;'}),'disabled rule produces no estimate')
            hardness='[data-calculation-rule="CALC_TH"]'
            wait_for(lambda: analyst.command('POST','/execute/sync',{'args':[hardness],'script':
              "const cards=[...document.querySelectorAll(arguments[0])];return cards.length===1&&cards[0].dataset.calculationSample==='CFG-EC-WATER'&&cards[0].innerText.includes('149.3 mg/L as CaCO₃')&&cards[0].innerText.includes('Measured: 150 mg/L as CaCO3')&&cards[0].innerText.includes('calculated');"}),'separate measured hardness and normalized calcium calculation only for water')
            check(measured()==original,'previews never alter measured data')
    set_profile('0.5',initial=True)
    preview(500)
    set_profile('0.65')
    preview(650)
    with Browser() as admin:
        sign_in(admin,'admin')
        admin.go(ORIGIN+'/config/calculations')
        admin.fill('input[aria-label="Search rules"]','CALC_TDS_EC')
        admin.expect_text('TDS from Conductivity')
        admin.click(card+' [role="switch"]')
        wait_for(lambda: config()['enabled'] is False,'calculation disabled by admin')
    preview()
    check(sql("""SELECT count(*) FROM public.audit_logs WHERE entity_type='calculation_rule_configs' AND entity_id=:'config_id'::uuid
 AND organization_id=:'rule_lab'::uuid AND action='update' AND user_id=:'admin'::uuid AND created_at IS NOT NULL;""",
        config_id=config()['id'],rule_lab=lab,admin=users['admin'][0])=='3','both factor saves and toggle retain administrator actor/time')
    print('CFG-17/CALC-04/05/06: actual synthetic profile save/change and disable; normalized conductivity, separate measured TDS, soil withheld and measured database records unchanged.',flush=True)

if __name__ == '__main__':
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit('Local flag browser failed: ' + str(exc) + ' at ' + exc.operation)
    except Exception as exc:
        raise SystemExit('Local flag verification failed: ' + type(exc).__name__)
