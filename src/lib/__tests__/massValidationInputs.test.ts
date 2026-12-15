import {describe,expect,it} from 'vitest';
import {massValidationGroups,type MassValidationRow} from '../massValidationInputs';
import {validateContextualResults} from '../contextualScientificValidation';

const row=(abbreviation:string,value:number|null,unit='mg/L',extra:Partial<MassValidationRow>={}):MassValidationRow=>({
  parameterId:abbreviation,abbreviation,parameterName:abbreviation,analyteGroup:'',
  value,unit,source:'measured',...extra,
});
const groups=(rows:MassValidationRow[],matrix='surface_water',water=true)=>massValidationGroups(rows,matrix,water);
const notices=(rows:MassValidationRow[],matrix='surface_water',configs?:Parameters<typeof validateContextualResults>[1])=>
  validateContextualResults(rows,configs,{matrix});
const ids=(rows:MassValidationRow[],matrix='surface_water',configs?:Parameters<typeof validateContextualResults>[1])=>
  notices(rows,matrix,configs).map(v=>v.ruleId);

describe('comparable analytical mass bases (#32/#34)',()=>{
  it('normalizes alternate concentration units without modifying stored inputs',()=>{
    const rows=[row('THC',0.008,'g/L'),row('TPH',7000,'µg/L')];
    const before=JSON.stringify(rows);
    expect(groups(rows)[0].rows.map(r=>r.value)).toEqual([8,7]);
    expect(ids(rows)).toEqual([]);
    expect(JSON.stringify(rows)).toBe(before);
    expect(notices([row('THC',5000,'µg/L'),row('TPH',0.008,'g/L')])[0]).toMatchObject({
      ruleId:'HC_001',actualValues:{THC:5,TPH:8},message:expect.stringContaining('mg/L basis'),
    });
  });
  it('normalizes PAH and BTEX before adding fractions and avoids binary roundoff flags',()=>{
    expect(ids([row('TPH',1),row('PAH',800,'µg/L'),row('BTEX',0.5)])).toEqual(['HC_002']);
    expect(ids([row('TPH',2),row('PAH',800,'µg/L'),row('BTEX',0.5)])).toEqual([]);
    expect(ids([row('TPH',0.3),row('PAH',0.1),row('BTEX',0.2)])).toEqual([]);
    expect(ids([row('TPH',0.29),row('PAH',0.1),row('BTEX',0.2)])).toEqual(['HC_002']);
  });
  it('uses an oxygen-demand basis for COD/BOD and produces both independent warnings',()=>{
    const rows=[row('THC',5),row('TPH',8),row('COD',0.02,'g O₂/L'),row('BOD5',30000,'µg/L as O2')];
    expect(ids(rows)).toEqual(['HC_001','OD_001']);
    expect(notices(rows)[1]).toMatchObject({actualValues:{COD:20,BOD5:30},message:expect.stringContaining('mg/L as O2')});
    expect(ids([row('COD',0.06,'g/L'),row('BOD5',30000,'µg/L')])).toEqual([]);
  });
  it.each(['surface_water','groundwater','seawater','brackish_water'])('does not apply the wastewater typical ratio to %s',matrix=>{
    expect(ids([row('COD',100),row('BOD5',1)],matrix)).toEqual([]);
  });
  it('preserves configured wastewater advisories and explicit rule disabling',()=>{
    const rows=[row('COD',100),row('BOD5',1)];
    expect(ids(rows,'wastewater')).toEqual(['OD_002']);
    expect(ids(rows,'wastewater',{cod_bod_ratio:{rule_id:'cod_bod_ratio',enabled:true,thresholds:{typical_ratio_max:150}}})).toEqual([]);
    expect(ids(rows,'wastewater',{cod_bod_ratio:{rule_id:'cod_bod_ratio',enabled:false,thresholds:{}}})).toEqual([]);
    expect(ids([row('THC',5),row('TPH',8)],'surface_water',{hydrocarbon_hierarchy:{rule_id:'hydrocarbon_hierarchy',enabled:false,thresholds:{}}})).toEqual([]);
  });
  it.each(['ppm','mg/kg','mg/L as C','mg/m3','%','','mg/L as N'])('withholds an incomparable unit %s',unit=>{
    expect(ids([row('THC',1,unit),row('TPH',8)])).toEqual([]);
  });
  it('withholds negative, nonfinite, censored, ambiguous and duplicate inputs',()=>{
    for(const bad of [row('THC',-1),row('THC',Infinity),row('THC',NaN),row('THC',1,'mg/L',{censored:true}),row('THC',1,'mg/L',{parameterName:'TPH'})]){
      expect(ids([bad,row('TPH',8)])).toEqual([]);
    }
    expect(ids([row('THC',1),row('THC',9),row('TPH',8)])).toEqual([]);
    expect(ids([row('THC',1),row('THC',null,'mg/L',{censored:true}),row('TPH',8)])).toEqual([]);
    expect(ids([row('THC',1),row('THC',null),row('TPH',8)])).toEqual(['HC_001']);
    expect(ids([row('THC',1,'mg/L',{source:'calculated'}),row('TPH',8)])).toEqual([]);
    expect(ids([row('THC',0),row('TPH',8)])).toEqual(['HC_001']);
  });
  it.each(['soil','sediment'])('uses explicit, matching mass basis only for %s',matrix=>{
    const rows=[row('THC',0.005,'g/kg (dry weight)'),row('TPH',8000,'µg/kg dw')];
    expect(notices(rows,matrix)[0]).toMatchObject({ruleId:'HC_001',message:expect.stringContaining('mg/kg dry weight')});
    expect(ids([row('THC',5,'mg/kg dry'),row('TPH',8,'mg/kg wet')],matrix)).toEqual([]);
    expect(ids([row('THC',5,'mg/kg'),row('TPH',8,'mg/kg')],matrix)).toEqual([]);
    expect(ids([row('THC',5,'mg/L'),row('TPH',8,'mg/L')],matrix)).toEqual([]);
    expect(ids([row('COD',5,'mg/kg dry'),row('BOD5',8,'mg/kg dry')],matrix)).toEqual([]);
  });
});
