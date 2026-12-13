# LL-07 — Report export integrity (#39, #40)

Matrix exports previously overwrote duplicate sample/parameter cells and took column metadata from the first result. A shared preflight now rejects ambiguous columns or cells, missing metadata and duplicate sample labels. Mixed-method or mixed-limit projects need a matrix-specific renderer or a reviewed long-form format, not guessed values. Missing approved-result metadata is not substituted with zero.

Exports remain explicitly unissued working copies, not certificates. PDF/Excel no longer present today's date as an issue date; recorded release attribution is shown separately from a certificate signature. CSV retains its analytical matrix structure, with WORKING_COPY filenames. The export action refreshes approved data first. Stored immutable PDFs, versioning, signature policy and authoritative configuration snapshots remain outstanding.

Standalone strict TypeScript compilation and 17 synthetic assertions passed for the preflight helper. Full frontend build, rendering tests and database migration replay remain pending. No issue closure is implied.
