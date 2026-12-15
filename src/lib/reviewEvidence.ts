import { readAnalyticalValue } from './calculationContext';
import { validateContextualResults, type ContextValidationRow } from './contextualScientificValidation';
import type { RuleConfigs } from './contextualLabCalculations';
import type { ValidationRuleConfig, ValidationResult } from './scientificValidation';

import type { FlagResolution } from './recordedValidationFlags';
type StoredFlag = FlagResolution & { id:string; code:string; message:string; severity:string; created_at:string };
type ProofInput = { result_id:string; parameter:string|null; value:string|null; unit:string|null; approved_at:string|null };
type ReviewProof = { id:string; rule_id:string; formula_version:string; calculated_at:string; output_value:string; output_unit:string; inputs:ProofInput[] };
export type ReviewEvidence = { result_id:string; result_updated_at:string; analyst_name:string|null; flag_count:number; flags:StoredFlag[]; proof:ReviewProof|null };
const object = (v:unknown):v is Record<string,unknown> => !!v && typeof v==='object' && !Array.isArray(v);
const string = (v:unknown):v is string => typeof v==='string';
const nullableString = (v:unknown):v is string|null => v===null || string(v);

export function parseReviewEvidence(value:unknown):ReviewEvidence {
  if(!object(value) || !string(value.result_id) || !string(value.result_updated_at) ||
    !nullableString(value.analyst_name) || typeof value.flag_count!=='number' ||
    !Number.isSafeInteger(value.flag_count) || value.flag_count<0 || !Array.isArray(value.flags) ||
    value.flags.length!==Math.min(value.flag_count,20) ||
    !value.flags.every(f=>object(f) && string(f.id) && string(f.code) && string(f.message) && string(f.severity) &&
      (f.resolved===null || typeof f.resolved==='boolean') && nullableString(f.reason) && string(f.created_at) && nullableString(f.resolved_by) && nullableString(f.resolved_at) && nullableString(f.resolved_by_name) && nullableString(f.resolved_result_updated_at))) {
    throw new Error('Invalid review evidence');
  }
  const p=value.proof;
  if(p!==null && (!object(p) || !string(p.id) || !string(p.rule_id) || !string(p.formula_version) ||
    !string(p.calculated_at) || !string(p.output_value) || !string(p.output_unit) || !Array.isArray(p.inputs) ||
    !p.inputs.length || !p.inputs.every(i=>object(i) && string(i.result_id) &&
      nullableString(i.parameter) && nullableString(i.value) && nullableString(i.unit) && nullableString(i.approved_at)))) {
    throw new Error('Invalid calculation evidence');
  }
  return value as ReviewEvidence;
}

export function attachReviewEvidence<T extends {id:string;updated_at:string;status:string;is_calculated:boolean;calculation_provenance_id:string|null}>(
  rows:readonly T[], raw:readonly unknown[],
): (T & {evidence?:ReviewEvidence})[] {
  const expected=new Map(rows.filter(r=>['pending_review','reviewed','approved'].includes(r.status)).map(r=>[r.id,r]));
  const evidence=new Map<string,ReviewEvidence>();
  for(const entry of raw) {
    const e=parseReviewEvidence(entry), row=expected.get(e.result_id);
    if(!row || evidence.has(e.result_id) || e.result_updated_at!==row.updated_at ||
      (e.proof && (!row.is_calculated || e.proof.id!==row.calculation_provenance_id))) {
      throw new Error('Review evidence changed; reload');
    }
    evidence.set(e.result_id,e);
  }
  if(evidence.size!==expected.size) throw new Error('Incomplete review evidence; reload');
  return rows.map(row=>({...row,evidence:evidence.get(row.id)}));
}

export type ReviewValidationRow = {
  sample_id:string; entered_value:string|null; entered_unit:string|null; canonical_value:number|null;
  canonical_unit:string|null; is_below_mdl:boolean|null; qualifier:string|null; is_calculated:boolean;
  parameter_config:{matrix:string;mdl:number;loq:number;canonical_unit:string;
    parameter:{id:string;name:string;abbreviation:string;analyte_group:string}};
};
/** Current, advisory sample checks over the same visible project rows; no
 * additional lab-wide scan, result mutation, or claim that all checks ran. */
export function sampleReviewAdvisories(rows:readonly ReviewValidationRow[],samples:readonly {id:string;matrix:string}[],
  configs:Record<string,ValidationRuleConfig>,calculations:RuleConfigs):Map<string,ValidationResult[]> {
  const grouped=new Map<string,ContextValidationRow[]>();
  const matrices=new Map(samples.map(s=>[s.id,s.matrix]));
  for(const r of rows) {
    const c=r.parameter_config;
    if(!r.entered_value?.trim() || c.matrix!==matrices.get(r.sample_id)) continue;
    const a:ContextValidationRow={parameterId:c.parameter.id,parameterName:c.parameter.name,abbreviation:c.parameter.abbreviation,
      ...readAnalyticalValue({entered:r.entered_value,enteredUnit:r.entered_unit,canonical:r.canonical_value,
        canonicalUnit:r.canonical_unit,belowMdl:r.is_below_mdl,mdl:c.mdl,loq:c.loq,qualifier:r.qualifier,configUnit:c.canonical_unit}),
      source:r.is_calculated?'calculated':'measured',analyteGroup:c.parameter.analyte_group};
    const group=grouped.get(r.sample_id); if(group)group.push(a);else grouped.set(r.sample_id,[a]);
  }
  return new Map(Array.from(grouped,([id,values])=>[id,validateContextualResults(values,configs,{matrix:matrices.get(id)!},calculations)]));
}
