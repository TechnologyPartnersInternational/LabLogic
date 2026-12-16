import { describe, expect, it } from 'vitest';
import { workingCopyTables, workingCopyCSV } from './workingCopyTables';
const sample = (id:string,matrix:string,depth:string) => ({id,sample_id:'001',field_id:'F',matrix,depth});
const samples=[sample('a','surface_water','1'),sample('b','soil','2'),sample('c','surface_water','3')];
const result=(id:string,i:number,patch:Partial<{sample_id:string;sample_name:string;matrix:string;parameter_abbr:string;parameter_name:string;canonical_unit:string|null;method_code:string;mdl:number;loq:number}>={})=>({
 id,sample_id:samples[i].id,sample_name:samples[i].sample_id,matrix:samples[i].matrix,parameter_abbr:'Ca',
 parameter_name:'Calcium',lab_section:'wet',canonical_unit:'mg/L',mdl:0.1,loq:0.5,method_code:'M1',report_value:'40',...patch,
});
const results=[result('r1',0),result('r2',1,{canonical_unit:'mg/kg',method_code:'S1'}),
 result('r3',2,{method_code:'M2',mdl:0.2}),result('r4',0,{parameter_abbr:'Ca [1]',parameter_name:'Other'}),
 result('r5',0,{parameter_abbr:'Ca (calculated)'})];
describe('matrix-specific analytical working copies',()=>{
 it('keeps depth variants, matrix units, method revisions and measured/derived values distinct without changing source rows',()=>{
  const groups=workingCopyTables(samples,results);
  expect(groups.map(g=>g.matrix)).toEqual(['surface_water','soil']);
  expect(groups[0].samples.map(s=>s.id)).toEqual(['a','c']);
  expect(groups[0].results.map(r=>r.parameter_abbr)).toEqual(['Ca [2]','Ca [3]','Ca [1]','Ca (calculated)']);
  expect(groups[1].results[0].canonical_unit).toBe('mg/kg');
  expect(results[0].parameter_abbr).toBe('Ca');
 });
 it('rejects duplicate records/cells, indistinguishable sample identities, wrong matrix and incomplete metadata',()=>{
  for(const rows of [[...results,result('r1',2)],[...results,result('x',0)],[result('x',0,{matrix:'soil'})],
    [result('x',0,{sample_name:'wrong'})],[result('x',0,{sample_id:'missing'})],[result('x',0,{canonical_unit:null})],[result('x',0,{loq:0})]])
    expect(()=>workingCopyTables(samples,rows)).toThrow();
  expect(()=>workingCopyTables([...samples,sample('d','soil','2')],results)).toThrow();
  expect(()=>workingCopyTables([...samples,samples[0]],results)).toThrow();
  expect(()=>workingCopyTables(samples,results.filter(r=>r.sample_id!=='b'))).toThrow();
  expect(()=>workingCopyTables([],[])).toThrow();
  expect(()=>workingCopyTables(samples,[...results,{...result('blank',0),report_value:' '}])).toThrow();
  expect(()=>workingCopyTables(samples,[...results,result('blank1',0,{parameter_abbr:''}),result('blank2',2,{parameter_abbr:'',method_code:'M2'})])).toThrow();
 });
 it('exports each result with its own matrix, method and limits; labels the copy and escapes formulas',()=>{
  const csv=workingCopyCSV(samples,results,{projectCode:'=formula',includeMethodInfo:true,includeMDLs:true});
  expect(csv.split('\n')).toHaveLength(6);
  expect(csv).toContain("'=formula");
  expect(csv).toContain('soil,2,b,wet,Ca,Calcium,40,mg/kg,0.1,0.5,S1');
  expect(csv).toContain('ANALYTICAL WORKING COPY - NOT ISSUED');
  const minimal=workingCopyCSV(samples,results,{projectCode:'P',includeMethodInfo:false,includeMDLs:false});
  expect(minimal.split('\n')[0]).not.toContain('Method');
  expect(minimal.split('\n')[0]).not.toContain('MDL');
 });
});
