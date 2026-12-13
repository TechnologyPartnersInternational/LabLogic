import { CALCULATION_RULES, CalculatedValue } from './labCalculations';
import { CalculationContext, ContextRow, WATER_MATRICES, classifyWater, ecProfile, prepareInputs, canonicalUnit } from './calculationContext';
export interface ContextualValue extends CalculatedValue {
  source: 'calculated' | 'estimated'; sampleId?: string; matrix: string;
  waterClass: string; measured?: ContextRow; inputUnits: Record<string,string>;
}
export type RuleConfigs = Record<string,{enabled:boolean;overrides:Record<string,number>}>;
export function runContextualCalculations(rows: ContextRow[], configs: RuleConfigs|undefined, context: CalculationContext) {
  const calculated: ContextualValue[]=[];
  const skipped: {ruleId:string;reason:string}[]=[];
  const {values,raw,invalid}=prepareInputs(rows);
  const kind=classifyWater(context,values);
  const carbonateRules=new Set(['CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2']);
  const freshwaterOnly=new Set(['CALC_LSI',...carbonateRules]);
  const reject=(ruleId:string,reason:string)=>skipped.push({ruleId,reason});
  for(const rule of CALCULATION_RULES) {
    const id=rule.id, config=configs?.[id];
    if(config&&!config.enabled) {reject(id,'disabled');continue;}
    if(!WATER_MATRICES.has(context.matrix)){reject(id,'not a water matrix');continue;}
    if(freshwaterOnly.has(id)&&kind!=='freshwater'){reject(id,'requires verified freshwater classification');continue;}
    if(id==='CALC_SAR'&&kind!=='freshwater'&&kind!=='brackish'){reject(id,'requires fresh or brackish irrigation water');continue;}
    // Preserve PR #52's freshwater approximation only with an explicit SOP approval.
    if(freshwaterOnly.has(id)&&config?.overrides?.freshwater_method_approved!==1){reject(id,'freshwater method not approved');continue;}
    if(carbonateRules.has(id)){
      const maxPH=config?.overrides?.carbonate_max_ph??8.3;
      // The old conservative range remains the default. A lab may opt into a
      // validated range up to the engineering ceiling, never by inference.
      if(!Number.isFinite(maxPH)||maxPH<8.3||maxPH>10||invalid.has('Temperature')||
        values.Temperature===undefined||Math.abs(values.Temperature-25)>0.5||
        values.pH===undefined||values.Alkalinity===undefined||values.pH<4.5||values.pH>maxPH||
        (id==='CALC_OH'&&values.pH<8.3)||
        (values.pH>=8.3&&5*Math.pow(10,values.pH-10)>values.Alkalinity)){
        reject(id,'outside approved carbonate approximation range or inconsistent alkalinity');continue;
      }
    }
    const params=[...rule.inputParams,...(rule.optionalParams??[]),...(carbonateRules.has(id)?['Temperature']:[])];
    if(params.some(p=>invalid.has(p))||rule.inputParams.some(p=>values[p]===undefined)){reject(id,'missing, ambiguous, duplicate or incompatible input');continue;}
    const inputs=Object.fromEntries(params.filter(p=>values[p]!==undefined).map(p=>[p,values[p]]));
    let overrides=config?.overrides??{};
    let description=rule.formulaDescription;
    if(id==='CALC_TDS_EC'){
      const profile=ecProfile(kind,overrides,inputs.EC,raw.EC);
      if(!profile){reject(id,'no approved EC25 profile or outside calibration range');continue;}
      overrides={ec_factor:profile.factor};
      description=`EC at 25 °C × ${profile.factor} (${kind}; ${profile.min}–${profile.max} µS/cm)`;
    } else if(['CALC_TH','CALC_CA_H','CALC_MG_H','CALC_FREE_CO2'].includes(id)) {
      // Stoichiometric factors are fixed. Do not inherit arbitrary historical overrides.
      overrides={};
    }
    if(id==='CALC_LSI'&&(inputs.TDS<=0||inputs.TDS>1000||inputs.Alkalinity<=0||inputs.Temperature<0||inputs.Temperature>60||(inputs['Ca Hardness']??inputs.Ca??0)<=0)){reject(id,'outside LSI domain');continue;}
    // Carbonate species are estimates, not approved reportable measurements.
    const result=rule.calculate(inputs,overrides);
    if(result===null||!Number.isFinite(result)){reject(id,'invalid formula domain');continue;}
    const outputKey=rule.outputParam.replace(/ \(calc\)$/,'');
    calculated.push({ruleId:id,ruleName:rule.name,category:rule.category,outputParam:rule.outputParam,
      outputUnit:['CALC_ORG_N','CALC_TN'].includes(id)?'mg/L as N':rule.outputUnit,
      value:Number(result.toFixed(rule.decimalPlaces)),formulaDescription:description,inputValues:inputs,decimalPlaces:rule.decimalPlaces,
      source:id==='CALC_TDS_EC'||freshwaterOnly.has(id)?'estimated':'calculated',sampleId:context.sampleId,matrix:context.matrix,waterClass:kind,
      measured:raw[outputKey],inputUnits:Object.fromEntries(Object.keys(inputs).map(p=>[p,canonicalUnit(p)]))});
  }
  return {calculated,skipped};
}
