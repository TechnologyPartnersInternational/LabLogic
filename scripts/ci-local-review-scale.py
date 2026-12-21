#!/usr/bin/env python3
"""REV-15: exercise a 100-sample, 40-parameter review through real browsers.
Only disposable CI. Report observed timings, not a laboratory-approved SLA.
"""
import json
import os
import re
import subprocess
import threading
import time
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, ProxyHandler, HTTPRedirectHandler
from ci_local_webdriver import Browser, DriverError, ORIGIN, wait_for


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def check(condition, label):
    if not condition:
        raise AssertionError(label)


def profile_failed_transition(sql, actors, role, before, after):
    # Diagnostic only, on the same isolated synthetic fixture. Neither the
    # extra time budget nor the direct SQL route is available to app users.
    print(f"REV-15 profiling {role} after a fully rolled-back request", flush=True)
    try:
        profile = sql(r"""
BEGIN;
SET LOCAL statement_timeout='150s';
SET LOCAL track_functions='all';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'actor','role','authenticated')::text,true);
SELECT public.lock_project_for_review_confirmation(:'actor'::uuid,
 'f3504000-0000-4000-8000-000000000001','f3504000-0000-4000-8000-000000000004',:'before'::public.result_status);
SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at))::text AS diagnostic_items
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 WHERE s.project_id='f3504000-0000-4000-8000-000000000004'
 AND r.organization_id='f3504000-0000-4000-8000-000000000001' AND r.status=:'before'::public.result_status
\gset
\echo REV-15 selected evidence profile
EXPLAIN (ANALYZE, BUFFERS, TIMING ON, SUMMARY ON)
WITH selected AS (
 SELECT x.id,(row_number() OVER(ORDER BY x.id)-1)/200 AS batch
 FROM jsonb_to_recordset(:'diagnostic_items'::jsonb) AS x(id uuid)
), chunks AS (
 SELECT array_agg(id ORDER BY id) AS ids FROM selected GROUP BY batch
)
SELECT e.* FROM chunks c CROSS JOIN LATERAL public.review_result_evidence_for_actor(:'actor'::uuid,
 'f3504000-0000-4000-8000-000000000001','f3504000-0000-4000-8000-000000000004',c.ids) e;
\echo REV-15 direct transition plan and per-trigger timings
EXPLAIN (ANALYZE, BUFFERS, TIMING ON, SUMMARY ON)
UPDATE public.results r SET status=:'after'::public.result_status,rejection_reason=r.rejection_reason
 FROM jsonb_to_recordset(:'diagnostic_items'::jsonb) AS i(id uuid,"expectedUpdatedAt" timestamptz,reason text), public.samples s
 WHERE r.id=i.id AND r.organization_id='f3504000-0000-4000-8000-000000000001'
 AND r.status=:'before'::public.result_status AND r.updated_at=i."expectedUpdatedAt"
 AND s.id=r.sample_id AND s.organization_id=r.organization_id AND s.project_id='f3504000-0000-4000-8000-000000000004';
RESET ROLE;
SELECT funcname,calls,round(total_time::numeric,2),round(self_time::numeric,2)
 FROM pg_stat_xact_user_functions WHERE schemaname='public' AND calls>0
 ORDER BY self_time DESC LIMIT 25;
ROLLBACK;
BEGIN;
SET LOCAL statement_timeout='150s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'actor','role','authenticated')::text,true);
SELECT public.lock_project_for_review_confirmation(:'actor'::uuid,
 'f3504000-0000-4000-8000-000000000001','f3504000-0000-4000-8000-000000000004',:'before'::public.result_status);
WITH samples AS (
 SELECT s.id,s.status::text AS status,s.matrix::text AS matrix FROM public.samples s
 WHERE s.project_id='f3504000-0000-4000-8000-000000000004'
 AND s.organization_id='f3504000-0000-4000-8000-000000000001'
), results AS (
 SELECT r.id,r.sample_id,r.updated_at,r.status::text AS status,r.entered_value,r.entered_by,r.reviewed_by,r.parameter_config_id
 FROM public.results r JOIN samples s ON s.id=r.sample_id
 WHERE r.organization_id='f3504000-0000-4000-8000-000000000001'
), selected AS (
 SELECT r.id,r.updated_at,(row_number() OVER(ORDER BY r.id)-1)/200 AS batch
 FROM results r WHERE r.status=:'before'
), chunks AS (
 SELECT array_agg(id ORDER BY id) AS ids FROM selected GROUP BY batch
), evidence AS (
 SELECT e.* FROM chunks c CROSS JOIN LATERAL public.review_result_evidence_for_actor(:'actor'::uuid,
 'f3504000-0000-4000-8000-000000000001','f3504000-0000-4000-8000-000000000004',c.ids) e
)
SELECT (SELECT jsonb_agg(jsonb_build_object('id',id,'expectedUpdatedAt',updated_at)) FROM selected)::text AS full_items,
 jsonb_build_object('samples',(SELECT jsonb_agg(to_jsonb(s)) FROM samples s),
 'results',(SELECT jsonb_agg(to_jsonb(r)) FROM results r),
 'evidence',(SELECT jsonb_agg(to_jsonb(e)) FROM evidence e))::text AS full_snapshot
\gset
\echo REV-15 complete confirmed RPC profile (synthetic snapshot, rolled back)
\timing on
SELECT public.approve_confirmed_review_for_actor(:'actor'::uuid,
 'f3504000-0000-4000-8000-000000000001','f3504000-0000-4000-8000-000000000004',
 :'before'::public.result_status,:'full_items'::jsonb,:'full_snapshot'::jsonb);
ROLLBACK;
\timing off
""", {"actor": actors[role], "before": before, "after": after})
        print(profile, flush=True)
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        # Keep any completed plan even if a later diagnostic statement times out.
        partial = exc.output
        if isinstance(partial, bytes):
            partial = partial.decode("utf-8", errors="replace")
        if partial:
            print(partial, flush=True)
        print("REV-15 rollback-only profiler did not complete: " + type(exc).__name__, flush=True)


def main():
    check(os.environ.get("CI") == os.environ.get("GITHUB_ACTIONS") == "true", "CI only")
    status = json.loads(subprocess.check_output(["supabase", "status", "-o", "json"], stderr=subprocess.DEVNULL))
    api = status["API_URL"].rstrip("/")
    p = urlsplit(api)
    check(p.scheme == "http" and p.hostname in ("127.0.0.1", "localhost")
          and p.port and not p.username and not p.password, "local API only")
    key = status.get("ANON_KEY") or status["PUBLISHABLE_KEY"]
    opener = build_opener(ProxyHandler({}), NoRedirect())
    password = "ci-scale-review-Only-9z!"
    emails = {role: "ci-scale-" + role + "@lablogic.test" for role in ("admin", "analyst", "supervisor", "qa")}
    actors = {}
    with open("supabase/config.toml") as config:
        m = re.search(r'^project_id = "([a-zA-Z0-9_-]+)"$', config.read(), re.M)
    check(m is not None, "local database container")
    container = "supabase_db_" + m.group(1)
    command = ["docker", "exec", "-i", container, "sh", "-c",
               'set -eu; export PGPASSWORD="$POSTGRES_PASSWORD"; exec "$@"', "sh",
               "psql", "-X", "-w", "-h", "/var/run/postgresql", "-U", "supabase_admin",
               "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-qAt"]

    def sql(source, variables=None, timeout=240):
        args = command.copy()
        for name, value in (variables or {}).items():
            args.extend(["-v", name + "=" + value])
        return subprocess.check_output(args, input=source, text=True, timeout=timeout).strip()

    def observe_review(stop, observations):
        # Observe the real API backend, not the subsequent warm psql replay.
        # CI is isolated above. Never emit the query, arguments, JWT or values.
        statement = """
SELECT coalesce(jsonb_agg(jsonb_build_object(
 'pid',pid,'age_ms',round(extract(epoch FROM (clock_timestamp()-query_start))*1000),
 'wait_type',wait_event_type,'wait_event',wait_event,
 'blocker_count',cardinality(pg_blocking_pids(pid))
)), '[]'::jsonb)
FROM pg_stat_activity
WHERE pid<>pg_backend_pid() AND backend_type='client backend'
 AND state='active' AND query LIKE '%approve_confirmed_review_for_actor%';
"""
        for _ in range(120):
            if stop.wait(0.75):
                return
            try:
                rows = json.loads(sql(statement, timeout=2))
                if rows:
                    observations.append(rows)
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired, ValueError) as exc:
                observations.append({"observer_error": type(exc).__name__})
                return

    check(sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == "1",
          "disposable CI registration fixture required")

    for role, email in emails.items():
        req = Request(api + "/auth/v1/signup",
                      data=json.dumps({"email": email, "password": password}).encode(),
                      headers={"apikey": key, "Content-Type": "application/json"})
        try:
            with opener.open(req, timeout=20) as response:
                data = json.loads(response.read())
        except HTTPError as exc:
            raise AssertionError("synthetic signup failed: " + str(exc.code)) from None
        actor = (data.get("user") or data).get("id")
        check(isinstance(actor, str) and re.fullmatch(r"[0-9a-f-]{36}", actor), "synthetic actor")
        actors[role] = actor
    check(len(set(actors.values())) == 4, "independent role identities")

    # Seed only catalogue, project, and measured drafts. The analyst must
    # actually submit and both independent browser sessions must authorize.
    sql("""
BEGIN;
SET LOCAL statement_timeout='180s';
INSERT INTO public.organizations(id,name,slug) VALUES ('f3504000-0000-4000-8000-000000000001','CI Scale Review Lab','ci-scale-review');
UPDATE public.profiles SET organization_id='f3504000-0000-4000-8000-000000000001',
 full_name=CASE id WHEN :'admin'::uuid THEN 'Scale Release Officer'
 WHEN :'analyst'::uuid THEN 'Scale Analyst' WHEN :'supervisor'::uuid THEN 'Scale Supervisor'
 WHEN :'qa'::uuid THEN 'Scale QA' END,has_completed_tour=true
 WHERE id IN (:'admin'::uuid,:'analyst'::uuid,:'supervisor'::uuid,:'qa'::uuid);
INSERT INTO public.departments(id,name,slug,organization_id) VALUES
 ('f3504000-0000-4000-8000-000000000002','Scale Chemistry','scale-chemistry','f3504000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 (:'admin','admin',NULL,'f3504000-0000-4000-8000-000000000001'),
 (:'analyst','wet_chemistry_analyst','f3504000-0000-4000-8000-000000000002','f3504000-0000-4000-8000-000000000001'),
 (:'supervisor','lab_supervisor','f3504000-0000-4000-8000-000000000002','f3504000-0000-4000-8000-000000000001'),
 (:'qa','qa_officer',NULL,'f3504000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES
 ('f3504000-0000-4000-8000-000000000003','CI Scale Client','f3504000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 ('f3504000-0000-4000-8000-000000000004','CI-SCALE-4000','CI Scale Review Project','f3504000-0000-4000-8000-000000000003','f3504000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f3504000-0000-4000-8000-000000000005','CI-SCALE-M','Synthetic scale method','EPA','f3504000-0000-4000-8000-000000000001');
INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id)
 SELECT 'f3504000-0000-4000-8000-000000000004','SCALE-'||lpad(i::text,3,'0'),'surface_water',current_date,'f3504000-0000-4000-8000-000000000001' FROM generate_series(1,100) i;
INSERT INTO public.parameters(name,abbreviation,lab_section,analyte_group,department_id,organization_id)
 SELECT 'Synthetic scale parameter '||i,'SP'||i,'wet_chemistry','Physico-Chemical','f3504000-0000-4000-8000-000000000002','f3504000-0000-4000-8000-000000000001' FROM generate_series(1,40) i;
INSERT INTO public.parameter_configs(parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id)
 SELECT id,'surface_water','f3504000-0000-4000-8000-000000000005','mg/L',0.1,0.5,1,organization_id
 FROM public.parameters WHERE organization_id='f3504000-0000-4000-8000-000000000001';
INSERT INTO public.results(sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl)
 SELECT s.id,c.id,:'analyst',s.organization_id,'draft','1.2',1.2,'mg/L','mg/L',false
 FROM public.samples s CROSS JOIN public.parameter_configs c
 WHERE s.project_id='f3504000-0000-4000-8000-000000000004' AND c.organization_id=s.organization_id;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'analyst','role','authenticated')::text,true);
UPDATE public.results SET status='pending_review' WHERE organization_id='f3504000-0000-4000-8000-000000000001';
COMMIT;
""", actors)

    def count(stage):
        check(stage in ("pending_review", "reviewed", "approved"), "expected stage")
        return sql("SELECT count(*) FROM public.results WHERE organization_id='f3504000-0000-4000-8000-000000000001' AND status='" + stage + "';")

    check(count("pending_review") == "4000", "all synthetic results submitted")

    def authorize(role, before, after, button):
        with Browser() as browser:
            browser.go(ORIGIN + "/auth")
            browser.fill("#login-email", emails[role])
            browser.fill("#login-password", password)
            browser.button("Sign In")
            wait_for(lambda: browser.path() != "/auth", "authenticated role sign-in", seconds=60)
            browser.go(ORIGIN + "/review")
            browser.expect_text("CI Scale Review Project")
            browser.click("//tr[.//span[normalize-space(.)='CI Scale Review Project']]//button[normalize-space(.)='Open review']", "xpath")
            start = time.monotonic()
            wait_for(lambda: "Select eligible (4000)" in browser.text()
                     and "Page 1 of 10" in browser.text(), "complete 4000-result grid", seconds=90)
            load_time = time.monotonic() - start
            browser.expect_text("100 samples")
            browser.expect_text("4000 results")
            # Pagination bounds mounted cells; row selection persists off page.
            rows = browser.command("POST", "/execute/sync",
                                   {"script": "return document.querySelectorAll('table[aria-label=\"Project results\"] tbody tr').length", "args": []})
            check(rows == 10, "exact 10 mounted sample rows")
            browser.button("Next samples")
            browser.expect_text("Page 2 of 10")
            browser.click('input[aria-label^="Select row "]')
            browser.expect_text("Clear (40)")
            browser.button("Previous samples")
            browser.expect_text("Clear (40)")
            browser.button("Select eligible (4000)")
            browser.expect_text("Clear (4000)")
            browser.button(button)
            browser.expect_text("Authorize 4000 selected results.")
            browser.expect_text("100 complete samples, 0 incomplete samples.")
            check(count(before) == "4000", "confirmation did not mutate results")
            # Capture only status/SQLSTATE from the loopback approval request,
            # never response bodies, authentication headers or analytical values.
            browser.command("POST", "/execute/sync", {"args": [], "script": """
              window.__reviewProbe = [];
              const original = Response.prototype.text;
              Response.prototype.text = async function (...args) {
                const value = await original.apply(this, args);
                const url = new URL(this.url || location.href);
                if (['127.0.0.1', 'localhost'].includes(url.hostname) &&
                    url.pathname.endsWith('/rpc/approve_confirmed_review_for_actor')) {
                  let code = null;
                  try { const parsed = JSON.parse(value);
                        if (typeof parsed?.code === 'string' &&
                            /^[A-Z0-9]{5}$/.test(parsed.code)) code = parsed.code; } catch {}
                  window.__reviewProbe.push({status: this.status, code});
                }
                return value;
              };
            """})
            def settled():
                body = browser.text()
                if "No results pending review" in body:
                    return "success"
                if ("Review batch failed or acknowledgement was lost" in body
                    or "Review data changed or could not be refreshed" in body
                    or "Complete review data and evidence could not be verified" in body):
                    return "refused"
                return None

            outcome = "timeout"
            stop = threading.Event()
            observations = []
            observer = threading.Thread(target=observe_review, args=(stop, observations), daemon=True)
            observer.start()
            start = time.monotonic()
            try:
                browser.button("Confirm approval")
                try:
                    outcome = wait_for(settled, "actual review mutation and grid refresh", seconds=120)
                except AssertionError:
                    pass
                action_time = time.monotonic() - start
            finally:
                stop.set()
                observer.join(timeout=3)
            if outcome != "success":
                print("REV-15 live API wait samples: " + json.dumps(list(observations)), flush=True)
            probe = browser.command("POST", "/execute/sync", {"args": [], "script": """
              return {responses: window.__reviewProbe,
                requests: performance.getEntriesByType('resource')
                  .filter(e => e.name.includes('/rpc/approve_confirmed_review_for_actor'))
                  .map(e => ({durationMs: Math.round(e.duration), status: e.responseStatus || null}))};
            """})
            before_count, after_count = count(before), count(after)
            print(f"REV-15 {role}: outcome={outcome} after {action_time:.2f}s; "
                  f"before={before_count}, after={after_count}; approval probe={json.dumps(probe)}", flush=True)
            if outcome != "success" and before_count == "4000" and after_count == "0":
                profile_failed_transition(sql, actors, role, before, after)
                check(count(before) == "4000" and count(after) == "0", "diagnostic rolled back")
            check(outcome == "success", "actual review mutation and grid refresh: " + outcome)
            check(count(after) == "4000" and count(before) == "0", "exact committed transition")
            print(f"REV-15 {role}: 4000-result grid loaded in {load_time:.2f}s; authorization and refresh in {action_time:.2f}s.", flush=True)

    authorize("supervisor", "pending_review", "reviewed", "Approve Selected for QA")
    authorize("qa", "reviewed", "approved", "Final Approve Selected")
    evidence = sql("""
SELECT count(*) FROM public.results r
 JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.organization_id=r.organization_id
 AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
 WHERE r.organization_id='f3504000-0000-4000-8000-000000000001' AND r.status='approved'
 AND r.entered_by=:'analyst'::uuid AND r.reviewed_by=:'supervisor'::uuid AND r.approved_by=:'qa'::uuid
 AND r.canonical_value=1.2;
""", actors)
    check(evidence == "4000", "exact independent approval evidence for all measured results")
    # Each row must retain precisely its own approval-time configuration and
    # analytical evidence, including optional and null-valued fields.
    snapshot_matches = sql("""
SELECT count(*) FROM public.results r
 JOIN public.result_approval_snapshots a ON a.result_id=r.id
   AND a.organization_id=r.organization_id AND a.approved_at=r.approved_at
   AND a.approved_by=r.approved_by AND a.sample_id=r.sample_id
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=r.organization_id
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=r.organization_id
 JOIN public.methods m ON m.id=c.method_id AND m.organization_id=r.organization_id
 JOIN public.profiles approver ON approver.id=r.approved_by AND approver.organization_id=r.organization_id
 WHERE r.organization_id='f3504000-0000-4000-8000-000000000001' AND r.status='approved'
 AND a.approver_name IS NOT DISTINCT FROM nullif(btrim(approver.full_name),'')
 AND a.metadata = jsonb_build_object(
    'parameter_config_id', c.id, 'parameter_id', p.id, 'method_id', m.id,
    'config_updated_at', c.updated_at, 'matrix', c.matrix,
    'canonical_unit', c.canonical_unit, 'mdl', c.mdl, 'loq', c.loq,
    'decimal_places', c.decimal_places, 'report_below_mdl_as', c.report_below_mdl_as,
    'parameter_name', p.name, 'parameter_abbr', p.abbreviation,
    'lab_section', p.lab_section, 'analyte_group', p.analyte_group,
    'method_code', m.code, 'method_name', m.name
  )
 AND a.analytical_value = jsonb_build_object(
      'entered_value', r.entered_value, 'entered_unit', r.entered_unit,
      'canonical_value', r.canonical_value, 'canonical_unit', r.canonical_unit,
      'is_below_mdl', r.is_below_mdl, 'qualifier', r.qualifier,
      'is_calculated', r.is_calculated, 'calculation_provenance_id', r.calculation_provenance_id, 'entered_by', r.entered_by,
      'entered_at', r.entered_at, 'analysis_date', r.analysis_date, 'batch_id', r.batch_id, 'instrument_id', r.instrument_id, 'draft_edit_reason', r.draft_edit_reason, 'draft_edit_number', r.draft_edit_number, 'draft_handover_history', r.draft_handover_history, 'submission_warning_explanation', r.submission_warning_explanation, 'reviewed_by', r.reviewed_by,
      'reviewed_at', r.reviewed_at, 'revision_number', r.revision_number
    );
""")
    check(snapshot_matches == "4000", "exact catalogue and analytical JSON for every approved result")
    check(sql("SELECT count(*) FROM public.samples WHERE project_id='f3504000-0000-4000-8000-000000000004' AND status='completed';") == "100",
          "all sample completion states derived without reports page")
    # Each result must retain its own audit and inbox evidence after batching.
    # Verify exact recipients/actors and total rows, not merely visible inbox counts.
    evidence_counts = sql("""
WITH lab_results AS (
 SELECT id FROM public.results WHERE organization_id='f3504000-0000-4000-8000-000000000001'
), audit AS (
 SELECT count(*) AS total,
   count(*) FILTER (WHERE a.user_id=:'analyst'::uuid AND a.previous_value->>'status'='draft'
     AND a.new_value->>'status'='pending_review' AND a.actor_source='authenticated') AS submitted,
   count(*) FILTER (WHERE a.user_id=:'supervisor'::uuid AND a.previous_value->>'status'='pending_review'
     AND a.new_value->>'status'='reviewed' AND a.new_value->>'reviewed_by'=:'supervisor'
     AND a.actor_source='authenticated') AS reviewed,
   count(*) FILTER (WHERE a.user_id=:'qa'::uuid AND a.previous_value->>'status'='reviewed'
     AND a.new_value->>'status'='approved' AND a.new_value->>'approved_by'=:'qa'
     AND a.actor_source='authenticated') AS approved,
   count(DISTINCT (a.entity_id,a.user_id)) AS distinct_events
 FROM public.audit_logs a JOIN lab_results r ON r.id=a.entity_id
 WHERE a.entity_type='results' AND a.action='update'
   AND a.organization_id='f3504000-0000-4000-8000-000000000001'
), notices AS (
 SELECT count(*) AS total,
   count(*) FILTER (WHERE n.user_id=:'supervisor'::uuid AND n.source_user_id=:'analyst'::uuid
     AND n.title='Result awaiting review' AND n.link='/review' AND n.type='info') AS submission,
   count(*) FILTER (WHERE n.user_id=:'qa'::uuid AND n.source_user_id=:'supervisor'::uuid
     AND n.title='Result awaiting QA approval' AND n.link='/review' AND n.type='info') AS qa_review,
   count(*) FILTER (WHERE n.user_id=:'analyst'::uuid AND n.source_user_id=:'supervisor'::uuid
     AND n.title='Result Reviewed' AND n.link='/results' AND n.type='info') AS analyst_review,
   count(*) FILTER (WHERE n.user_id=:'analyst'::uuid AND n.source_user_id=:'qa'::uuid
     AND n.title='Result Approved' AND n.link='/results' AND n.type='success') AS analyst_approval,
   count(*) FILTER (WHERE n.user_id=:'admin'::uuid AND n.source_user_id=:'qa'::uuid
     AND n.title='Result Approved' AND n.link='/reports' AND n.type='success') AS admin_approval,
   count(DISTINCT (n.entity_id,n.user_id,n.title)) AS distinct_notices
 FROM public.notifications n JOIN lab_results r ON r.id=n.entity_id
 WHERE n.entity_type='result'
)
SELECT audit.total,audit.submitted,audit.reviewed,audit.approved,audit.distinct_events,
 notices.total,notices.submission,notices.qa_review,notices.analyst_review,
 notices.analyst_approval,notices.admin_approval,notices.distinct_notices
FROM audit CROSS JOIN notices;
""", actors)
    check(evidence_counts == "12000|4000|4000|4000|12000|20000|4000|4000|4000|4000|4000|20000",
          "exact per-result audit and addressed workflow notification evidence: " + evidence_counts)
    print("REV-15 retained 12000 individual audited transitions and 20000 exact recipient notices.", flush=True)
    print("REV-15 browser load, cross-page selection, both actual authorizations and exact 4000 immutable snapshots verified. No staff SLA acceptance claimed.", flush=True)


if __name__ == "__main__":
    try:
        main()
    except AssertionError as exc:
        raise SystemExit(str(exc))
    except DriverError as exc:
        raise SystemExit("Local review browser failed: " + str(exc) + " at " + exc.operation)
    except Exception as exc:
        raise SystemExit("Local review verification failed: " + type(exc).__name__)
