import { validateSampleResults, SampleResult, ValidationRuleConfig } from './scientificValidation';
import { CalculationContext, ContextRow, prepareInputs, canonicalUnit, classifyWater, ecProfile, WATER_MATRICES } from './calculationContext';
import { RuleConfigs } from './contextualLabCalculations';
import { massValidationGroups } from './massValidationInputs';
export type ContextValidationRow = SampleResult & ContextRow;
/** Keep PR #52's validator formulas but feed the same canonical inputs and gates. */
export function validateContextualResults(rows: ContextValidationRow[], configs: Record<string,ValidationRuleConfig>|undefined, context:CalculationContext, calculationConfigs?:RuleConfigs) {
  const water=WATER_MATRICES.has(context.matrix);
  const target=['tds_conductivity','nitrogen_species','solids_balance','alkalinity_ph','hardness_balance','ionic_balance'];
  const disabled=(rule_id:string):ValidationRuleConfig=>({rule_id,enabled:false,thresholds:{}});
  const cfg={...configs};
  const normalized=prepareInputs(rows);
  const {values,invalid,raw}=normalized;
  // These comparisons must not bypass the common unit/matrix and duplicate
  // gates. Only explicitly comparable measured concentrations are passed to
  // the existing advisory rules; no new laboratory thresholds are imposed.
  const baseline:Record<string,ValidationRuleConfig>={...cfg,...Object.fromEntries(target.map(id=>[id,disabled(id)]))};
  const other=massValidationGroups(rows,context.matrix,water).flatMap(group=>{
    const oxygen=group.basis==='mg/L as O2';
    const groupRules={...baseline,[oxygen?'hydrocarbon_hierarchy':'cod_bod_ratio']:disabled(oxygen?'hydrocarbon_hierarchy':'cod_bod_ratio')};
    return validateSampleResults(group.rows,groupRules)
      // The configured typical wastewater ratio is not a freshwater,
      // groundwater or marine-water acceptance range.
      .filter(v=>v.ruleId!=='OD_002'||context.matrix==='wastewater')
      .map(v=>({...v,message:v.message+' Compared on '+group.basis+' basis; method-dependent advisory.'}));
  });
  if(!water) return other;
  const strict:Record<string,ValidationRuleConfig>={...cfg,hydrocarbon_hierarchy:disabled('hydrocarbon_hierarchy'),cod_bod_ratio:disabled('cod_bod_ratio')};
  const kind=classifyWater(context,values);
  if(kind!=='freshwater') strict.alkalinity_ph=disabled('alkalinity_ph');
  const required=['Ca','Mg','Na','K','Cl','SO4','HCO3'];
  if(required.some(k=>values[k]===undefined)||['CO3','NO3-N'].some(k=>invalid.has(k))) strict.ionic_balance=disabled('ionic_balance');
  if(['TKN','TN','NO3-N','NO2-N','NH3-N'].some(k=>invalid.has(k))) strict.nitrogen_species=disabled('nitrogen_species');
  const ecConfig=calculationConfigs?.CALC_TDS_EC;
  const overrides=ecConfig?.overrides??{};
  const profile=raw.EC&&ecConfig?.enabled!==false?ecProfile(kind,overrides,values.EC,raw.EC):null;
  const tolerance=overrides[`ec_tolerance_${kind}`];
  if(!profile||!Number.isFinite(tolerance)||tolerance<=0||tolerance>=1) strict.tds_conductivity=disabled('tds_conductivity');
  else strict.tds_conductivity={rule_id:'tds_conductivity',enabled:cfg.tds_conductivity?.enabled??true,thresholds:{ratio_min:profile.factor*(1-tolerance),ratio_max:profile.factor*(1+tolerance)}};
  const normalizedRows: SampleResult[]=Object.entries(values).map(([key,value])=>({parameterId:key,abbreviation:key,parameterName:key,value,unit:canonicalUnit(key),analyteGroup:''}));
  return [...other,...validateSampleResults(normalizedRows,strict)];
}
