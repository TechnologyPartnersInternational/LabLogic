import {describe,it,expect} from 'vitest';
import {attachReviewEvidence,sampleReviewAdvisories} from './reviewEvidence';
const row={id:'r',updated_at:'2026-12-14T10:00:00Z',status:'reviewed',is_calculated:true,calculation_provenance_id:'p'};
const evidence={result_id:'r',result_updated_at:row.updated_at,analyst_name:null,flag_count:0,flags:[],proof:null};
describe('revision-bound review evidence',()=>{
 it('accepts exactly one matching evidence record and never relabels missing proof as measured',()=>{
  const [out]=attachReviewEvidence([row],[evidence]);expect(out.evidence?.proof).toBeNull();expect(out.is_calculated).toBe(true);
 });
 it('refuses missing, duplicate, foreign, stale or truncated evidence',()=>{
  for(const input of [[],[evidence,evidence],[{...evidence,result_id:'foreign'}],[{...evidence,result_updated_at:'changed'}],[{...evidence,flag_count:1}]]) {
    expect(()=>attachReviewEvidence([row],input)).toThrow();
  }
 });
 it('never attributes a different proof to the current result',()=>{
  expect(()=>attachReviewEvidence([row],[{...evidence,proof:{id:'old',rule_id:'CALC_TH',formula_version:'hardness-v1',calculated_at:row.updated_at,output_value:'149.3',output_unit:'mg/L',inputs:[{result_id:'ca',parameter:'Ca',value:'40',unit:'mg/L',approved_at:row.updated_at}]}}])).toThrow();
 });
 it('uses only visible matching-matrix rows for sample-level advisory checks',()=>{
  const make=(id:string,name:string,value:number,matrix='surface_water')=>({
    sample_id:'s',entered_value:String(value),entered_unit:'mg/L',canonical_value:value,canonical_unit:'mg/L',
    is_below_mdl:false,qualifier:null,is_calculated:false,parameter_config:{matrix,mdl:0,loq:0,canonical_unit:'mg/L',
      parameter:{id,name,abbreviation:id,analyte_group:'Physico-Chemical'}},
  });
  const sample=[{id:'s',matrix:'surface_water'}];
  expect(sampleReviewAdvisories([make('COD','Chemical Oxygen Demand',5),make('BOD','Biological Oxygen Demand',20)],sample,{},{}).get('s')?.some(v=>v.ruleId==='cod_bod_ratio')).toBe(true);
  expect(sampleReviewAdvisories([make('COD','Chemical Oxygen Demand',5),make('BOD','Biological Oxygen Demand',20,'soil')],sample,{},{}).get('s')?.some(v=>v.ruleId==='cod_bod_ratio')).toBe(false);
 });
});
