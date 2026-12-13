# LL-04 — Atomic measured draft saves (#27, #28)

Save All and spreadsheet import use one invoker RPC, not parallel row updates. The existing tenant RLS, draft workflow, audit and project release triggers remain authoritative. Versions are captured at first edit or upload preview, not refreshed before saving. An unavailable, stale or noneditable row aborts the whole batch. A lost network response remains ambiguous; verify persisted values before retrying. Batches above 5000 entries are rejected rather than split.

Acceptance: replay migrations on an isolated database; run result_workflow.test.sql; simulate competing sessions, interrupted responses, background refetch and imports. Browser unload warning covers reload/close; internal SPA navigation and draft correction by another analyst are separate outstanding requirements. Submission/review transitions still use their existing path. Calculated-result persistence is not implemented by this measured-entry RPC; it needs an independently reviewed provenance and recomputation workflow.

Tests added but not executed against a database in this development session.
