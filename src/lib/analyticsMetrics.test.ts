import {describe,it,expect} from 'vitest';
import {analyticalSeries,dashboardRows,departmentOptions,type ResultRow,type SampleRow,type ProjectRow} from './analyticsMetrics';
const sample=(over:Partial<SampleRow>={}):SampleRow=>({id:'s',sample_id:'S1',project_id:'p',matrix:'water',status:'received',sample_type:'grab',qc_parent_sample_id:null,created_at:'2026-01-01T00:00:00Z',...over});
const result=(over:Partial<ResultRow>={}):ResultRow=>({id:'r',sample_id:'s',status:'approved',entered_at:'2026-01-02',entered_by:'a',instrument_id:'I1',rejected_at:null,canonical_value:2,canonical_unit:'mg/L',is_below_mdl:false,is_calculated:false,qualifier:null,entered_value:'2',parameter_config_id:'c',parameter_config:{matrix:'water',canonical_unit:'mg/L',mdl:0.1,loq:0.5,method:{code:'M1'},parameter:{name:'Analyte',department_id:'d',lab_section:'wet_chemistry',result_type:'numeric'}},...over});
const project:ProjectRow={id:'p',code:'P1',title:'Project',client_id:'client',status:'completed',client:{name:'Client'},sample_receipt_date:'2026-01-01',results_issued_date:'2026-01-05'};
const all={project:'all',matrix:'all',department:'all'};
describe('analytics read model',()=>{
 it('excludes cancelled records and preserves departmental denominators',()=>{const data=dashboardRows([sample(),sample({id:'cancel',status:'cancelled'}),sample({id:'other'})],[result(),result({id:'rc',sample_id:'cancel'})],[project],[{id:'d',name:'Chemistry'}],{...all,department:'id:d'});expect(data.samples.map(x=>x.id)).toEqual(['s']);expect(data.approved).toBe(1);expect(data.departmentWork).toEqual([{label:'Chemistry',approved:1,pending:0}]);expect(data.avgTat).toBe(4);});
 it('does not invent missing turnaround dates',()=>{const data=dashboardRows([sample()],[],[{...project,results_issued_date:null}],[],all);expect(data.avgTat).toBeNull();expect(data.tat).toEqual([]);});
 it('does not pool different analytical configurations or censored, draft, calculated and wrong-basis values',()=>{const rows=[result(),result({id:'r2',parameter_config_id:'c2'}),result({id:'r3',qualifier:'below_loq'}),result({id:'r4',canonical_value:0.3}),result({id:'r5',is_calculated:true}),result({id:'r6',status:'draft'}),result({id:'r7',canonical_unit:'ug/L'})];const series=analyticalSeries([sample()],rows);expect(series).toHaveLength(2);expect(series.reduce((n,g)=>n+g.points.length,0)).toBe(2);expect(series.reduce((n,g)=>n+g.excluded,0)).toBe(2);});
 it('uses explicit distinct department identities',()=>{const r=result();const q=result({parameter_config:{...r.parameter_config!,parameter:{name:'Another',department_id:'e',lab_section:'wet_chemistry',result_type:'numeric'}}});expect(departmentOptions([r,q],[{id:'d',name:'D'},{id:'e',name:'E'}]).map(x=>x.key)).toEqual(['id:d','id:e']);});
 it('classifies every persisted QC code and excludes cancelled QC',()=>{
  const types=['CS','FB','TB','EB','DUP','MS','MSD'];
  const rows=[sample(),...types.map((sample_type,i)=>sample({id:'qc'+i,sample_type,qc_parent_sample_id:sample_type==='DUP'?'s':null})),sample({id:'cancelled',sample_type:'MS',status:'cancelled'}),sample({id:'unknown',sample_type:'blank'})];
  const data=dashboardRows(rows,[],[project],[],all);
  expect(data.qc.map(s=>s.sample_type)).toEqual(types);
  expect(data.qc.filter(s=>s.qc_parent_sample_id)).toHaveLength(1);
  expect(data.qualityCounts.reduce((n,r)=>n+r.count,0)).toBe(7);
 });
 it('parses approved count notation through the configured result type without treating qualitative or malformed records as numbers',()=>{
  const base=result();
  const cfg=base.parameter_config!;
  const countResult=(id:string,type:'cfu'|'mpn'|'numeric'|'text',entered_value:string,extra:Partial<ResultRow>={})=>result({id,entered_value,canonical_value:75,parameter_config_id:type,parameter_config:{...cfg,parameter:{...cfg.parameter!,result_type:type}},...extra});
  const records=[countResult('cfu','cfu','7.50x10^1'),countResult('mpn','mpn','7.50 × 10^1'),countResult('bad','numeric','7.50x10^1'),countResult('text','text','75'),countResult('censored','mpn','<75'),countResult('nd','cfu','ND'),countResult('nil','cfu','Nil')];
  const series=analyticalSeries([sample()],records);
  expect(series.flatMap(s=>s.points).map(p=>p.value)).toEqual([75,75]);
  expect(series.reduce((n,s)=>n+s.excluded,0)).toBe(5);
 });
 it('does not synthesize commercial client activity when client fields were not fetched',()=>{
  const {client,client_id,...nonCommercialProject}=project;
  expect(dashboardRows([sample()],[],[nonCommercialProject],[],all).clientActivity).toEqual([]);
  expect(dashboardRows([sample()],[],[project],[],all).clientActivity).toEqual([{label:'Client',count:1}]);
 });
});
