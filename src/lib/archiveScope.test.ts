import { describe, expect, it } from 'vitest';
import { assertArchiveScope, verifyArchiveContents } from './archiveScope';
import { webcrypto } from 'node:crypto';
import { vi } from 'vitest';
const scope={schema_version:1,exported_by:'actor',organization_id:'lab'};
const lab={...scope,archive_type:'laboratory_operational_records'};
const project={...scope,archive_type:'released_project_records',project:{id:'p',organization_id:'lab'}};
describe('confidential archive download scope',()=>{
  it('accepts the exact intended actor, laboratory and project',()=>{
    expect(()=>assertArchiveScope(JSON.stringify(lab),'actor','lab')).not.toThrow();
    expect(()=>assertArchiveScope(JSON.stringify(project),'actor','lab','p')).not.toThrow();
  });
  it('rejects stale identity, wrong laboratory and wrong archive kind',()=>{
    for(const row of [{...lab,exported_by:'other'},{...lab,organization_id:'other'},project,{...lab,schema_version:2}])
      expect(()=>assertArchiveScope(JSON.stringify(row),'actor','lab')).toThrow();
  });
  it('rejects a mismatched project even when the envelope matches',()=>{
    for(const row of [{...project,project:{id:'other',organization_id:'lab'}},{...project,project:{id:'p',organization_id:'other'}},{...project,project:null}])
      expect(()=>assertArchiveScope(JSON.stringify(row),'actor','lab','p')).toThrow();
  });
  it('rejects malformed and non-object responses',()=>{
    for(const row of ['{','null','[]','"text"'])
      expect(()=>assertArchiveScope(row,'actor','lab')).toThrow();
  });
});

describe('complete archive contents and certificate integrity',()=>{
  const certificate={organization_id:'lab',project_id:'p',version:1,
    pdf_base64:btoa('%PDF-1.4\nsynthetic'),pdf_sha256:'56eff5be559c9c48e89e6f7763f8b9f6f08183a7b80c8b87e72b98b0f9dd3629'};
  const full={...project,coverage:{full_laboratory_backup:false,issued_certificate:true},
    samples:[{id:'s',organization_id:'lab',project_id:'p'}],
    results:[{id:'r',organization_id:'lab',sample_id:'s'}],
    approval_snapshots:[{organization_id:'lab',sample_id:'s',result_id:'r',approved_at:'2026-12-14T12:00:00.123456+00:00',approved_by:'qa',metadata:{},analytical_value:{}}],
    calculation_provenance:[],validation_errors:[{id:'v',organization_id:'lab',result_id:'r'}],
    qc_spike_assessments:[],
    audit_events:[{organization_id:'lab',entity_type:'projects',entity_id:'p'},{organization_id:'lab',entity_type:'validation_errors',entity_id:'v'}],
    issued_certificate:certificate,certificate_amendments:[{...certificate,version:2,amends_version:1}]};
  it('checks every original and amended PDF, preserves exact input JSON, and rejects corrupt artifacts',async()=>{
    vi.stubGlobal('crypto',webcrypto);
    try {
      const raw=JSON.stringify(full);
      await expect(verifyArchiveContents(raw,'actor','lab','p')).resolves.toBeUndefined();
      await expect(verifyArchiveContents(JSON.stringify({...full,certificate_amendments:[{...certificate,version:2,amends_version:1,pdf_sha256:'0'.repeat(64)}]}),'actor','lab','p')).rejects.toThrow('integrity');
      await expect(verifyArchiveContents(JSON.stringify({...full,issued_certificate:{...certificate,pdf_sha256:null}}),'actor','lab','p')).rejects.toThrow('integrity');
    } finally { vi.unstubAllGlobals(); }
  });
  it('rejects foreign or incomplete collections and orphan certificate history',async()=>{
    for(const patch of [
      {audit_events:[{organization_id:'other'}]}, {samples:[{...full.samples[0],project_id:'other'}]},
      {results:[{...full.results[0],sample_id:'other'}]}, {approval_snapshots:[{...full.approval_snapshots[0],result_id:'other'}]},
      {calculation_provenance:null},{validation_errors:null},{issued_certificate:null},
      {validation_errors:[{...full.validation_errors[0],organization_id:'other'}]},
      {certificate_amendments:[{...certificate,version:2,amends_version:1,organization_id:'other'}]},
    ]) {
      vi.stubGlobal('crypto',webcrypto);
      try { await expect(verifyArchiveContents(JSON.stringify({...full,...patch}),'actor','lab','p')).rejects.toThrow(); }
      finally { vi.unstubAllGlobals(); }
    }
  });
  it('rejects mislinked analytical evidence and audit rows from another project',async()=>{
    const twoSamples=[...full.samples,{id:'s2',organization_id:'lab',project_id:'p'}];
    const patches=[
      {samples:twoSamples,approval_snapshots:[{organization_id:'lab',sample_id:'s2',result_id:'r'}]},
      {samples:twoSamples,calculation_provenance:[{organization_id:'lab',sample_id:'s2',result_id:'r'}]},
      {audit_events:[{organization_id:'lab',entity_type:'projects',entity_id:'foreign'}]},
      {audit_events:[{organization_id:'lab',entity_type:'validation_errors',entity_id:'foreign'}]},
      {validation_errors:[{...full.validation_errors[0],result_id:'other'}]},
      {validation_errors:[...full.validation_errors,...full.validation_errors]},
      {samples:[...full.samples,...full.samples]},
      {results:[...full.results,...full.results]},
    ];
    for(const patch of patches) await expect(verifyArchiveContents(JSON.stringify({...full,...patch}),'actor','lab','p')).rejects.toThrow();
  });
  it('requires each current calculated result to retain its exact proof alongside historical corrections',async()=>{
    const s=full.samples[0],r={...full.results[0],calculation_provenance_id:'latest',is_calculated:true,canonical_value:174.3,entered_value:'174.3',canonical_unit:'mg/L',entered_unit:'mg/L'};
    const source={id:'source',organization_id:'lab',sample_id:s.id};
    const originalApproval={...full.approval_snapshots[0],result_id:source.id,analytical_value:{canonical_value:40,is_calculated:false,calculation_provenance_id:null}};
    const correctedApproval={...originalApproval,approved_at:'2026-12-14T12:00:00.123457+00:00',analytical_value:{...originalApproval.analytical_value,canonical_value:50}};
    const old={id:'old',organization_id:'lab',result_id:r.id,sample_id:s.id,input_snapshots:[originalApproval],output_value:149.3,output_unit:'mg/L'};
    const latest={...old,id:'latest',input_snapshots:[correctedApproval],output_value:174.3};
    const s2={...s,id:'s2'},r2={...full.results[0],id:'r2',sample_id:s2.id};
    const payload={...full,samples:[s,s2],results:[r,r2,source],
      approval_snapshots:[...full.approval_snapshots,originalApproval,correctedApproval],calculation_provenance:[old,latest]};
    const historical={...full.approval_snapshots[0],approved_at:'2026-12-14T12:00:01.123456+00:00',analytical_value:{is_calculated:true,calculation_provenance_id:'old',canonical_value:149.3,entered_value:'149.3',canonical_unit:'mg/L',entered_unit:'mg/L'}};
    vi.stubGlobal('crypto',webcrypto);
    try {
      await expect(verifyArchiveContents(JSON.stringify(payload),'actor','lab','p')).resolves.toBeUndefined();
      const withHistorical={...payload,approval_snapshots:[...payload.approval_snapshots,historical]};
      await expect(verifyArchiveContents(JSON.stringify(withHistorical),'actor','lab','p')).resolves.toBeUndefined();
      for(const value of [{...historical.analytical_value,canonical_value:174.3},{...historical.analytical_value,calculation_provenance_id:'latest'},{...historical.analytical_value,entered_unit:'g/L'}]){
        await expect(verifyArchiveContents(JSON.stringify({...withHistorical,approval_snapshots:[...payload.approval_snapshots,{...historical,analytical_value:value}]}),'actor','lab','p')).rejects.toThrow('calculated output evidence changed');
      }
      await expect(verifyArchiveContents(JSON.stringify({...payload,approval_snapshots:[...full.approval_snapshots,correctedApproval]}),'actor','lab','p')).rejects.toThrow('input approval unavailable');
      for(const proofs of [[old],[old,latest,latest],[old,{...latest,result_id:r2.id,sample_id:s2.id}],
        [old,{...latest,sample_id:s2.id}],[old,{...latest,id:''}]]) {
        await expect(verifyArchiveContents(JSON.stringify({...payload,calculation_provenance:proofs}),'actor','lab','p')).rejects.toThrow();
      }
    } finally { vi.unstubAllGlobals(); }
  });
  it('retains independent approval revisions at microsecond precision but rejects duplicated or malformed approval records',async()=>{
    const a=full.approval_snapshots[0];
    vi.stubGlobal('crypto',webcrypto);
    try {
      const next={...a,approved_at:'2026-12-14T12:00:00.123457+00:00'};
      await expect(verifyArchiveContents(JSON.stringify({...full,approval_snapshots:[a,next]}),'actor','lab','p')).resolves.toBeUndefined();
      for(const records of [[a,a],[a,{...a,approved_at:'2026-12-14T07:00:00.123456-05:00'}],
        [{...a,approved_at:'invalid'}],[{...a,approved_by:''}],[{...a,metadata:null}],
        [{...a,analytical_value:[]}]]) {
        await expect(verifyArchiveContents(JSON.stringify({...full,approval_snapshots:records}),'actor','lab','p')).rejects.toThrow('archive approval evidence');
      }
    } finally { vi.unstubAllGlobals(); }
  });
  it('requires a complete amendment chain and the recorded predecessor',async()=>{
    vi.stubGlobal('crypto',webcrypto);
    try {
      const v2={...certificate,version:2,amends_version:1},v3={...certificate,version:3,amends_version:2};
      await expect(verifyArchiveContents(JSON.stringify({...full,certificate_amendments:[v3,v2]}),'actor','lab','p')).resolves.toBeUndefined();
      for(const chain of [[v3],[v2,v2],[{...v2,amends_version:0}]])
        await expect(verifyArchiveContents(JSON.stringify({...full,certificate_amendments:chain}),'actor','lab','p')).rejects.toThrow();
    } finally { vi.unstubAllGlobals(); }
  });
  it('checks the complete laboratory archive independently of project archives',async()=>{
    const collections=Object.fromEntries(['clients','projects','samples','results','departments','parameters','parameter_configs',
      'methods','test_packages','test_package_parameters','calculation_rule_configs','validation_rule_configs',
      'validation_errors','compliance_documents','user_roles','result_calculation_provenance','profiles','lab_settings',
    'lab_matrices','lab_starter_packs',
      'approval_snapshots','qc_spike_assessments','audit_events','issued_certificates','certificate_amendments'].map(k=>[k,[]]));
    const payload={...lab,...collections,organization:{id:'lab'},coverage:{full_database_backup:false},
      projects:[{id:'p',organization_id:'lab'}],issued_certificates:[certificate]};
    vi.stubGlobal('crypto',webcrypto);
    try {
      await expect(verifyArchiveContents(JSON.stringify(payload),'actor','lab')).resolves.toBeUndefined();
      await expect(verifyArchiveContents(JSON.stringify({...payload,projects:[]}),'actor','lab')).rejects.toThrow('certificate identity');
      await expect(verifyArchiveContents(JSON.stringify({...payload,clients:[{organization_id:'other'}]}),'actor','lab')).rejects.toThrow('collection identity');
    } finally { vi.unstubAllGlobals(); }
  });
});


describe('laboratory-wide archive analytical links',()=>{
  const collections=Object.fromEntries(['clients','projects','samples','results','departments','parameters','parameter_configs',
    'methods','test_packages','test_package_parameters','calculation_rule_configs','validation_rule_configs',
    'validation_errors','compliance_documents','user_roles','result_calculation_provenance','profiles','lab_settings',
    'lab_matrices','lab_starter_packs',
    'approval_snapshots','qc_spike_assessments','audit_events','issued_certificates','certificate_amendments'].map(k=>[k,[]]));
  const p={id:'p',organization_id:'lab'},s={id:'s',organization_id:'lab',project_id:'p'},
    s2={...s,id:'s2'},r={id:'r',organization_id:'lab',sample_id:'s',calculation_provenance_id:'proof',is_calculated:true,canonical_value:149.3,entered_value:'149.3',canonical_unit:'mg/L',entered_unit:'mg/L'},
    source={id:'source',organization_id:'lab',sample_id:'s'},
    approval={organization_id:'lab',result_id:'r',sample_id:'s',approved_at:'2026-12-14T12:00:00.123456+00:00',approved_by:'qa',metadata:{},analytical_value:{}},
    sourceApproval={...approval,result_id:source.id,analytical_value:{canonical_value:40,is_calculated:false,calculation_provenance_id:null}},
    proof={id:'proof',organization_id:'lab',result_id:'r',sample_id:'s',input_snapshots:[sourceApproval],output_value:149.3,output_unit:'mg/L'},
    validation={id:'v',organization_id:'lab',result_id:'r'};
  const complete={...lab,...collections,organization:{id:'lab'},coverage:{full_database_backup:false},
    projects:[p],samples:[s,s2],results:[r,source],result_calculation_provenance:[proof],
    approval_snapshots:[approval,sourceApproval],validation_errors:[validation],
    audit_events:[{organization_id:'lab',entity_type:'samples',entity_id:'previously-deleted'}]};
  it('accepts internally consistent analytical records and retained historical audit targets',async()=>{
    await expect(verifyArchiveContents(JSON.stringify(complete),'actor','lab')).resolves.toBeUndefined();
  });
  it('requires complete tenant matrix and installed-pack collections and unique identities',async()=>{
    const matrix={organization_id:'lab',code:'hydraulic_fluid',label:'Hydraulic Fluid'};
    const pack={organization_id:'lab',pack_id:'petrochemical',installed_at:'2026-12-16T14:00:00.123456+00:00'};
    const payload={...complete,lab_matrices:[matrix],lab_starter_packs:[pack]};
    await expect(verifyArchiveContents(JSON.stringify(payload),'actor','lab')).resolves.toBeUndefined();
    for(const patch of [
      {lab_matrices:undefined},{lab_starter_packs:undefined},
      {lab_matrices:[matrix,matrix]},{lab_starter_packs:[pack,pack]},
      {lab_matrices:[{...matrix,organization_id:'other'}]},
      {lab_starter_packs:[{...pack,organization_id:'other'}]},
      {lab_matrices:[{...matrix,code:'all'}]},{lab_matrices:[{...matrix,label:''}]},
      {lab_starter_packs:[{...pack,installed_at:'invalid'}]},
    ]) await expect(verifyArchiveContents(JSON.stringify({...payload,...patch}),'actor','lab')).rejects.toThrow();
  });
  it('rejects same-tenant orphaned, duplicated and mismatched records rather than exporting a broken archive',async()=>{
    for(const patch of [
      {projects:[]},{projects:[p,p]},{samples:[{...s,project_id:'other'}]},
      {samples:[s,s,s2]},{results:[{...r,sample_id:'other'}]},{results:[r,r]},
      {results:[{...r,calculation_provenance_id:'other'}]},{result_calculation_provenance:[]},
      {approval_snapshots:[{...approval,sample_id:'s2'}]},
      {approval_snapshots:[approval,approval]}, {approval_snapshots:[{...approval,approved_at:null}]},
      {result_calculation_provenance:[{...proof,sample_id:'s2'}]},
      {approval_snapshots:[approval]},
      {result_calculation_provenance:[{...proof,input_snapshots:[]}]},
      {result_calculation_provenance:[{...proof,input_snapshots:[sourceApproval,sourceApproval]}]},
      {result_calculation_provenance:[{...proof,input_snapshots:[approval]}]},
      {result_calculation_provenance:[{...proof,input_snapshots:[{...sourceApproval,approved_by:'other'}]}]},
      {result_calculation_provenance:[{...proof,input_snapshots:[{...sourceApproval,approved_at:'2026-12-14T12:00:00.123457+00:00'}]}]},
      {validation_errors:[{...validation,result_id:'other'}]},
    ]) await expect(verifyArchiveContents(JSON.stringify({...complete,...patch}),'actor','lab')).rejects.toThrow();
  });
  it('requires exact current calculated output, unit, and measured/derived distinction',async()=>{
    for(const patch of [{canonical_value:150},{entered_value:'150'},{canonical_unit:'g/L'},{entered_unit:'g/L'},{is_calculated:false}]){
      await expect(verifyArchiveContents(JSON.stringify({...complete,results:[{...r,...patch},source]}),'actor','lab')).rejects.toThrow('calculated output evidence changed');
    }
    const raw=JSON.stringify({...complete,results:[{...r,canonical_value:'EXACT',entered_value:'9007199254740990.1'},source],result_calculation_provenance:[{...proof,output_value:'EXACT'}]});
    const good=raw.split('"EXACT"').join('9007199254740990.1');
    const bad=raw.replace('"EXACT"','9007199254740990.1').replace('"EXACT"','9007199254740990.2');
    expect(JSON.stringify(JSON.parse(good))).toBe(JSON.stringify(JSON.parse(bad)));
    await expect(verifyArchiveContents(good,'actor','lab')).resolves.toBeUndefined();
    await expect(verifyArchiveContents(bad,'actor','lab')).rejects.toThrow('calculated output evidence changed');
    const equivalent=JSON.stringify(complete).replace('"output_value":149.3','"output_value":149.300');
    await expect(verifyArchiveContents(equivalent,'actor','lab')).resolves.toBeUndefined();
  });
  it('requires the exact current QA revision for a proof-backed approved result in either complete archive',async()=>{
    const current={...r,status:'approved',approved_at:approval.approved_at,approved_by:'qa',revision_number:2};
    const currentApproval={...approval,analytical_value:{is_calculated:true,calculation_provenance_id:'proof' as string|null,
      canonical_value:149.3,entered_value:'149.3',canonical_unit:'mg/L',entered_unit:'mg/L',revision_number:2}};
    const checks=async(row:typeof current, snapshots:typeof currentApproval[], valid:boolean)=>{
      const retained=[...snapshots,sourceApproval];
      const labPayload={...complete,results:[row,source],approval_snapshots:retained};
      const projectPayload={...project,coverage:{full_laboratory_backup:false,issued_certificate:false},
        samples:[s],results:[row,source],approval_snapshots:retained,calculation_provenance:[proof],validation_errors:[validation],
        qc_spike_assessments:[],audit_events:[],issued_certificate:null,certificate_amendments:[]};
      for(const [payload,projectId] of [[labPayload,undefined],[projectPayload,'p']] as const){
        const checked=verifyArchiveContents(JSON.stringify(payload),'actor','lab',projectId);
        if(valid)await expect(checked).resolves.toBeUndefined();
        else await expect(checked).rejects.toThrow('current calculated approval evidence changed');
      }
    };
    await checks(current,[currentApproval],true);
    await checks({...current,approved_at:'2026-12-14T07:00:00.123456-05:00'},[currentApproval],true);
    await checks(current,[],false);
    await checks({...current,approved_at:'2026-12-14T12:00:00.123457+00:00'},[currentApproval],false);
    await checks({...current,approved_by:'another-qa'},[currentApproval],false);
    await checks({...current,revision_number:3},[currentApproval],false);
    await checks(current,[{...currentApproval,analytical_value:{...currentApproval.analytical_value,
      calculation_provenance_id:null}}],false);
  });
  it('refuses matched source approvals that are derived, unclassified, or carry a calculation reference in either archive',async()=>{
    for(const analytical_value of [{canonical_value:40,is_calculated:true},{canonical_value:40},{canonical_value:40,is_calculated:false,calculation_provenance_id:'other-proof'}]){
      const input={...sourceApproval,analytical_value};
      const payload={...complete,approval_snapshots:[approval,input],result_calculation_provenance:[{...proof,input_snapshots:[input]}]};
      await expect(verifyArchiveContents(JSON.stringify(payload),'actor','lab')).rejects.toThrow(/not measured evidence|historical calculation proof changed/);
      const projectPayload={...project,coverage:{full_laboratory_backup:false,issued_certificate:false},samples:[s],results:[r,source],approval_snapshots:[approval,input],calculation_provenance:[{...proof,input_snapshots:[input]}],validation_errors:[validation],qc_spike_assessments:[],audit_events:[],issued_certificate:null,certificate_amendments:[]};
      await expect(verifyArchiveContents(JSON.stringify(projectPayload),'actor','lab','p')).rejects.toThrow(/not measured evidence|historical calculation proof changed/);
    }
  });
  it('rejects a changed historical input value or metadata even when identity and microsecond revision match',async()=>{
    const historical={...sourceApproval,metadata:{method:'Synthetic Method'},analytical_value:{canonical_value:40,is_calculated:false}};
    const archived={...complete,approval_snapshots:[approval,historical],result_calculation_provenance:[{...proof,input_snapshots:[historical]}]};
    await expect(verifyArchiveContents(JSON.stringify(archived),'actor','lab')).resolves.toBeUndefined();
    for(const captured of [{...historical,metadata:{method:'Other Method'}},{...historical,analytical_value:{...historical.analytical_value,canonical_value:50}}]){
      await expect(verifyArchiveContents(JSON.stringify({...archived,result_calculation_provenance:[{...proof,input_snapshots:[captured]}]}),'actor','lab')).rejects.toThrow('input evidence changed');
    }
    const precise={...historical,analytical_value:{canonical_value:'EXACT',is_calculated:false}};
    const raw=JSON.stringify({...archived,approval_snapshots:[approval,precise],result_calculation_provenance:[{...proof,input_snapshots:[precise]}]});
    const good=raw.split('"EXACT"').join('9007199254740992');
    const bad=raw.replace('"EXACT"','9007199254740992').replace('"EXACT"','9007199254740993');
    expect(JSON.stringify(JSON.parse(good))).toBe(JSON.stringify(JSON.parse(bad)));
    await expect(verifyArchiveContents(good,'actor','lab')).resolves.toBeUndefined();
    await expect(verifyArchiveContents(bad,'actor','lab')).rejects.toThrow('input evidence changed');
  });

});



describe('QC archive evidence',()=>{
  it('rejects missing and foreign QC collections and orphaned sources',async()=>{
    const collections=Object.fromEntries(['clients','projects','samples','results','departments','parameters','parameter_configs','methods','test_packages','test_package_parameters','calculation_rule_configs','validation_rule_configs','validation_errors','compliance_documents','user_roles','result_calculation_provenance','profiles','lab_settings','lab_matrices','lab_starter_packs','approval_snapshots','qc_spike_assessments','audit_events','issued_certificates','certificate_amendments'].map(k=>[k,[]]));
    const payload={...collections,schema_version:1,archive_type:'laboratory_operational_records',organization_id:'lab',exported_by:'actor',organization:{id:'lab'},coverage:{full_database_backup:false}};
    await expect(verifyArchiveContents(JSON.stringify(payload),'actor','lab')).resolves.toBeUndefined();
    await expect(verifyArchiveContents(JSON.stringify({...payload,qc_spike_assessments:undefined}),'actor','lab')).rejects.toThrow('collection identity');
    await expect(verifyArchiveContents(JSON.stringify({...payload,qc_spike_assessments:[{organization_id:'other'}]}),'actor','lab')).rejects.toThrow('collection identity');
    await expect(verifyArchiveContents(JSON.stringify({...payload,qc_spike_assessments:[{id:'q',organization_id:'lab',sample_id:'missing',native_sample_id:'other'}]}),'actor','lab')).rejects.toThrow('QC assessment scope');
  });
});
