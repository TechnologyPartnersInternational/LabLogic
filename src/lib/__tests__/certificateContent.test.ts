import { jsPDF } from 'jspdf';
import { renderCertificateWith } from '../../../supabase/functions/issue-certificate/pdf';
import { describe,expect,it,vi } from 'vitest';
import { reportValue,certificateLines } from '../../../supabase/functions/issue-certificate/content';
import { decodeCertificateLogo, encodeCertificateLogo, CERTIFICATE_LOGO_WIDTH, CERTIFICATE_LOGO_HEIGHT } from '../../../supabase/functions/_shared/certificateLogo';
const meta={canonical_unit:'mg/L as CaCO3',mdl_text:'0.1',loq_text:'0.5',parameter_name:'Total hardness',parameter_abbr:'TH',method_code:'CALC_TH'};
const value={entered_value:'174.3',entered_unit:'mg/L as CaCO3',canonical_unit:'mg/L as CaCO3',canonical_value_text:'174.3',is_calculated:true,is_below_mdl:false,qualifier:null};
const sample={result_id:'derived',sample_id:'HARD-S1',matrix:'surface_water',metadata:meta,analytical_value:value,approved_at:'2026-12-12T13:00:00Z',approver_name:'Synthetic QA'};
const source={schema_version:1,version:1,include_calculated:true,lab_name:'Synthetic lab',certificate_number:'COA-SYNTHETIC',release_date:'2026-12-12',client_name:'Synthetic client',project_code:'HARD-01',project_title:'Synthetic hardness',released_by:'Synthetic release officer',issuer_name:'Synthetic QA',results:[sample,{...sample,result_id:'measured',metadata:{...meta,method_code:'HARD-M'},analytical_value:{...value,entered_value:'150',canonical_value_text:'150',is_calculated:false}}]};
describe('permanent certificate content',()=>{
 it('renders only the issued regulatory programme and preserves historical absence',()=>{
   const manifest={...source,regulatory_program:'Synthetic discharge programme'};
   expect(certificateLines(manifest)).toContain('Regulatory programme: Synthetic discharge programme');
   expect(atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})))).toContain('Regulatory programme: Synthetic discharge programme');
   expect(certificateLines(source).some(line=>line.startsWith('Regulatory programme:'))).toBe(false);
   expect(certificateLines({...source,regulatory_program:null})).toContain('Regulatory programme: Not recorded');
   expect(()=>certificateLines({...source,regulatory_program:17})).toThrow();
 });
 it('embeds only bounded opaque raster pixels, retaining original branding and rejecting non-raster input',()=>{
   const count=CERTIFICATE_LOGO_WIDTH*CERTIFICATE_LOGO_HEIGHT;
   const red='/wAA'.repeat(count);
   const raster=decodeCertificateLogo(red);
   expect(Array.from(raster.data.slice(0,8))).toEqual([255,0,0,255,255,0,0,255]);
   expect(encodeCertificateLogo(raster.data)).toBe(red);
   const transparent=new Uint8ClampedArray(count*4);
   expect(encodeCertificateLogo(transparent)).toBe('////'.repeat(count));
   const manifest={...source,lab_certificate_logo_rgb:red};
   const raw=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(raw).toContain('/Subtype /Image');
   expect(raw).toContain('/Width 240');
   expect(raw).toContain('/Height 120');
   expect(raw).toContain('Result: 174.3 mg/L as CaCO3');
   const plain=atob(renderCertificateWith(source,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(plain).not.toContain('/Subtype /Image');
   for(const invalid of ['https://synthetic.test/logo.png',red.slice(4),red+'AAAA',red.slice(0,-1)+'=',null])
     expect(()=>renderCertificateWith({...source,lab_certificate_logo_rgb:invalid},new jsPDF({unit:'mm',format:'a4'}))).toThrow('Invalid certificate logo raster');
 });
 it('keeps measured and final calculated hardness distinct with named approver and fixed release date',()=>{
   const text=certificateLines(source).join('\n');
   expect(text).toContain('Result: 174.3 mg/L as CaCO3');
   expect(text).toContain('Result: 150 mg/L as CaCO3');
   expect(text).not.toContain('149.3');
   expect(text).toContain('Total hardness (TH) - calculated');
   expect(text).toContain('Total hardness (TH) - measured');
   expect(text).toContain('Recorded release date: 2026-12-12');
   expect(text).toContain('Certificate issue date: 2026-12-12');
   expect(text).toContain('Authenticated QA issuance authorization: Synthetic QA');
 });
 it('retains the recorded release date when rendered on a later calendar day',()=>{
   // Pure renderer regression only: actual immutable retrieval is checked by
   // the local edge/browser test. PDF creation metadata need not be identical
   // for two independently generated documents.
   vi.useFakeTimers({toFake:['Date']});
   try {
     vi.setSystemTime(new Date('2026-12-12T10:00:00Z'));
     const initial=certificateLines(source);
     const first=atob(renderCertificateWith(source,new jsPDF({unit:'mm',format:'a4',compress:false})));
     vi.setSystemTime(new Date('2027-01-02T10:00:00Z'));
     const later=atob(renderCertificateWith(source,new jsPDF({unit:'mm',format:'a4',compress:false})));
     expect(certificateLines(source)).toEqual(initial);
     for(const raw of [first,later]){
       expect(raw).toContain('Recorded release date: 2026-12-12');
       expect(raw).not.toContain('Recorded release date: 2027-01-02');
       expect(raw).toContain('Certificate issue date: 2026-12-12');
       expect(raw).not.toContain('Certificate issue date: 2027-01-02');
     }
   } finally { vi.useRealTimers(); }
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
 it('renders each recorded analysis date from its own immutable result evidence and never invents missing dates',()=>{
   const manifest={...source,analysis_start:'2026-12-01',analysis_end:'2026-12-12',results:[
     {...source.results[0],analytical_value:{...source.results[0].analytical_value,analysis_date:'2026-12-09'}},
     {...source.results[1],analytical_value:{...source.results[1].analytical_value,analysis_date:null}}
   ]};
   const original=JSON.stringify(manifest);
   const blocks=certificateLines(manifest).join('\n').split('\n\n');
   expect(blocks[1]).toContain('Result: 174.3 mg/L as CaCO3\nRecorded analysis date: 2026-12-09');
   expect(blocks[2]).toContain('Result: 150 mg/L as CaCO3\nRecorded analysis date: Not recorded');
   const raw=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(raw).toContain('Recorded analysis date: 2026-12-09');
   expect(raw).toContain('Recorded analysis date: Not recorded');
   expect(certificateLines(source).join('\n')).not.toContain('Recorded analysis date:');
   expect(JSON.stringify(manifest)).toBe(original);
   for(const invalid of ['2026-02-30','2026-12-09T00:00:00Z','',5]){
     expect(()=>certificateLines({...manifest,results:[{...manifest.results[0],analytical_value:{
       ...manifest.results[0].analytical_value,analysis_date:invalid}}]})).toThrow();
   }
 });
 it('renders actual approval instants in WAT across midnight without changing the recorded release date or source',()=>{
   const manifest={...source,release_date:'2027-01-01',results:[
     {...source.results[0],approved_at:'2026-12-31T22:59:59.999999Z'},
     {...source.results[1],approved_at:'2026-12-31T23:00:00.000001Z'}
   ]};
   const original=JSON.stringify(manifest);
   const text=certificateLines(manifest).join('\n');
   expect(text).toContain('Approved by: Synthetic QA | 31 Dec 2026, 23:59:59.999999 WAT');
   expect(text).toContain('Approved by: Synthetic QA | 01 Jan 2027, 00:00:00.000001 WAT');
   expect(text).toContain('Recorded release date: 2027-01-01');
   expect(text).toContain('Certificate issue date: 2027-01-01');
   const raw=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(raw).toContain('31 Dec 2026, 23:59:59.999999 WAT');
   expect(raw).toContain('01 Jan 2027, 00:00:00.000001 WAT');
   expect(raw).not.toContain('2026-12-31T23:00:00.000001Z');
   expect(JSON.stringify(manifest)).toBe(original);
   expect(()=>certificateLines({...manifest,results:[{...manifest.results[0],approved_at:'2026-12-31T23:00:00'}]})).toThrow('Invalid recorded approval timestamp');
 });
 it('prints recorded laboratory identity and contact fields without inventing missing accreditation',()=>{
   const manifest={...source,lab_name:'Independent synthetic lab',lab_address:'Synthetic address',lab_phone:'+234 555 0100',lab_email:'lab@synthetic.test',lab_accreditation:' '};
   const lines=certificateLines(manifest).join('\n');
   expect(lines).toContain('Independent synthetic lab');
   expect(lines).toContain('Laboratory address: Synthetic address');
   expect(lines).toContain('Laboratory phone: +234 555 0100');
   expect(lines).toContain('Laboratory email: lab@synthetic.test');
   expect(lines).toContain('Recorded accreditation: Not recorded');
   const raw=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(raw).toContain('Independent synthetic lab');
   expect(raw).toContain('lab@synthetic.test');
   expect(certificateLines(source).join('\n')).not.toContain('Laboratory phone:');
 });
 it('repeats the registered laboratory and exact certificate identity on every page, regardless of optional branding fields',()=>{
   const manifest={...source,lab_name:'Independent synthetic lab',lab_phone:'+234 555 0100',
     lab_email:'lab@synthetic.test',lab_manager_name:'Recorded manager',lab_qa_contact_name:'Recorded QA contact',
     results:Array.from({length:30},(_,i)=>({...sample,result_id:'footer-'+i,sample_id:'FOOTER-'+i}))};
   const doc=new jsPDF({unit:'mm',format:'a4',compress:false});
   const raw=atob(renderCertificateWith(manifest,doc));
   const count=doc.getNumberOfPages();
   expect(count).toBeGreaterThan(1);
   for(let page=1;page<=count;page++){
     const stream=raw.split('endstream').find(s=>s.includes('Page '+page+' of '+count+')'));
     expect(stream).toBeDefined();
     expect(stream).toContain('Laboratory: Independent synthetic lab');
     expect(stream).toContain('Certificate of analysis: COA-SYNTHETIC | Version 1 | Page '+page+' of '+count);
     expect(stream).not.toContain('Laboratory phone: +234 555 0100 | Page');
   }
 });
 it('prints recorded contacts separately from the authenticated approver, without changing older manifests',()=>{
   const manifest={...source,lab_manager_name:'Synthetic manager contact',lab_qa_contact_name:'Synthetic QA contact'};
   const lines=certificateLines(manifest).join('\n');
   expect(lines).toContain('Recorded laboratory manager (contact): Synthetic manager contact');
   expect(lines).toContain('Recorded QA contact: Synthetic QA contact');
   expect(lines).toContain('Authenticated QA issuance authorization: Synthetic QA');
   expect(lines).not.toContain('Authenticated QA issuance authorization: Synthetic QA contact');
   const raw=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(raw).toContain('Synthetic manager contact');
   expect(raw).toContain('Synthetic QA contact');
   expect(certificateLines(source).join('\n')).not.toContain('Recorded QA contact:');
 });
 it('preserves qualifiers and rejects conflicting units',()=>{
   expect(reportValue({...value,entered_value:'<0.5',qualifier:'<'},meta)).toBe('<0.5');
   expect(reportValue({...value,entered_value:'0.2',qualifier:'below_loq'},meta)).toBe('<LOQ');
   expect(reportValue({...value,entered_value:'ND',qualifier:'non_detect'},meta)).toBe('ND');
    expect(reportValue({...value,entered_value:'Nil',qualifier:'Nil',canonical_value_text:null,is_calculated:false},meta)).toBe('Nil');
    expect(()=>reportValue({...value,entered_value:'Nil',qualifier:'Nil',canonical_value_text:'0',is_calculated:false},meta)).toThrow();
   expect(()=>reportValue({...value,canonical_unit:'g/L'},meta)).toThrow();
 });
 it('labels a scope-only amended certificate and rejects malformed version evidence',()=>{
   const amended={...source,version:2,amends_version:1,original_certificate_number:source.certificate_number,
     amendment_reason:'Correct reporting scope',amendment_date:'2026-12-13',include_calculated:false,excluded_calculated_count:1,
     results:[source.results[1]]};
   const text=certificateLines(amended).join('\n');
   expect(text).toContain('Version 2');
   expect(text).toContain('AMENDED CERTIFICATE - supersedes version 1');
   expect(text).toContain('Original certificate: COA-SYNTHETIC | Version 1');
   expect(text).toContain('Reason (reporting scope only): Correct reporting scope');
   expect(text).toContain('Amendment date: 2026-12-13');
   expect(text).toContain('Recorded release date: 2026-12-12');
   expect(text).toContain('Certificate issue date: 2026-12-12');
   expect(text).toContain('Result: 150 mg/L as CaCO3');
   expect(text).not.toContain('174.3');
   expect(()=>certificateLines({...amended,amends_version:0})).toThrow();
   expect(()=>certificateLines({...amended,amendment_reason:''})).toThrow();
   expect(()=>certificateLines({...amended,results:source.results})).toThrow();
   expect(()=>certificateLines({...amended,original_certificate_number:'OTHER'})).toThrow();
 });
 it('labels analytical amendments separately and retains original date and revised approval evidence in the PDF',()=>{
   const corrected={...source.results[1],analytical_value:{...source.results[1].analytical_value,entered_value:'160',canonical_value_text:'160'},approved_at:'2026-12-14T13:00:00Z',approver_name:'Fresh QA',analytical_correction:{reason:'Verified transcription'}};
   const amended={...source,version:2,amends_version:1,original_certificate_number:source.certificate_number,
     amendment_kind:'analytical',analytical_amendment_request_id:'f6300000-0000-4000-8000-000000000027',analytical_source_pdf_sha256:'a'.repeat(64),
     amendment_reason:'Correct analytical transcription',amendment_date:'2026-12-14',results:[source.results[0],corrected]};
   const lines=certificateLines(amended).join('\n');
   expect(lines).toContain('Reason (analytical correction): Correct analytical transcription');
   expect(lines).toContain('Analytical correction: Verified transcription');
   expect(lines).toContain('Result: 160 mg/L as CaCO3');
   expect(lines).toContain('Approved by: Fresh QA');
   expect(lines).toContain('Certificate issue date: 2026-12-12');
   expect(lines).toContain('Amendment date: 2026-12-14');
   expect(lines).not.toContain('Result: 150 mg/L as CaCO3');
   expect(lines).not.toContain('reporting scope only');
   expect(()=>certificateLines({...amended,analytical_source_pdf_sha256:'invalid'})).toThrow();
   const pdf=atob(renderCertificateWith(amended,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(pdf).toContain('Result: 160 mg/L as CaCO3');
   expect(pdf).not.toContain('Result: 150 mg/L as CaCO3');
 });
 it('renders recorded sampling metadata, counts distinct samples, and leaves legacy manifests readable',()=>{
   const extended={...source,report_metadata_version:1,sample_count:1,sampler_name:'Synthetic Sampler',sampler_company:'Synthetic Sampling Co',
     results:source.results.map(r=>({...r,sampling_type:'grab',collection_time:'09:15:00',container_types:['Glass','Plastic'],container_count:2}))};
   const text=certificateLines(extended).join('\n');
   expect(text).toContain('Number of samples: 1');
   expect(text).toContain('Sampled by: Synthetic Sampler | Company: Synthetic Sampling Co');
   expect(text).toContain('Sampling type: grab | Time: 09:15:00');
   expect(text).toContain('Containers: Glass, Plastic | Count: 2');
   const doc=new jsPDF({unit:'mm',format:'a4',compress:false});
   expect(atob(renderCertificateWith(extended,doc))).toContain('Sampling type: grab');
   expect(certificateLines(source).join('\n')).not.toContain('Sampled by:');
   expect(()=>certificateLines({...extended,sample_count:2})).toThrow();
   expect(()=>certificateLines({...extended,report_metadata_version:3})).toThrow();
   const missing={...extended,sampler_name:null,sampler_company:' ',results:extended.results.map(r=>({...r,container_types:null,container_count:null,collection_time:null}))};
   expect(certificateLines(missing).join('\n')).toContain('Sampled by: Not recorded | Company: Not recorded');
   expect(certificateLines(missing).join('\n')).toContain('Containers: Not recorded | Count: Not recorded');
 });
 it('renders version-2 recorded condition evidence in the actual PDF, without altering legacy report content',()=>{
   const extended={...source,report_metadata_version:2,sample_count:1,results:source.results.map(r=>({...r,
      sample_record_id:'11111111-1111-4111-8111-111111111111',sample_condition:{plastic:'intact',glass:'seal_broken'},preservation_type:'Ice (4 C)'}))};
   const text=certificateLines(extended).join('\n');
   expect(text).toContain('Sample condition: glass: seal_broken; plastic: intact');
   expect(text).toContain('Preservation: Ice (4 C)');
   const doc=new jsPDF({unit:'mm',format:'a4',compress:false});
   expect(atob(renderCertificateWith(extended,doc))).toContain('Sample condition: glass: seal_broken; plastic: intact');
   expect(certificateLines({...extended,report_metadata_version:1}).join('\n')).not.toContain('Sample condition:');
   expect(certificateLines({...extended,results:extended.results.map(r=>({...r,sample_condition:null,preservation_type:null}))}).join('\n')).toContain('Sample condition: Not recorded');
   expect(certificateLines({...extended,results:extended.results.map(r=>({...r,sample_condition:'leaking'}))}).join('\n')).toContain('Sample condition: leaking');
   expect(()=>certificateLines({...extended,results:extended.results.map(r=>({...r,sample_condition:{glass:true}}))})).toThrow();
   expect(()=>certificateLines({...extended,results:source.results})).toThrow();
 });
 it('counts distinct sample records with repeated laboratory IDs at different depths and renders both',()=>{
   const a={...source.results[0],sample_record_id:'11111111-1111-4111-8111-111111111111',sample_id:'SYN-DEPTH',matrix:'sediment',depth:'0-10 cm',sample_condition:null,preservation_type:null};
   const b={...source.results[1],sample_record_id:'22222222-2222-4222-8222-222222222222',sample_id:'SYN-DEPTH',matrix:'sediment',depth:'10-20 cm',sample_condition:null,preservation_type:null};
   const manifest={...source,report_metadata_version:2,sample_count:2,results:[a,b]};
   const lines=certificateLines(manifest).join('\n');
   expect(lines).toContain('Number of samples: 2');
   expect(lines).toContain('Depth: 0-10 cm');
   expect(lines).toContain('Depth: 10-20 cm');
   const raw=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(raw).toContain('Depth: 0-10 cm');
   expect(raw).toContain('Depth: 10-20 cm');
   expect(()=>certificateLines({...manifest,sample_count:1})).toThrow('Certificate sample count mismatch');
   expect(()=>certificateLines({...manifest,results:[a,{...b,sample_record_id:a.sample_record_id}]})).toThrow('Conflicting certificate sample evidence');
   expect(()=>certificateLines({...manifest,results:[a,{...b,sample_record_id:undefined}]})).toThrow('Missing stable certificate sample identity');
 });
 it('preserves the micro sign and unambiguous scientific scripts in the issued PDF',()=>{
   const metadata={...meta,canonical_unit:'μg/m³',parameter_name:'NO₃⁻ and test 10⁻¹²'};
   const result={...sample,metadata,analytical_value:{...value,entered_unit:'μg/m³',canonical_unit:'μg/m³',entered_value:'7.50×10¹',canonical_value_text:'75'}};
   const manifest={...source,results:[result]};
   const lines=certificateLines(manifest).join('\n');
   expect(lines).toContain('Result: 7.50×10¹ µg/m³');
   expect(lines).toContain('NO_(3)^(-)');
   expect(lines).toContain('10^(-12)');
   const raw=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(raw).toContain('7.50×10¹ µg/m³');
   expect(raw).not.toContain('7.50x101');
 });
 it('keeps each ordinary analytical record together across a large multi-page PDF',()=>{
   const results=Array.from({length:35},(_,i)=>({...sample,result_id:'r-'+i,sample_id:'SYN-'+i,
     metadata:{...meta,parameter_name:('Long analyte name '+i+' ').repeat(8)},
     analytical_value:{...value,entered_value:String(1000+i),canonical_value_text:String(1000+i)}}));
   const doc=new jsPDF({unit:'mm',format:'a4',compress:false});
   const raw=atob(renderCertificateWith({...source,results},doc));
   expect(doc.getNumberOfPages()).toBeGreaterThan(3);
   const streams=raw.split('endstream');
   for(let i=0;i<results.length;i++){
     const stream=streams.find(s=>s.includes('Sample: SYN-'+i+' |'));
     expect(stream).toBeDefined();
     expect(stream).toContain('Result: '+(1000+i)+' mg/L as CaCO3');
     expect(stream).toContain('Result record '+(i+1)+' of '+results.length);
   }
 });
 it('groups issued analytical records by exact matrix/location and prints reporting metadata below their table (#39)',()=>{
   const results=[
     {...sample,result_id:'g0',sample_id:'GROUP-A1',matrix:'surface_water',location:'Station East',analytical_value:{...value,entered_value:'1000',canonical_value_text:'1000'}},
     {...sample,result_id:'g1',sample_id:'GROUP-B1',matrix:'sediment',location:'Station East',analytical_value:{...value,entered_value:'1001',canonical_value_text:'1001'}},
     {...sample,result_id:'g2',sample_id:'GROUP-A2',matrix:'surface_water',location:'Station East',analytical_value:{...value,entered_value:'1002',canonical_value_text:'1002'}},
     {...sample,result_id:'g3',sample_id:'GROUP-C1',matrix:'surface_water',location:'Station West',analytical_value:{...value,entered_value:'1003',canonical_value_text:'1003'}}
   ];
   const manifest={...source,results},original=JSON.stringify(manifest);
   const doc=new jsPDF({unit:'mm',format:'a4',compress:false});
   const text=vi.spyOn(doc,'text'),rect=vi.spyOn(doc,'rect');
   const raw=atob(renderCertificateWith(manifest,doc));
   const drawn=text.mock.calls.map(call=>call[0]);
   expect(drawn.indexOf('Sample: GROUP-A2 | Field ID: Not recorded')).toBeLessThan(drawn.indexOf('Sample: GROUP-B1 | Field ID: Not recorded'));
   for(const group of ['Matrix: surface_water | Location: Station East','Matrix: sediment | Location: Station East','Matrix: surface_water | Location: Station West']) expect(drawn).toContain(group);
   for(let i=0;i<4;i++){
     const pos=drawn.indexOf('Result: '+(1000+i)+' mg/L as CaCO3');
     expect(pos).toBeGreaterThan(-1);
     expect(drawn.slice(pos+1,pos+5)).toEqual(['Reporting metadata','Unit: mg/L as CaCO3','MDL: 0.1 | LOQ: 0.5 | Method: CALC_TH','Approved by: Synthetic QA | 12 Dec 2026, 14:00:00 WAT']);
     expect(raw).toContain('Result: '+(1000+i)+' mg/L as CaCO3');
   }
   expect(rect.mock.calls.length).toBeGreaterThanOrEqual(8);
   expect(JSON.stringify(manifest)).toBe(original);
 });
 it('prints every value in a large interleaved, multi-location issued project without mixing recorded methods (#39)',()=>{
   const results=Array.from({length:156},(_,i)=>{
     const sampleIndex=i%12,parameterIndex=Math.floor(i/12);
     return {...sample,result_id:'large-'+i,sample_id:'LARGE-'+sampleIndex,
       sample_record_id:'11111111-1111-4111-8111-'+String(sampleIndex+1).padStart(12,'0'),
       matrix:sampleIndex%2?'surface_water':'sediment',location:'Station '+(sampleIndex%3),
       sample_condition:null,preservation_type:null,
       metadata:{...meta,parameter_name:'Long parameter '+parameterIndex+' NO₃⁻',method_code:'METHOD-'+i},
       analytical_value:{...value,entered_value:String(2000+i),canonical_value_text:String(2000+i)}};
   });
   const doc=new jsPDF({unit:'mm',format:'a4',compress:false});
   const text=vi.spyOn(doc,'text'),rect=vi.spyOn(doc,'rect');
   const raw=atob(renderCertificateWith({...source,report_metadata_version:2,sample_count:12,results},doc));
   const drawn=text.mock.calls.map(call=>call[0]);
   expect(drawn.filter(line=>typeof line==='string'&&line.startsWith('Result: '))).toHaveLength(156);
   expect(doc.getNumberOfPages()).toBeGreaterThan(10);
   for(let i=0;i<results.length;i++){
     const pos=drawn.indexOf('Result: '+(2000+i)+' mg/L as CaCO3');
     expect(pos).toBeGreaterThan(-1);
     expect(drawn.slice(pos+1,pos+5)).toContain('MDL: 0.1 | LOQ: 0.5 | Method: METHOD-'+i);
     expect(raw).toContain('Result: '+(2000+i)+' mg/L as CaCO3');
   }
   for(const call of rect.mock.calls){
     expect(call[1]).toBeGreaterThanOrEqual(7);
     expect(call[1]+call[3]).toBeLessThanOrEqual(281);
   }
 });
 it('labels continuation pages for unusually long recorded evidence',()=>{
   const manifest={...source,results:[{...sample,location:('Long recorded location description ').repeat(550)}]};
   const raw=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
   expect(raw).toContain('Result record 1 of 1');
   expect(raw).toContain('Result record 1 of 1 \\(continued\\)');
   expect(raw).toContain('Result: 174.3 mg/L as CaCO3');
 });
 it('renders literal formula-like and markup-like recorded fields in the issued PDF without active actions (#39 #44)',()=>{
   const probe='<script>synthetic</script>';
   const manifest={...source,lab_name:'=1+1 '+probe,project_title:'=2+2 '+probe,
     results:[{...sample,location:'=3+3 '+probe,metadata:{...meta,parameter_name:'=4+4 '+probe}}]};
   const doc=new jsPDF({unit:'mm',format:'a4',compress:false});
   const raw=atob(renderCertificateWith(manifest,doc));
   for(const text of ['=1+1 '+probe,'=2+2 '+probe,'=3+3 '+probe,'=4+4 '+probe])expect(raw).toContain(text);
   expect(raw).not.toMatch(/\/JavaScript\b|\/Launch\b|\/OpenAction\s*<<[^>]*\/JS\b/);
 });
 it('rejects duplicate or unsupported evidence rather than silently corrupting it',()=>{
   expect(()=>certificateLines({...source,results:[sample,sample]})).toThrow();
   expect(()=>certificateLines({...source,issuer_name:''})).toThrow();
   expect(()=>certificateLines({...source,client_name:'客户'})).toThrow();
 });
});

describe('scoped project reports',()=>{
 it('labels the nonfinal scope and omitted samples and retains identity in every PDF footer',()=>{
  const manifest={...source,report_kind:'partial',certificate_number:'PR-11111111111141118111111111111111',
    scoped_report_id:'11111111-1111-4111-8111-111111111111',final_certificate_number:'COA-22222222222242228222222222222222',
    report_metadata_version:2,sample_count:1,results:source.results.map(r=>({...r,
    sample_record_id:'33333333-3333-4333-8333-333333333333',sample_condition:null,preservation_type:null})),
    omitted_samples:[{sample_record_id:'44444444-4444-4444-8444-444444444444',sample_id:'OUTSTANDING-1',status:'in_progress'}]};
  const text=certificateLines(manifest).join('\n');
  expect(text).toContain('PARTIAL REPORT: PR-');
  expect(text).toContain('NOT A FINAL CERTIFICATE');
  expect(text).toContain('Not included: OUTSTANDING-1');
  expect(text).not.toContain('Recorded release date:');
  expect(text).toContain('Scoped report issue date:');
  expect(text).toContain('Final project certificate reference (when issued): COA-');
  const pdf=atob(renderCertificateWith(manifest,new jsPDF({unit:'mm',format:'a4',compress:false})));
  expect(pdf).toContain('PARTIAL REPORT: PR-');
  expect(pdf).toContain('NOT A FINAL CERTIFICATE');
  expect(()=>certificateLines({...manifest,omitted_samples:[]})).toThrow('Invalid scoped report');
  expect(()=>certificateLines({...manifest,omitted_samples:[{...manifest.omitted_samples[0],sample_record_id:manifest.results[0].sample_record_id}]})).toThrow('Duplicate or included omitted sample');
  expect(certificateLines({...manifest,report_kind:'interim',certificate_number:'IR-11111111111141118111111111111111'}).join('\n')).toContain('INTERIM REPORT:');
 });
 it('links earlier reports on a final certificate without relabeling it',()=>{
  const final={...source,prior_scoped_reports:['IR-11111111111141118111111111111111','PR-22222222222242228222222222222222']};
  const text=certificateLines(final).join('\n');
  expect(text).toContain('Certificate of analysis: COA-SYNTHETIC');
  expect(text).toContain('Related earlier scoped report: IR-');
  expect(text).toContain('Related earlier scoped report: PR-');
  expect(text).not.toContain('NOT A FINAL CERTIFICATE');
 });
});
