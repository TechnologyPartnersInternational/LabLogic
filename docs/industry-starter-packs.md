# Multi-industry laboratory starter packs (#99)

The existing environmental catalogue remains intact. Industry catalogue data is version-controlled in
`src/data/industryStarterPacks.json`; `node scripts/generate-industry-catalogues.mjs` regenerates
the additive reference migration and `--check` compares it byte for byte.

| Catalogue | Matrices | Matrix/test reference associations |
| --- | ---: | ---: |
| Environmental (preserved) | 12 | 664 |
| Petroleum & Petrochemical | 12 | 218 |
| Food & Beverage | 10 | 233 |
| Agricultural | 7 | 123 |
| Construction & Geotechnical | 9 | 65 |
| Total | 50 | 1,303 |

## Installation and operation
- During registration, choose one or several packs. The first selection is the primary industry; no accreditation claim is made.
- Administrators of existing laboratories can select **Configuration → Parameter Library → Starter Packs** to install or repair packs without overwriting any laboratory-owned methods, configuration limits, or results.
- Select a matrix in the library to see reference tests. Configure the method, units, reporting basis and applicable detection/quantitation limits before assigning tests to samples. Qualitative test portions must be established by the laboratory; zero limits in a qualitative configuration are a not-applicable convention, not a validated detection limit.
- Configuration → Matrix Configuration supports lab-specific additional matrix types. Matrix codes are permanent; lab-specific labels are tenant-scoped. Previously supported environmental matrices remain available to existing laboratories, even when they have not restored the environmental catalogue.
- The database validates matrix membership and assignment context. Direct writes to the registry are not allowed for authenticated roles. Pack installation is additive, transactional, role gated and idempotent.
- Existing environmental starter configurations remain intact. New industry packs install reference definitions only; an approved test configuration is intentionally required.

## Reference basis and limits
The catalogue is a starting inventory, not an accreditation, specification, complete regulatory list, or validated analytical SOP. Select the applicable method revision, matrix, preparation, sample portion, reporting basis and local accreditation scope. Internal `LAB-` references are clearly marked setup-only and cannot be used as active methods. Selected method references include:

- ASTM D4052 (digital density meter), D4294 (sulfur), D445 (kinematic viscosity), D93 (closed-cup flash point), D4318 (Atterberg limits), C39/C39M (concrete cylinder compressive strength): https://www.astm.org/
- FDA Bacteriological Analytical Manual: https://www.fda.gov/food/laboratory-methods-food/bacteriological-analytical-manual-bam
- USDA NRCS Kellogg Soil Survey Laboratory Methods Manual: https://www.nrcs.usda.gov/resources/guides-and-instructions/soil-survey-laboratory-methods-manual

No new numerical thresholds, product conformance limits, industry-specific calculation engines or specialized certificate layouts are introduced by this catalogue package. Existing workflow and certificate controls remain in force; further industry-specific QC and reporting behavior should be verified separately.
