# LL-05: QC arithmetic slice (issue #23)

This module provides pure arithmetic for duplicate RPD, matrix spike recovery and quantified blanks. It is not a complete QC workflow and does not yet affect result entry, approval or certificates.

- RPD = 100 × absolute difference / mean of the two nonnegative quantified concentrations. Two zero results are undefined for RPD. No universal acceptance limit is assumed.
- Matrix spike recovery = 100 × (spiked − native) / added concentration, with all concentrations on the same reporting basis. A negative recovery is preserved rather than clamped.
- A quantified blank is compared against an explicit maximum. Censored blanks, non-detect pairs, near-LOQ policies and absolute-difference alternatives require an approved laboratory SOP.
- Missing or invalid acceptance limits yield not_assessed, never pass. Synthetic test limits are examples only.

Before application integration, persist explicit QC-to-parent sample relationships and verified spike addition/basis; authorize those relationships within the laboratory and verify project/batch, matrix, analyte, method, units and QC type. The helper checks distinct sample IDs, equal parameter-config IDs and units, but these checks alone cannot establish a valid analytical pairing. Normalize values explicitly upstream. Record SOP/version, limits, inputs and assessment evidence, and invalidate on source changes. Obtain laboratory decisions under #46 before using these checks as approval gates.

Verification: standalone strict TypeScript compile and 22 synthetic Node assertions passed on the helper; the Vitest and application suites remain to be run at the integration milestone. Issue #23 remains open.
