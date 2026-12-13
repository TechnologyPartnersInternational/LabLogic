export type CertificateSample = { id: string; sample_id: string };
export type CertificateResult = {
  id: string; sample_id: string; sample_name: string; parameter_abbr: string;
  parameter_name: string; lab_section: string; canonical_unit: string | null;
  mdl: number; loq: number; method_code: string;
};

/** The current matrix exporters identify cells by sample label and abbreviation.
 * Fail closed rather than silently overwrite a result or borrow another method's limits. */
export function assertCertificateMatrix(samples: readonly CertificateSample[], results: readonly CertificateResult[]): void {
  const labels = new Set<string>();
  const sampleMap = new Map<string, string>();
  for (const s of samples) {
    if (!s.id || !s.sample_id.trim() || labels.has(s.sample_id) || sampleMap.has(s.id)) {
      throw new Error('Duplicate or missing sample identity in report');
    }
    labels.add(s.sample_id);
    sampleMap.set(s.id, s.sample_id);
  }
  const resultIds = new Set<string>();
  const cells = new Set<string>();
  const columns = new Map<string, string>();
  for (const r of results) {
    if (!r.id || resultIds.has(r.id) || sampleMap.get(r.sample_id) !== r.sample_name) {
      throw new Error('Duplicate result or mismatched sample identity in report');
    }
    resultIds.add(r.id);
    if (!r.parameter_abbr.trim() || !r.parameter_name.trim() || !r.lab_section.trim() ||
        !r.canonical_unit?.trim() || !r.method_code.trim() ||
        !Number.isFinite(r.mdl) || !Number.isFinite(r.loq) || r.loq < r.mdl) {
      throw new Error('Missing analytical metadata in report');
    }
    const cell = JSON.stringify([r.sample_id, r.parameter_abbr]);
    if (cells.has(cell)) throw new Error('Multiple results for one sample and parameter; matrix export would lose data');
    cells.add(cell);
    const metadata = JSON.stringify([r.parameter_name, r.lab_section, r.canonical_unit, r.mdl, r.loq, r.method_code]);
    const previous = columns.get(r.parameter_abbr);
    if (previous !== undefined && previous !== metadata) {
      throw new Error('Mixed analytical metadata for one parameter; a matrix-specific report is required');
    }
    columns.set(r.parameter_abbr, metadata);
  }
}
