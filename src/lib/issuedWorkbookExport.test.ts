import {describe,it,expect} from 'vitest';
import {Workbook,ValueType} from 'exceljs';
import {selectArchivedWorkbook,buildIssuedWorkbook} from './issuedWorkbookExport';
const identity={actor:'admin',lab:'lab',project:'f3300000-0000-4000-8000-000000000008',version:1,sha256:'a'.repeat(64)};
const number='COA-F3300000000040008000000000000008';
const manifest={schema_version:1,version:1,include_calculated:false,certificate_number:number,organization_id:identity.lab,project_id:identity.project,lab_name:'=Synthetic lab',release_date:'2026-12-21',client_name:'Synthetic client',project_code:'SYN',project_title:'Synthetic project',released_by:'Release officer',issuer_name:'QA',regulatory_program:'Synthetic programme',excluded_calculated_count:0,results:[{result_id:'r1',sample_id:'=SAMPLE',matrix:'soil',approved_at:'2026-12-21T12:00:00Z',approver_name:'QA',metadata:{parameter_name:'Metal',parameter_abbr:'M',method_code:'M1',canonical_unit:'mg/kg',mdl_text:'0.1',loq_text:'0.5',decimal_places:2},analytical_value:{entered_value:'1.2',entered_unit:'mg/kg',canonical_unit:'mg/kg',canonical_value_text:'1.2',is_below_mdl:false,is_calculated:false,qualifier:null}}]};
const original={version:1,project_id:identity.project,organization_id:identity.lab,pdf_sha256:identity.sha256,manifest};
const amended={...original,version:2,pdf_sha256:'b'.repeat(64),manifest:{...manifest,version:2,amends_version:1,original_certificate_number:number,amendment_reason:'Correction',amendment_date:'2026-12-22',results:[{...manifest.results[0],analytical_value:{...manifest.results[0].analytical_value,entered_value:'1.25',canonical_value_text:'1.25'}}]}};
const archive={schema_version:1,archive_type:'released_project_records',exported_by:identity.actor,organization_id:identity.lab,project:{id:identity.project,organization_id:identity.lab},issued_certificate:original,certificate_amendments:[amended]};
describe('immutable archived certificate workbook companion',()=>{
 it('retains renderer text, source fingerprint and exact precision in an actual XLSX round trip',async()=>{
   const rows=selectArchivedWorkbook(JSON.stringify(archive),identity);
   expect(rows.results[1][3]).toBe('1.20 mg/kg');
   expect(rows.results[1][5]).toContain('MDL: 0.1 | LOQ: 0.5 | Method: M1');
   expect(rows.summary.flat()).toContain('=Synthetic lab');
   expect(rows.summary.flat()).toContain('Regulatory programme: Synthetic programme');
   expect(rows.summary[0][0]).toContain('historical PDF formatting may differ');
   const data=await buildIssuedWorkbook(rows);const restored=new Workbook();await restored.xlsx.load(data);
   const details=restored.getWorksheet('Certificate details')!;
   expect(details.getCell('A5').value).toBe('=Synthetic lab');
   expect(details.getCell('A5').type).toBe(ValueType.String);
   expect(restored.getWorksheet('Reported results')!.getCell('D2').value).toBe('1.20 mg/kg');
   expect(details.getCell('B4').value).toBe(identity.sha256);
 });
 it('refuses mismatched actor, lab, project, version and fingerprint',()=>{
   for(const patch of [{actor:'other'},{lab:'other'},{project:'other'},{version:3},{sha256:'b'.repeat(64)}])
     expect(()=>selectArchivedWorkbook(JSON.stringify(archive),{...identity,...patch})).toThrow();
 });
 it('refuses duplicate versions and mismatched stored manifest identity',()=>{
   expect(()=>selectArchivedWorkbook(JSON.stringify({...archive,certificate_amendments:[original]}),identity)).toThrow();
   expect(()=>selectArchivedWorkbook(JSON.stringify({...archive,issued_certificate:{...original,manifest:{...manifest,project_id:'other'}}}),identity)).toThrow();
 });
 it('keeps source evidence separate for original and amended versions',()=>{
   const rows=selectArchivedWorkbook(JSON.stringify(archive),{...identity,version:2,sha256:amended.pdf_sha256});
   expect(rows.results[1][3]).toBe('1.25 mg/kg');
   expect(rows.summary.flat()).toContain('AMENDED CERTIFICATE - supersedes version 1');
   expect(selectArchivedWorkbook(JSON.stringify(archive),identity).results[1][3]).toBe('1.20 mg/kg');
 });
});
