# LL-07 / LL-06 — fixed mass balances and direct calculated correction
Issues #33 and #37. The existing `persist_hardness_result` RPC name is retained for compatibility, but the authorized rules now include two solids checks and two nitrogen balances:
- CALC_TDS_CHECK: TS − TSS (mg/L, 0 decimals, target TDS (calc)).
- CALC_TS_CHECK: TSS + measured TDS (mg/L, 0 decimals, target TS (calc)).
- CALC_ORG_N: TKN − ammonia nitrogen (mg/L as N, 2 decimals).
- CALC_TN: TKN + nitrate nitrogen + nitrite nitrogen (mg/L as N, 2 decimals).

Each is opt-in via existing configuration authorization, matching matrix, target method, exact output unit and precision. No conversions or ambiguous molecular nitrogen basis accepted in persistence. Only quantified independently approved measured inputs from the same analyst and department are eligible. Negative mass balance is withheld even if rounding would produce zero. Distinct approval identities and formula version are retained in immutable provenance. Other rules remain unsupported pending explicit laboratory method/basis decisions (#46); never substitute a derived TDS for measured TDS.

QA can now directly reopen a calculated approval before release with a mandatory reason and current version. Value and current proof reference are cleared, previous value and all evidence retained, and normal independent review required again. Released projects remain immutable; this is not a certificate amendment policy.

New synthetic pgTAP fixtures exercise all four rules, direct QA correction, dependency invalidation, independent reapproval, release and final certificate manifest. Frontend entry-point tests cover the four method codes. These tests require integrated CI; static inspection is not acceptance. No changes to existing migration files or historical records.
