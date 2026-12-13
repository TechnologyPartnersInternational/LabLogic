# LL-01/02/03/04/08: analytical read integrity

Issues #9, #17, #27, #33, #54. Scope result reads and project sample reads to the authenticated laboratory and cache identity. Page visible rows by stable keys and exact counts, chunk sample IDs, and page the main configuration list. The entry grid blocks incomplete/error responses, missing catalogue links and duplicate cells instead of silently dropping analytical inputs. Existing optimistic draft-save guards remain authoritative.

Evidence: standalone strict TypeScript compilation and 13 synthetic assertions for identity and grid integrity. Existing readReportPages tests cover pagination; full application compilation and isolated database/RLS tests remain required. Counts are of **visible** rows only; these reads do not bypass departmental RLS or establish a transaction snapshot. They are a prerequisite for safe calculated-result persistence, not persistence itself. No database changes.
