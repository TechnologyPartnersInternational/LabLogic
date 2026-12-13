# LL-09 — Pilot verification and acceptance protocol (#47, #9, #38, #56)

Status: protocol prepared, no pilot acceptance claimed. Use only synthetic fixtures and a disposable local Supabase or a separately verified non-production project. A Git branch or Vercel preview does not prove database isolation.

## Gate 0 — isolation and reproducibility

- Record exact Git SHA, migration list, test date, Node version and pinned Supabase CLI version. Do not use a linked live project. Run `supabase db reset --local` only after verifying a local stack; never run remote reset or push.
- Verify the app API URL, auth endpoint, storage and edge-function endpoint all point to the isolated project. Check browser network requests and CSP. Use local mail capture or stub invitation delivery; no real client addresses. Stop on any live endpoint.
- Install locked dependencies (`npm ci`), run `npx tsc --noEmit -p tsconfig.app.json`, `npm test`, `npm run build`, `npm run lint`, replay migrations, `supabase test db`, registration/sign-in smoke test. Record actual failures separately from unexecuted checks. Use the same candidate SHA for frontend and DB.
- Hosting owner verifies VITE_SUPABASE_PROJECT_ID, VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY for Lovable and Vercel before #56 integration; preview variables must not target production. Verify development deployment suppression and branch protections without weakening CI.

## Gate 1 — synthetic roles and access (SET-04, #9, #13, #14, #15)

Create laboratories A and B, each with distinct synthetic client, project, sample and parameter identifiers. A: separate administrator, supervisor, QA officer and analysts for wet chemistry, instrumentation and microbiology; add an analyst and supervisor in a custom department. B: administrator and analyst. Keep test identities distinct for separation of duties. Sign in as each user; record expected versus actual navigation and role. Attempt cross-lab reads/writes through REST (not merely hidden UI), including guessed IDs, reports, audit logs, storage, RPCs and notifications. Verify unauthorized calls cannot read or mutate the other lab; verify authorized own-lab operations still work. Test department mismatch, direct approval bypass, self-review, self-approval, forged actors and editing/deleting approved results. Record HTTP/SQL status and before/after row counts without retaining credentials.

## Gate 2 — full workflow (E2E-01, #17–40)

Use a synthetic client and a three-department project with freshwater, brackish water, seawater and soil samples. Assign explicit matrix-specific methods and limits. Record the test plan and expected values independently of LabLogic. Include measured zero, ND, below MDL, below LOQ, a valid microbiological count and a malformed import row. Include an independently calculated TDS estimate with an explicit factor and a measured TDS result; use method-approved reference values and units. Verify measured/derived provenance and nitrogen reporting convention. Register and submit samples; enter/import results, review, approve, release, export. Compare certificate values, qualifiers, units, method, limits and expected rows to reference; verify missing/blank/unapproved results and samples without assigned tests block release through UI and direct API. Verify calculated values persist into review and report, not just screen display. Compare fixed authorizer, issue date, number, version and preserved issued copy across re-export. Exercise >1,000-row retrieval using synthetic fixtures and ensure exact counts.

## Gate 3 — rejection, concurrency, amendment (E2E-02, #27, #37, #38)

Supervisor rejects with reason; analyst corrects input; verify derived result refresh and provenance; QA rejects; analyst corrects again; independent review and approval. Verify audit events, actor identity, notifications and status consistency. Run two sessions against the same synthetic draft/release: check stale edits, atomic batch errors and concurrent release/result mutation. Verify direct release API rejects incomplete results; verify a second release cannot alter release identity/date/notes. Test approved correction via controlled amendment when implemented; original certificate remains reproducible. Mark unavailable features BLOCKED, never PASS.

## Gate 4 — staff dry run (E2E-05, UX-07)

Provide role-specific synthetic accounts, reference dataset and expected certificate to lab staff. Participants complete their own tasks without developer assistance. Record time by role and compare with the current paper/spreadsheet workflow, noting errors and assistance. QA and laboratory manager sign off each acceptance check, including scientific methods and reporting policies. Use synthetic data for evidence attachments. Retain unresolved issue IDs with responsible owner and retest SHA.

## Evidence record

For each check capture: check ID; issue; candidate SHA; environment identifier (no credentials); role and synthetic fixture; expected outcome; observed outcome; PASS/FAIL/BLOCKED/NOT RUN; evidence location; reviewer/date. A passing automated test alone is not staff acceptance. Do not close #47 or declare all nine packages accepted until all critical checks and staff sign-off are evidenced. Do not promote staging to main as part of the pilot.
