import { assertCertificateMatrix, type CertificateResult, type CertificateSample } from './certificateIntegrity';
import { escapeReportCSVCell } from './reportIntegrity';

type WorkingSample = CertificateSample & { matrix: string; field_id: string | null; depth: string | null };
type WorkingResult = CertificateResult & { matrix: string; report_value: string };

/** Partition by the actual sample matrix, and never merge different method/limit revisions.
 * Only display column labels are changed; source results and approved metadata stay intact. */
export function workingCopyTables<S extends WorkingSample, R extends WorkingResult>(samples: readonly S[], results: readonly R[]) {
  const byId = new Map<string, S>();
  const identities = new Set<string>();
  const groups = new Map<string, { matrix: string; samples: S[]; results: R[] }>();
  for (const sample of samples) {
    const identity = JSON.stringify([sample.sample_id, sample.field_id ?? '', sample.matrix, sample.depth ?? '']);
    if (!sample.id || !sample.sample_id.trim() || !sample.matrix.trim() || byId.has(sample.id) || identities.has(identity))
      throw new Error('Duplicate or missing sample identity in working copy');
    byId.set(sample.id, sample); identities.add(identity);
    if (!groups.has(sample.matrix)) groups.set(sample.matrix, { matrix: sample.matrix, samples: [], results: [] });
    groups.get(sample.matrix)!.samples.push(sample);
  }
  const resultIds = new Set<string>();
  const coveredSamples = new Set<string>();
  for (const result of results) {
    const sample = byId.get(result.sample_id);
    if (!sample || result.sample_name !== sample.sample_id || result.matrix !== sample.matrix || !result.id || resultIds.has(result.id))
      throw new Error('Duplicate result or mismatched sample identity in working copy');
    if (!result.parameter_abbr.trim() || !result.report_value.trim())
      throw new Error('Missing original parameter label or analytical result');
    resultIds.add(result.id); coveredSamples.add(sample.id);
    groups.get(sample.matrix)!.results.push(result);
  }
  if (!samples.length || coveredSamples.size !== samples.length)
    throw new Error('Working copy does not cover every sample');
  const out = [];
  for (const group of groups.values()) {
    const variants = new Map<string, Set<string>>();
    const metadata = (r: R) => JSON.stringify([r.parameter_name,r.lab_section,r.canonical_unit,r.mdl,r.loq,r.method_code]);
    for (const r of group.results) {
      if (!variants.has(r.parameter_abbr)) variants.set(r.parameter_abbr, new Set());
      variants.get(r.parameter_abbr)!.add(metadata(r));
    }
    // Reserve original labels to avoid collisions with the generated variant labels.
    const used = new Set(variants.keys());
    const labels = new Map<string,string>();
    for (const [abbr, values] of variants) {
      let n = 0;
      for (const value of [...values].sort()) {
        let label = abbr;
        if (values.size > 1) {
          do { label = `${abbr} [${++n}]`; } while (used.has(label));
          used.add(label);
        }
        labels.set(JSON.stringify([abbr,value]),label);
      }
    }
    const rows = group.results.map(r => ({ ...r, parameter_abbr: labels.get(JSON.stringify([r.parameter_abbr,metadata(r)]))! }));
    // Existing integrity guard checks metadata and duplicate cells. Use stable record IDs
    // as internal pivot keys after the original human-facing identity was checked above.
    assertCertificateMatrix(group.samples.map(s=>({...s,sample_id:s.id})),rows.map(r=>({...r,sample_name:r.sample_id})));
    out.push({ ...group, results: rows });
  }
  return out;
}

/** Plain CSV is deliberately one row per result: no merged cells, shared metadata,
 * or ambiguous matrix/department columns. It is visibly a non-issued working copy. */
export function workingCopyCSV<S extends WorkingSample, R extends WorkingResult>(samples: readonly S[], results: readonly R[], options: {projectCode:string;includeMethodInfo:boolean;includeMDLs:boolean;legacyWorkingCopy?:boolean}) {
  workingCopyTables(samples, results); // same fail-closed identity and metadata checks
  const byId = new Map(samples.map(s=>[s.id,s]));
  const rows = [['Document status','Project','Sample ID','Field ID','Matrix','Depth','Sample record ID','Department','Parameter','Parameter name','Result','Unit',
    ...(options.includeMDLs?['MDL','LOQ']:[]),...(options.includeMethodInfo?['Method']:[])]];
  for (const r of results) {
    const s = byId.get(r.sample_id)!;
    rows.push([options.legacyWorkingCopy ? 'UNVERIFIED LEGACY WORKING COPY - CURRENT CATALOGUE - NOT ISSUED' : 'ANALYTICAL WORKING COPY - NOT ISSUED',options.projectCode,s.sample_id,s.field_id??'',s.matrix,s.depth??'',s.id,r.lab_section,r.parameter_abbr,r.parameter_name,r.report_value,r.canonical_unit??'',
      ...(options.includeMDLs?[String(r.mdl),String(r.loq)]:[]),...(options.includeMethodInfo?[r.method_code]:[])]);
  }
  return rows.map(row=>row.map(escapeReportCSVCell).join(',')).join('\n');
}
