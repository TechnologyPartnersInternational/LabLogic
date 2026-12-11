# LL-03 first slice (#17, #19, #26)

The parameter table previously selected the first configuration irrespective of matrix. It now displays all loaded configurations and flags multiple methods rather than choosing one silently. The create hook rejects another parameter/matrix combination, but this client check is not concurrency-safe or an API boundary; the existing DB uniqueness constraint remains per parameter/matrix/method until reviewed duplicate remediation. Query pagination beyond the server row limit is still needed.

No generic MDL/LOQ or reporting units are prefilled. Blank optional bounds remain NULL. Explicit zero is permitted. The numeric(12,6) storage precision is enforced in the UI. Legacy generic water can be edited but is not offered for creation. No SOP or method assignment is invented.

The proposed migration constrains future writes without rewriting historical data (NOT VALID). It checks parent ownership and guards configurations referenced by results. Verify locking and concurrent assignment on isolated PostgreSQL before merge. This does not freeze parent parameter/method descriptions or certificates; controlled versioning and reporting snapshots remain LL-07. The UI and migration must be tested together in an isolated database, never live data.

Before release inventory legacy invalid rows, duplicate parameter/matrix groups, inconsistent parent references and invalid starter rows. New laboratory registration must pass; invalid starter rows could prevent template copying. No automatic deletion, selection or remapping. Do not deploy until acceptance.

The standalone helper passed strict TypeScript and 18 independent Node assertions; repository test cases and DB fixtures are included but full build/browser/pgTAP are outstanding. Further scope: multiple matrix creation, marine/brackish/effluent/dust end-to-end matrix support, departmental templates, reference client result, configuration revision workflow, laboratory branding.
