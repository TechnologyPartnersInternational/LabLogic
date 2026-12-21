import { describe, it, expect } from 'vitest';
import { ContextRow, prepareInputs, classifyWater, readAnalyticalValue } from '../calculationContext';
import { runContextualCalculations, RuleConfigs } from '../contextualLabCalculations';
import { validateContextualResults } from '../contextualScientificValidation';
const row=(abbreviation:string,value:number|null,unit='mg/L',parameterName=abbreviation):ContextRow=>({abbreviation,parameterName,value,unit,source:'measured'});
const profile=(kind:string,factor:number,min:number,max:number):RuleConfigs=>({CALC_TDS_EC:{enabled:true,overrides:{[`ec_factor_${kind}`]:factor,[`ec_min_${kind}`]:min,[`ec_max_${kind}`]:max}}});
const get=(rows:ContextRow[],id:string,configs?:RuleConfigs,matrix='surface_water')=>runContextualCalculations(rows,configs,{matrix}).calculated.find(c=>c.ruleId===id);
const fresh=[row('Salinity',0.2,'g/kg'),row('Ca',40000,'µg/L'),row('Mg',12),row('EC25',0.5,'mS/cm'),row('TDS',300),row('Total Hardness',145,'mg/L as CaCO3')];
const ions=[row('Ca',40),row('Mg',12),row('Na',23),row('K',3.9),row('Cl',35.5),row('SO4',48),row('HCO3',122)];
describe('issue #32 strict calculations',()=>{
  it('freshwater: units, parallel values and no input mutation',()=>{
    const before=JSON.stringify(fresh);
    const th=get(fresh,'CALC_TH')!;
    expect(th.value).toBe(149.3); expect(th.measured?.value).toBe(145);
    const tds=get(fresh,'CALC_TDS_EC',profile('freshwater',0.65,0,1000))!;
    expect(tds.value).toBe(325);expect(tds.measured?.value).toBe(300);expect(tds.source).toBe('estimated');
    expect(tds.inputValues.EC).toBe(500);expect(JSON.stringify(fresh)).toBe(before);
  });
  it('brackish water uses only its approved factor and blocks freshwater carbonate models',()=>{
    const rows=[row('Salinity',10,'g/kg'),row('EC25',15,'mS/cm'),row('pH',8,'pH'),row('Alkalinity',100,'mg/L as CaCO3'),row('Temp',25,'°C')];
    expect(get(rows,'CALC_TDS_EC',profile('brackish',0.70,10000,20000))?.value).toBe(10500);
    expect(get(rows,'CALC_TDS_EC',profile('freshwater',0.65,0,50000))).toBeUndefined();
    expect(get(rows,'CALC_BICARB',{CALC_BICARB:{enabled:true,overrides:{freshwater_method_approved:1}}})).toBeUndefined();
  });
  it('seawater: no default factor, optional calibrated estimate, hardness valid',()=>{
    const rows=[row('Salinity',35,'g/kg'),row('EC25',53,'mS/cm'),row('Ca',410),row('Mg',1290),row('Na',10800)];
    expect(get(rows,'CALC_TDS_EC')).toBeUndefined();
    expect(get(rows,'CALC_TDS_EC',profile('seawater',0.66,45000,60000))?.value).toBe(34980);
    expect(get(rows,'CALC_TH')?.value).toBeCloseTo(6335.99,1);
    expect(get(rows,'CALC_SAR')).toBeUndefined();
  });
  it.each(['soil','sediment'])('%s: all water formulas blocked even for mg/L extracts',matrix=>{
    const rows=[...fresh,...ions,row('TKN',5,'mg/kg as N')];
    const result=runContextualCalculations(rows,profile('freshwater',0.65,0,1000),{matrix});
    expect(result.calculated).toEqual([]);expect(result.skipped.length).toBeGreaterThan(0);
  });
  it('nitrate species report identical ion and TN balance',()=>{
    const a=[...ions,row('NO3-N',14.01,'mg/L as N'),row('TKN',5,'mg/L as N'),row('NO2-N',0.1,'mg/L as N')];
    const b=[...ions,row('NO3',62,'mg/L as NO3'),row('TKN',5,'mg/L as N'),row('NO2',0.1*46.01/14.01,'mg/L as NO2')];
    expect(get(a,'CALC_ION_BAL')?.value).toBe(get(b,'CALC_ION_BAL')?.value);
    expect(get(a,'CALC_TN')?.value).toBe(19.11);expect(get(b,'CALC_TN')?.value).toBe(19.11);
  });
  it('ambiguous or conflicting nitrogen and duplicate reporting cannot silently enter ion balance',()=>{
    for(const extra of [[row('Nitrate',62)],[row('NO3-N',62,'mg/L as NO3')],[row('NO3',62,'mg/L as NO3'),row('NO3-N',14.01,'mg/L as N')]]){
      expect(get([...ions,...extra],'CALC_ION_BAL')).toBeUndefined();
    }
  });
  it('basis-aware alkalinity and temperature',()=>{
    const v=prepareInputs([row('Alkalinity',2,'meq/L'),row('HCO3',100,'mg/L as CaCO3'),row('Temp',77,'°F')]).values;
    expect(v.Alkalinity).toBe(100);expect(v.HCO3).toBeCloseTo(122.04);expect(v.Temperature).toBe(25);
  });
  it('rejects missing units, solids concentration, ppm, censored and calculated inputs',()=>{
    for(const r of [row('Ca',40,''),row('Ca',40,'mg/kg'),row('Ca',40,'ppm'),{...row('Ca',40),censored:true},{...row('Ca',40),source:'calculated' as const}]){
      expect(get([r,row('Mg',12)],'CALC_TH')).toBeUndefined();
    }
  });
  it('does not extrapolate or assume temperature correction',()=>{
    expect(get(fresh,'CALC_TDS_EC',profile('freshwater',0.65,600,1000))).toBeUndefined();
    expect(get([row('Salinity',0.2,'g/kg'),row('EC',500,'µS/cm')],'CALC_TDS_EC',profile('freshwater',0.65,0,1000))).toBeUndefined();
    expect(get(fresh,'CALC_TDS_EC',{CALC_TDS_EC:{enabled:true,overrides:{ec_factor:0.65}}})).toBeUndefined();
  });
  it('classifies observed salinity without inferring freshness from surface water',()=>{
    expect(classifyWater({matrix:'surface_water'},{})).toBe('unknown');
    expect(classifyWater({matrix:'surface_water'},{Salinity:0.5})).toBe('brackish');
    expect(classifyWater({matrix:'surface_water'},{Salinity:30})).toBe('seawater');
    expect(classifyWater({matrix:'surface_water'},{Salinity:45})).toBe('unknown');
  });
  it('preserves a zero measured result and uses measured Ca hardness for LSI',()=>{
    const rows=[...fresh.filter(r=>r.abbreviation!=='Total Hardness'),row('Total Hardness',0,'mg/L as CaCO3'),row('Ca Hardness',150,'mg/L as CaCO3'),row('pH',7.5,'pH'),row('Temp',25,'°C'),row('Alkalinity',100,'mg/L as CaCO3')];
    expect(get(rows,'CALC_TH')?.measured?.value).toBe(0);
    const lsi=get(rows,'CALC_LSI',{CALC_LSI:{enabled:true,overrides:{freshwater_method_approved:1}}})!;
    expect(lsi.inputValues['Ca Hardness']).toBe(150);
    expect(lsi.value).toBeCloseTo(7.5-((9.3+(Math.log10(300)-1)/10-13.12*Math.log10(298)+34.55)-(Math.log10(150)-0.4+Math.log10(100))),2);
  });
});

describe('shared calculation and QA context',()=>{
  const validationRows=(rows:ContextRow[])=>rows.map(r=>({...r,parameterId:r.abbreviation,analyteGroup:''}));
  it('ionic-balance calculation and warning agree for nitrate as ion',()=>{
    const rows=[...ions.map(r=>r.abbreviation==='Cl'?row('Cl',120):r),row('NO3',62,'mg/L as NO3')];
    const result=get(rows,'CALC_ION_BAL')!;
    const warning=validateContextualResults(validationRows(rows),undefined,{matrix:'surface_water'}).find(v=>v.ruleId==='ION_001')!;
    expect(Number(warning.actualValues['Error %']!.toFixed(1))).toBe(result.value);
  });
  it('uses approved matrix-specific ratio tolerance and withholds solid water QA',()=>{
    const rows=[row('Salinity',10,'g/kg'),row('EC25',15,'mS/cm'),row('TDS',7000)];
    const configs=profile('brackish',0.70,10000,20000);
    configs.CALC_TDS_EC.overrides.ec_tolerance_brackish=0.1;
    expect(validateContextualResults(validationRows(rows),undefined,{matrix:'surface_water'},configs).some(v=>v.ruleId==='EC_001')).toBe(true);
    expect(validateContextualResults(validationRows(rows),undefined,{matrix:'soil'},configs).some(v=>v.ruleId==='EC_001')).toBe(false);
  });
});

describe('review follow-up: stored values and qualifiers', () => {
  const saved={entered:'12',enteredUnit:'mg/L',canonical:12,canonicalUnit:'mg/L',configUnit:'mg/L',mdl:0.01};
  it.each(['12,5','12xyz','<0.01','ND'])('does not use an invalid or censored saved result %s', entered=>{
    expect(readAnalyticalValue({...saved,entered}).value).toBeNull();
    expect(readAnalyticalValue({...saved,entered}).censored).toBe(true);
  });
  it('uses a verified canonical unit/value pair and censors a conflicting conversion',()=>{
    expect(readAnalyticalValue({...saved,entered:'0.012',enteredUnit:'g/L'})).toMatchObject({value:12,unit:'mg/L',censored:false});
    expect(readAnalyticalValue({...saved,entered:'0.012',enteredUnit:'g/L',canonical:13})).toMatchObject({value:0.012,unit:'g/L',censored:true});
  });
  it('does not silently revert to a saved result after a blank local edit',()=>{
    expect(readAnalyticalValue({...saved,local:''}).value).toBeNull();
  });
  it('preserves zero with a zero MDL and flags a below-MDL number',()=>{
    expect(readAnalyticalValue({...saved,local:'0',mdl:0})).toMatchObject({value:0,censored:false});
    expect(readAnalyticalValue({...saved,local:'0.001'}).censored).toBe(true);
  });
});

describe('LL-01/05: quantitative inputs must meet quantitation limits (#25, #32, #34)', () => {
  const saved={entered:'0.5',enteredUnit:'mg/L',canonical:0.5,canonicalUnit:'mg/L',configUnit:'mg/L',mdl:0.1,loq:1};
  it('withholds numbers below LOQ but permits the exact boundary',()=>{
    expect(readAnalyticalValue(saved).censored).toBe(true);
    expect(readAnalyticalValue({...saved,entered:'1',canonical:1}).censored).toBe(false);
  });
  it.each(['below_mdl','below_loq','non_detect','ND','TNTC','<','>'])('respects stored qualifier %s even if a legacy number exists',qualifier=>{
    expect(readAnalyticalValue({...saved,entered:'2',canonical:2,qualifier}).censored).toBe(true);
  });
  it('reassesses local edits and ignores stale qualifiers for the edited value',()=>{
    expect(readAnalyticalValue({...saved,local:'2',qualifier:'below_loq',belowMdl:true}).censored).toBe(false);
    expect(readAnalyticalValue({...saved,local:'0.5'}).censored).toBe(true);
  });
  it('uses the matching canonical unit for threshold comparison',()=>{
    expect(readAnalyticalValue({...saved,entered:'0.002',enteredUnit:'g/L',canonical:2}).censored).toBe(false);
    expect(readAnalyticalValue({...saved,entered:'0.0005',enteredUnit:'g/L'}).censored).toBe(true);
  });
  it('does not treat zero limits as a detection threshold',()=>{
    expect(readAnalyticalValue({...saved,entered:'0',canonical:0,mdl:0,loq:0}).censored).toBe(false);
    expect(readAnalyticalValue({...saved,entered:'-20',canonical:-20,mdl:0,loq:0}).censored).toBe(false);
  });
  it('does not feed a below-LOQ calcium value into hardness arithmetic',()=>{
    const calcium={...row('Ca',0.5),...readAnalyticalValue(saved)};
    expect(get([calcium,row('Mg',12)],'CALC_TH')).toBeUndefined();
    expect(get([{...calcium,censored:false},row('Mg',12)],'CALC_TH')).toBeDefined();
  });
});

describe('LL-01/05: missing comparable quantitation basis (#25, #32, #34)', () => {
  const saved={entered:'0.002',enteredUnit:'g/L',canonical:2,canonicalUnit:'mg/L',configUnit:'mg/L',mdl:0.1,loq:1};
  it('withholds a value when the positive limit cannot be checked',()=>{
    for (const input of [
      {...saved,canonical:null},
      {...saved,canonical:NaN},
      {...saved,canonicalUnit:'g/L'},
      {...saved,configUnit:undefined},
      {...saved,local:'2',configUnit:undefined},
    ]) expect(readAnalyticalValue(input).censored).toBe(true);
  });
  it('preserves valid alternate-unit, exact-boundary and zero-limit cases',()=>{
    expect(readAnalyticalValue(saved).censored).toBe(false);
    expect(readAnalyticalValue({...saved,entered:'1',enteredUnit:'mg/L',canonical:null}).censored).toBe(false);
    expect(readAnalyticalValue({...saved,canonicalUnit:'g/L',mdl:0,loq:0}).censored).toBe(false);
  });
  it('prevents an unverified calcium input from contributing to hardness',()=>{
    const calcium={...row('Ca',2),...readAnalyticalValue({...saved,canonical:null})};
    expect(get([calcium,row('Mg',12)],'CALC_TH')).toBeUndefined();
  });
});

describe('bounded hydroxide and high-pH carbonate estimates (#57)',()=>{
  const rows=(pH:number,temp=25,alk=100,salinity=0.2)=>[row('pH',pH,'pH'),row('Temp',temp,'°C'),row('Alkalinity',alk,'mg/L as CaCO3'),row('Salinity',salinity,'g/kg')];
  const approved=(id:string,max=10):RuleConfigs=>({[id]:{enabled:true,overrides:{freshwater_method_approved:1,carbonate_max_ph:max}}});
  it('does not widen any existing method by default',()=>{
    expect(get(rows(9),'CALC_FREE_CO2',{CALC_FREE_CO2:{enabled:true,overrides:{freshwater_method_approved:1}}})).toBeUndefined();
    expect(get(rows(9),'CALC_OH')).toBeUndefined();
  });
  it('shows a separately labelled estimate and records the temperature used',()=>{
    const oh=get(rows(9),'CALC_OH',approved('CALC_OH'));
    expect(oh).toMatchObject({value:0.5,source:'estimated',inputValues:{pH:9,Alkalinity:100,Temperature:25}});
    expect(get(rows(8.29),'CALC_OH',approved('CALC_OH'))).toBeUndefined();
    expect(get(rows(10,25,5000),'CALC_FREE_CO2',approved('CALC_FREE_CO2'))?.value).toBe(0.5);
  });
  it('withholds estimates outside approval, matrix, temperature or mass balance',()=>{
    for(const r of [rows(9,30),rows(9,25,100,10),rows(10,25,1),rows(10.1)]){
      expect(get(r,'CALC_OH',approved('CALC_OH'))).toBeUndefined();
    }
    expect(get(rows(9),'CALC_OH',approved('CALC_OH',14))).toBeUndefined();
    expect(get([...rows(9),row('Temp',25,'°C')],'CALC_OH',approved('CALC_OH'))).toBeUndefined();
    expect(get(rows(9),'CALC_OH',approved('CALC_OH'),'soil')).toBeUndefined();
  });
});


describe('contradictory analyte identity fails closed (#32, #34)',()=>{
  const conflict = row('Ca', 50, 'mg/L', 'Magnesium');
  it.each([true,false])('invalidates both candidates whether the conflict comes first (%s)', first=>{
    const rows = first?[conflict,...fresh]:[...fresh,conflict];
    const inputs = prepareInputs(rows);
    expect(inputs.invalid.has('Ca')).toBe(true);
    expect(inputs.invalid.has('Mg')).toBe(true);
    expect(inputs.values.Ca).toBeUndefined();
    expect(inputs.values.Mg).toBeUndefined();
    expect(inputs.raw.Ca).toBeUndefined();
    expect(inputs.raw.Mg).toBeUndefined();
    expect(get(rows,'CALC_TH')).toBeUndefined();
    expect(get(rows,'CALC_CA_H')).toBeUndefined();
    expect(get(rows,'CALC_MG_H')).toBeUndefined();
    expect(get(rows,'CALC_TDS_EC',profile('freshwater',0.65,0,1000))?.value).toBe(325);
  });
  it('blocks ion-balance QA when a conflicting row exists',()=>{
    const rows = ions.map(r=>r.abbreviation==='Cl'?row('Cl',120):r);
    const validations=(data:ContextRow[])=>validateContextualResults(data.map((r,index)=>({...r,parameterId:String(index),analyteGroup:''})),undefined,{matrix:'surface_water'});
    expect(validations(rows).some(v=>v.ruleId==='ION_001')).toBe(true);
    expect(get([...rows,conflict],'CALC_ION_BAL')).toBeUndefined();
    expect(validations([...rows,conflict]).some(v=>v.ruleId==='ION_001')).toBe(false);
  });
  it('blocks hardness QA when a conflicting hardness row exists',()=>{
    const rows = [row('Total Hardness',300,'mg/L as CaCO3'), row('Ca Hardness',100,'mg/L as CaCO3'), row('Mg Hardness',50,'mg/L as CaCO3')];
    const validations=(data:ContextRow[])=>validateContextualResults(data.map((r,index)=>({...r,parameterId:String(index),analyteGroup:''})),undefined,{matrix:'surface_water'});
    expect(validations(rows).some(v=>v.ruleId==='H_001')).toBe(true);
    expect(validations([...rows,row('Total Hardness',150,'mg/L as CaCO3','Mg Hardness')]).some(v=>v.ruleId==='H_001')).toBe(false);
  });
  it('does not invalidate a clean measured row from a conflicting derived or blank row',()=>{
    for(const excluded of [{...conflict,source:'calculated' as const},{...conflict,value:null}]){
      expect(get([...fresh,excluded],'CALC_TH')?.value).toBe(149.3);
    }
  });
});
