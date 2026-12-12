import { jsPDF } from 'jspdf';
import { renderCertificateWith } from '../../../supabase/functions/issue-certificate/pdf';
import { describe,expect,it } from 'vitest';
import { reportValue,certificateLines } from '../../../supabase/functions/issue-certificate/content';
const meta={canonical_unit:'mg/L as CaCO3',mdl_text:'0.1',loq_text:'0.5',parameter_name:'Total hardness',parameter_abbr:'TH',method_code:'CALC_TH'};
const value={entered_value:'174.3',entered_unit:'mg/L as CaCO3',canonical_unit:'mg/L as CaCO3',canonical_value_text:'174.3',is_calculated:true,is_below_mdl:false,qualifier:null};
const sample={result_id:'derived',sample_id:'HARD-S1',matrix:'surface_water',metadata:meta,analytical_value:value,approved_at:'2026-12-12T13:00:00Z',approver_name:'Synthetic QA'};
const source={schema_version:1,version:1,include_calculated:true,lab_name:'Synthetic lab',certificate_number:'COA-SYNTHETIC',release_date:'2026-12-12',client_name:'Synthetic client',project_code:'HARD-01',project_title:'Synthetic hardness',released_by:'Synthetic release officer',issuer_name:'Synthetic QA',results:[sample,{...sample,result_id:'measured',metadata:{...meta,method_code:'HARD-M'},analytical_value:{...value,entered_value:'150',canonical_value_text:'150',is_calculated:false}}]};
describe('permanent certificate content',()=>{
 it('keeps measured and final calculated hardness distinct with named approver and fixed release date',()=>{
   const text=certificateLines(source).join('\n');
   expect(text).toContain('Result: 174.3 mg/L as CaCO3');
   expect(text).toContain('Result: 150 mg/L as CaCO3');
   expect(text).not.toContain('149.3');
   expect(text).toContain('Total hardness (TH) - calculated');
   expect(text).toContain('Total hardness (TH) - measured');
   expect(text).toContain('Recorded release date: 2026-12-12');
   expect(text).toContain('Authenticated QA issuance authorization: Synthetic QA');
 });
 it('renders the actual shared drawing code to a PDF containing both analytical values',()=>{
   const doc=new jsPDF({unit:'mm',format:'a4',compress:false});
   const artifact=renderCertificateWith(source,doc);
   const raw=atob(artifact);
   expect(raw.startsWith('%PDF-')).toBe(true);
   expect(raw).toContain('174.3 mg/L as CaCO3');
   expect(raw).toContain('150 mg/L as CaCO3');
   expect(raw).not.toContain('149.3 mg/L as CaCO3');
   expect(doc.getNumberOfPages()).toBeGreaterThan(0);
 });
 it('preserves qualifiers and rejects conflicting units',()=>{
   expect(reportValue({...value,entered_value:'<0.5',qualifier:'<'},meta)).toBe('<0.5');
   expect(reportValue({...value,entered_value:'0.2',qualifier:'below_loq'},meta)).toBe('<LOQ');
   expect(reportValue({...value,entered_value:'ND',qualifier:'non_detect'},meta)).toBe('ND');
   expect(()=>reportValue({...value,canonical_unit:'g/L'},meta)).toThrow();
 });
 it('rejects duplicate or unsupported evidence rather than silently corrupting it',()=>{
   expect(()=>certificateLines({...source,results:[sample,sample]})).toThrow();
   expect(()=>certificateLines({...source,issuer_name:''})).toThrow();
   expect(()=>certificateLines({...source,client_name:'客户'})).toThrow();
 });
});
