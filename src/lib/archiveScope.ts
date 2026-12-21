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
type ArchiveRow = Record<string, unknown>;

/** Map the exact JSONB token text for retained evidence objects. PostgreSQL
 * emits canonical JSONB; lexical mismatch requires retry rather than silently
 * accepting a rounded JavaScript number or changed source metadata. */
type EvidenceTokens = { objects: WeakMap<object, string>; canonical: WeakMap<object, string>; outputs: WeakMap<object, string> };
function evidenceTokens(text: string, value: unknown): EvidenceTokens {
  let pos=0;
  const tokens=new WeakMap<object, string>();
  const canonical=new WeakMap<object, string>();
  const outputs=new WeakMap<object, string>();
  const ws=()=>{while(pos<text.length&&/\s/.test(text[pos]))pos++;};
  const stringEnd=()=>{
    if(text[pos++]!=='"')throw new Error('Invalid archive evidence JSON');
    while(pos<text.length){const ch=text[pos++];if(ch==='\\')pos++;else if(ch==='"')return;}
    throw new Error('Invalid archive evidence JSON');
  };
  const scan=(v: unknown,depth: number): void=>{
    if(depth>100)throw new Error('Archive evidence nesting too deep');
    ws();
    const start=pos;
    if(text[pos]==='{'){
      if(!v||typeof v!=='object'||Array.isArray(v))throw new Error('Invalid archive evidence object');
      pos++;ws();const keys=new Set();
      while(text[pos]!=='}'){
        const keyStart=pos;stringEnd();const key=JSON.parse(text.slice(keyStart,pos)) as string;
        if(keys.has(key)||!Object.prototype.hasOwnProperty.call(v,key))throw new Error('Duplicate archive evidence key');
        keys.add(key);ws();if(text[pos++]!==':')throw new Error('Invalid archive evidence JSON');
        ws();const member=(v as Record<string, unknown>)[key];const memberStart=pos;scan(member,depth+1);
        if((key==='metadata'||key==='analytical_value')&&member&&typeof member==='object'&&!Array.isArray(member)){
          tokens.set(member,text.slice(memberStart,pos));
        }
        if(typeof member==='number'){
          if(key==='canonical_value')canonical.set(v,text.slice(memberStart,pos));
          if(key==='output_value')outputs.set(v,text.slice(memberStart,pos));
        }
        ws();if(text[pos]===','){pos++;ws();}else if(text[pos]!=='}')throw new Error('Invalid archive evidence JSON');
      }
      pos++;
    }else if(text[pos]==='['){
      if(!Array.isArray(v))throw new Error('Invalid archive evidence array');
      pos++;ws();let i=0;
      while(text[pos]!==']'){
        if(i>=v.length)throw new Error('Invalid archive evidence array');
        scan(v[i++],depth+1);ws();
        if(text[pos]===','){pos++;ws();}else if(text[pos]!==']')throw new Error('Invalid archive evidence JSON');
      }
      if(i!==v.length)throw new Error('Invalid archive evidence array');
      pos++;
    }else if(text[pos]==='"'){stringEnd();}
    else{while(pos<text.length&&!/[\s,\]}]/.test(text[pos]))pos++;}
    if(pos===start)throw new Error('Invalid archive evidence JSON');
  };
  scan(value,0);ws();if(pos!==text.length)throw new Error('Invalid archive evidence JSON');
  return {objects:tokens,canonical,outputs};
}

/** PostgreSQL JSONB emits plain decimals. Compare their exact value without
 * IEEE-754 rounding; scale differences alone are not analytical changes. */
function normalizedDecimal(value: unknown): string | null {
  if(typeof value!=='string'||value.length>1000||! /^-?\d+(?:\.\d+)?$/.test(value))return null;
  const negative=value.startsWith('-'),[whole,fraction='']=value.replace(/^-/,'').split('.');
  const integer=whole.replace(/^0+(?=\d)/,'');
  const decimals=fraction.replace(/0+$/,'');
  return (negative&&(integer!=='0'||decimals)?'-':'')+integer+(decimals?'.'+decimals:'');
}

function checkProofOutput(row: ArchiveRow, proof: ArchiveRow, tokens: EvidenceTokens): void {
  const canonical=normalizedDecimal(tokens.canonical.get(row));
  const output=normalizedDecimal(tokens.outputs.get(proof));
  if(row.is_calculated!==true||canonical===null||output===null||canonical!==output||
      normalizedDecimal(row.entered_value)!==output||typeof proof.output_unit!=='string'||!proof.output_unit||
      row.canonical_unit!==proof.output_unit||row.entered_unit!==proof.output_unit)
    throw new Error('Archive calculated output evidence changed');
}


/** Normalize the PostgreSQL JSON timestamp without losing microseconds. */
function approvalInstant(value: unknown): string | null {
  if(typeof value!=='string')return null;
  const m=/^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d{1,6}))?(Z|[+-]\d{2}:\d{2})$/.exec(value);
  if(!m)return null;
  const seconds=Date.parse(m[1]+m[3]);
  if(!Number.isFinite(seconds))return null;
  return String(seconds)+'/'+(m[2]??'').padEnd(6,'0');
}

/** Verify the referential integrity of the tenant-wide single-read export.
 * Retained audit events may describe deleted records, so do not require a live audit target. */
function checkLaboratoryLinks(projects: ArchiveRow[],samples: ArchiveRow[],results: ArchiveRow[],approvals: ArchiveRow[],proofs: ArchiveRow[],validations: ArchiveRow[],tokens: EvidenceTokens){
  function index(items: ArchiveRow[],label: string){
    const indexed=new Map<unknown,ArchiveRow>();
    for(const item of items){
      if(typeof item.id!=='string'||!item.id||indexed.has(item.id))throw new Error('Duplicate or missing archive '+label);
      indexed.set(item.id,item);
    }
    return indexed;
  }
  const projectMap=index(projects,'project');
  const sampleMap=index(samples,'sample');
  const resultMap=index(results,'result');
  const proofMap=index(proofs,'calculation proof');
  index(validations,'validation record');
  for(const sample of samples){
    if(!projectMap.has(sample.project_id))throw new Error('Archive sample project changed');
  }
  for(const result of results){
    if(!sampleMap.has(result.sample_id))throw new Error('Archive result scope changed');
    if(result.calculation_provenance_id!=null){
      const proof=proofMap.get(result.calculation_provenance_id);
      if(!proof||proof.result_id!==result.id||proof.sample_id!==result.sample_id)
        throw new Error('Archive current calculation proof changed');
      checkProofOutput(result,proof,tokens);
    }
  }
  // Approval records use (result_id, approved_at) as their actual primary
  // key. Preserve distinct historical revisions even within one millisecond,
  // but refuse duplicated or malformed evidence before delivering the archive.
  const approvalKeys=new Map<string,ArchiveRow>();
  for(const approval of approvals){
    const instant=approvalInstant(approval.approved_at);
    if(typeof approval.result_id!=='string'||instant===null||
        typeof approval.approved_by!=='string'||!approval.approved_by||
        !record(approval.metadata)||!record(approval.analytical_value))
      throw new Error('Invalid archive approval evidence');
    const key=JSON.stringify([approval.result_id,instant]);
    if(approvalKeys.has(key))throw new Error('Duplicate archive approval evidence');
    approvalKeys.set(key,approval);
    // A superseded calculated approval still binds to its own immutable proof,
    // not to the latest result revision after a controlled correction.
    const value=approval.analytical_value;
    if(value.calculation_provenance_id!=null){
      const proof=proofMap.get(value.calculation_provenance_id);
      if(!proof||proof.result_id!==approval.result_id||proof.sample_id!==approval.sample_id)
        throw new Error('Archive historical calculation proof changed');
      checkProofOutput(value,proof,tokens);
    }
  }
  // A proof-backed current approval must refer to the actual immutable QA
  // revision of that same output. A historical approval with a valid proof
  // cannot stand in for the new approval after a correction. Legacy records
  // without authoritative provenance retain their explicitly disclosed gaps.
  for(const result of results){
    if(result.status!=='approved'||result.calculation_provenance_id==null)continue;
    const instant=approvalInstant(result.approved_at);
    const approved=instant===null?undefined:approvalKeys.get(JSON.stringify([result.id,instant]));
    if(!approved||approved.approved_by!==result.approved_by||
        approved.sample_id!==result.sample_id||!record(approved.analytical_value)||
        approved.analytical_value.calculation_provenance_id!==result.calculation_provenance_id||
        approved.analytical_value.revision_number!==result.revision_number)
      throw new Error('Archive current calculated approval evidence changed');
  }
  for(const evidence of [...approvals,...proofs]){
    const result=resultMap.get(evidence.result_id);
    if(!result||!sampleMap.has(evidence.sample_id)||result.sample_id!==evidence.sample_id)
      throw new Error('Archive analytical evidence scope changed');
  }
  // Every retained calculation (including invalidated historical revisions)
  // must reference the exact source approval captured at calculation time.
  // Compare identity rather than today's result value/status, which may have
  // changed through a controlled correction. Do not round approval timestamps.
  for(const proof of proofs){
    if(!Array.isArray(proof.input_snapshots)||proof.input_snapshots.length<1||proof.input_snapshots.length>3)
      throw new Error('Archive calculation inputs unavailable');
    const sources=new Set<string>();
    for(const input of proof.input_snapshots){
      if(!record(input)||typeof input.result_id!=='string'||input.result_id===proof.result_id||
          sources.has(input.result_id)||typeof input.approved_by!=='string'||
          !record(input.metadata)||!record(input.analytical_value))
        throw new Error('Archive calculation input identity changed');
      // Fixed-rule provenance is computed exclusively from measured approvals.
      // Even matching captured/stored objects must not turn a derived result
      // into an accepted source or hide a calculation chain in an export.
      if(input.analytical_value.is_calculated!==false || input.analytical_value.calculation_provenance_id!=null)
        throw new Error('Archive calculation input is not measured evidence');
      const instant=approvalInstant(input.approved_at);
      const approved=instant===null?undefined:approvalKeys.get(JSON.stringify([input.result_id,instant]));
      if(!approved||approved.approved_by!==input.approved_by||approved.sample_id!==proof.sample_id)
        throw new Error('Archive calculation input approval unavailable');
      // Both objects must exist in the original canonical archive text. A
      // matching actor/time alone does not prove that the source values match.
      for(const field of ['metadata','analytical_value'] as const){
        const stored=approved[field], captured=input[field];
        if(!record(stored)||!record(captured)||tokens.objects.get(stored)===undefined||
            tokens.objects.get(stored)!==tokens.objects.get(captured))
          throw new Error('Archive calculation input evidence changed');
      }
      sources.add(input.result_id);
    }
  }
  for(const validation of validations){
    if(!resultMap.has(validation.result_id))throw new Error('Archive validation result changed');
  }
}

const projectCollections = ['samples','results','approval_snapshots','calculation_provenance','validation_errors','qc_spike_assessments','audit_events'] as const;
const labCollections = ['clients','projects','samples','results','departments','parameters','parameter_configs',
  'methods','test_packages','test_package_parameters','calculation_rule_configs','validation_rule_configs',
  'validation_errors','compliance_documents','user_roles','result_calculation_provenance','profiles','lab_settings',
  'lab_matrices','lab_starter_packs',
  'approval_snapshots','qc_spike_assessments','audit_events'] as const;

/** Validate the complete single-read archive without rewriting server JSON or numeric literals.
 * The digest covers stored bytes, not a signature or a hosted-backup guarantee. */
export async function verifyArchiveContents(text: string, actor: string, lab: string, project?: string): Promise<void> {
  assertArchiveScope(text, actor, lab, project);
  const value = JSON.parse(text) as Record<string, unknown>;
  const tokens = evidenceTokens(text,value);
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
    const results = rows('results');
    // The same current-proof and historical-evidence checks apply to both
    // archive kinds. Keep the project-specific audit scope below.
    checkLaboratoryLinks([{id: project}], samples, results,
      rows('approval_snapshots'), rows('calculation_provenance'), rows('validation_errors'),tokens);
    const sampleIds = new Set(samples.map(s => s.id));
    const resultSamples = new Map(results.map(r => [r.id, r.sample_id]));
    const flagIds = new Set(rows('validation_errors').map(v => v.id));
    if (rows('audit_events').some(a => !(
      (a.entity_type === 'projects' && a.entity_id === project) ||
      (a.entity_type === 'samples' && sampleIds.has(a.entity_id)) ||
      (a.entity_type === 'results' && resultSamples.has(a.entity_id)) ||
      (a.entity_type === 'validation_errors' && flagIds.has(a.entity_id))
    ))) throw new Error('Archive audit evidence scope changed');
  } else {
    if (!record(value.organization) || value.organization.id !== lab)
      throw new Error('Archive laboratory record changed');
    // These registries have tenant-scoped text primary keys. Reject malformed
    // or duplicate identities rather than accepting ambiguous configuration.
    const matrixCodes = new Set<string>();
    for (const matrix of rows('lab_matrices')) {
      const code = matrix.code;
      if (typeof code !== 'string' || !/^[a-z][a-z0-9_]{1,63}$/.test(code) ||
          code === 'all' || code === 'custom' || matrixCodes.has(code) ||
          typeof matrix.label !== 'string' || matrix.label.trim().length < 2 ||
          matrix.label.trim().length > 100)
        throw new Error('Archive matrix registry identity changed');
      matrixCodes.add(code);
    }
    const packIds = new Set<string>();
    for (const pack of rows('lab_starter_packs')) {
      const id = pack.pack_id;
      if (typeof id !== 'string' || !/^[a-z][a-z0-9_]{1,63}$/.test(id) ||
          packIds.has(id) || typeof pack.installed_at !== 'string' ||
          !Number.isFinite(Date.parse(pack.installed_at)))
        throw new Error('Archive installed starter pack identity changed');
      packIds.add(id);
    }
    checkLaboratoryLinks(rows('projects'), rows('samples'), rows('results'),
      rows('approval_snapshots'), rows('result_calculation_provenance'), rows('validation_errors'),tokens);
  }
  // Keep superseded assessments and their historical approval identities.
  const sampleById = new Map(rows('samples').map(s => [s.id,s]));
  const resultById = new Map(rows('results').map(r => [r.id,r]));
  const approvalKeys = new Set(rows('approval_snapshots').map(a =>
    JSON.stringify([a.result_id,approvalInstant(a.approved_at),a.approved_by])));
  const assessmentById = new Map<unknown,ArchiveRow>();
  const spikeRows = rows('qc_spike_assessments');
  for (const q of spikeRows) {
    const sample = sampleById.get(q.sample_id), native = sampleById.get(q.native_sample_id);
    if (typeof q.id !== 'string' || !q.id || assessmentById.has(q.id) ||
        !sample || !native || sample.id === native.id || sample.project_id !== native.project_id ||
        !Array.isArray(q.source_revisions) || q.source_revisions.length !== 2)
      throw new Error('Archive QC assessment scope changed');
    const sourceSamples = new Set<unknown>();
    for (const token of q.source_revisions) {
      if (!Array.isArray(token) || token.length !== 3 || !approvalInstant(token[1]))
        throw new Error('Archive QC source revision changed');
      const result = resultById.get(token[0]);
      if (!result || result.parameter_config_id !== q.parameter_config_id ||
          (result.sample_id !== sample.id && result.sample_id !== native.id) ||
          !approvalKeys.has(JSON.stringify([token[0],approvalInstant(token[1]),token[2]])))
        throw new Error('Archive QC source revision changed');
      sourceSamples.add(result.sample_id);
    }
    if (sourceSamples.size !== 2) throw new Error('Archive QC source revision changed');
    assessmentById.set(q.id,q);
  }
  const successors = new Set<unknown>();
  for (const q of spikeRows) {
    if (q.supersedes_id == null) continue;
    const prev = assessmentById.get(q.supersedes_id);
    if (!prev || prev.id === q.id || successors.has(prev.id) ||
        prev.sample_id !== q.sample_id || prev.native_sample_id !== q.native_sample_id ||
        prev.parameter_config_id !== q.parameter_config_id ||
        approvalInstant(prev.paired_at) !== approvalInstant(q.paired_at) ||
        JSON.stringify(prev.source_revisions) !== JSON.stringify(q.source_revisions))
      throw new Error('Archive QC assessment history changed');
    successors.add(prev.id);
  }
  const visited = new Set<unknown>();
  for (const q of spikeRows) {
    let current: ArchiveRow | undefined = q;
    const chain = new Set<unknown>();
    while (current && !visited.has(current.id)) {
      if (chain.has(current.id)) throw new Error('Archive QC assessment history changed');
      chain.add(current.id);
      current = assessmentById.get(current.supersedes_id);
    }
    for (const id of chain) visited.add(id);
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
  const latestByProject = new Map<string, number>();
  async function verifyArtifact(artifact: unknown, original: boolean) {
    if (!record(artifact) || artifact.organization_id !== lab ||
        typeof artifact.project_id !== 'string' || !projectIds.has(artifact.project_id) ||
        typeof artifact.version !== 'number' || !Number.isInteger(artifact.version) ||
        (original ? artifact.version !== 1 : artifact.version < 2 || artifact.version > 1000 ||
          artifact.amends_version !== artifact.version - 1))
      throw new Error('Archive certificate identity changed');
    const key = artifact.project_id + '/' + artifact.version;
    if (versions.has(key) || (!original && !issuedProjects.has(artifact.project_id)))
      throw new Error('Archive certificate history incomplete or duplicated');
    await verifiedCertificateBytes(artifact.pdf_base64, artifact.pdf_sha256);
    versions.add(key);
    if (original) issuedProjects.add(artifact.project_id);
    latestByProject.set(artifact.project_id, Math.max(latestByProject.get(artifact.project_id) ?? 0, artifact.version));
  }
  for (const artifact of originals) await verifyArtifact(artifact,true);
  for (const artifact of rows('certificate_amendments')) await verifyArtifact(artifact,false);
  // An apparently complete archive must preserve every retained predecessor,
  // regardless of the order in which the server serializes the versions.
  for (const [id, latest] of latestByProject) {
    for (let version = 1; version <= latest; version++) {
      if (!versions.has(id + '/' + version)) throw new Error('Archive certificate history incomplete');
    }
  }
}

