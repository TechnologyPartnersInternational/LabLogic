import { verifiedCertificateBytes } from './certificateArtifact';

/** Validate scope; download the original server text to retain exact numeric literals. */
export function assertArchiveScope(text: string, actor: string, lab: string, project?: string): void {
  const value: unknown = JSON.parse(text);
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid archive');
  const row = value as Record<string, unknown>;
  if (row.schema_version !== 1 || row.exported_by !== actor || row.organization_id !== lab ||
      row.archive_type !== (project ? 'released_project_records' : 'laboratory_operational_records'))
    throw new Error('Archive identity changed');
  if (project) {
    const p = row.project;
    if (!p || typeof p !== 'object' || Array.isArray(p) ||
        (p as Record<string, unknown>).id !== project ||
        (p as Record<string, unknown>).organization_id !== lab)
      throw new Error('Archive project changed');
  }
}

const record = (v: unknown): v is Record<string, unknown> =>
  !!v && typeof v === 'object' && !Array.isArray(v);
const projectCollections = ['samples','results','approval_snapshots','calculation_provenance','audit_events'] as const;
const labCollections = ['clients','projects','samples','results','departments','parameters','parameter_configs',
  'methods','test_packages','test_package_parameters','calculation_rule_configs','validation_rule_configs',
  'validation_errors','compliance_documents','user_roles','result_calculation_provenance','profiles','lab_settings',
  'approval_snapshots','audit_events'] as const;

/** Validate the complete single-read archive without rewriting server JSON or numeric literals.
 * The digest covers stored bytes, not a signature or a hosted-backup guarantee. */
export async function verifyArchiveContents(text: string, actor: string, lab: string, project?: string): Promise<void> {
  assertArchiveScope(text, actor, lab, project);
  const value = JSON.parse(text) as Record<string, unknown>;
  const coverage = value.coverage;
  if (!record(coverage) || (project ? coverage.full_laboratory_backup : coverage.full_database_backup) !== false)
    throw new Error('Archive coverage unavailable');
  function rows(key: string): Record<string, unknown>[] {
    const items = value[key];
    if (!Array.isArray(items) || items.length > 10000 || items.some(item => !record(item) || item.organization_id !== lab))
      throw new Error('Archive collection identity changed: ' + key);
    return items;
  }
  for (const key of project ? projectCollections : labCollections) rows(key);
  if (project) {
    const samples = rows('samples');
    if (samples.some(s => s.project_id !== project || typeof s.id !== 'string'))
      throw new Error('Archive sample project changed');
    const sampleIds = new Set(samples.map(s => s.id));
    const results = rows('results');
    if (results.some(r => !sampleIds.has(r.sample_id) || typeof r.id !== 'string'))
      throw new Error('Archive result scope changed');
    const resultIds = new Set(results.map(r => r.id));
    for (const key of ['approval_snapshots','calculation_provenance']) {
      if (rows(key).some(r => !sampleIds.has(r.sample_id) || !resultIds.has(r.result_id)))
        throw new Error('Archive analytical evidence scope changed');
    }
  } else if (!record(value.organization) || value.organization.id !== lab) {
    throw new Error('Archive laboratory record changed');
  }
  const projectIds = new Set(project ? [project] : rows('projects').map(p => p.id));
  let originals: unknown[];
  if (project) {
    if (!Object.prototype.hasOwnProperty.call(value,'issued_certificate')) throw new Error('Certificate coverage unavailable');
    originals = value.issued_certificate === null ? [] : [value.issued_certificate];
    if (coverage.issued_certificate !== (originals.length === 1)) throw new Error('Certificate coverage changed');
  } else originals = rows('issued_certificates');
  const versions = new Set<string>();
  const issuedProjects = new Set<string>();
  async function verifyArtifact(artifact: unknown, original: boolean) {
    if (!record(artifact) || artifact.organization_id !== lab ||
        typeof artifact.project_id !== 'string' || !projectIds.has(artifact.project_id) ||
        typeof artifact.version !== 'number' || !Number.isInteger(artifact.version) ||
        (original ? artifact.version !== 1 : artifact.version < 2 || artifact.version > 1000))
      throw new Error('Archive certificate identity changed');
    const key = artifact.project_id + '/' + artifact.version;
    if (versions.has(key) || (!original && !issuedProjects.has(artifact.project_id)))
      throw new Error('Archive certificate history incomplete or duplicated');
    await verifiedCertificateBytes(artifact.pdf_base64, artifact.pdf_sha256);
    versions.add(key);
    if (original) issuedProjects.add(artifact.project_id);
  }
  for (const artifact of originals) await verifyArtifact(artifact,true);
  for (const artifact of rows('certificate_amendments')) await verifyArtifact(artifact,false);
}
