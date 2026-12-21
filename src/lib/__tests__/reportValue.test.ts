import { describe, expect, it } from 'vitest';
import { formatReportValue, assertReportUnit, currentReportingPreview, type ReportValue } from '../reportValue';
const r: ReportValue = {entered_value:'0.015',entered_unit:'mg/L',canonical_value:0.015,canonical_unit:'mg/L',qualifier:null,is_below_mdl:false};
describe('report value and unit integrity (#25, #39, #40)', () => {
  const valid: [Partial<ReportValue>, string][] = [
    [{},'0.015'],
    [{entered_value:'15',entered_unit:'ug/L'},'0.015'],
    [{entered_value:'<0.005',qualifier:'<',is_below_mdl:true},'<0.005'],
    [{entered_value:'ND',qualifier:'ND',is_below_mdl:true},'ND'],
    [{qualifier:'below_mdl',is_below_mdl:true},'<MDL'],
    [{qualifier:'below_loq'},'<LOQ'],
    [{entered_value:'Present',qualifier:'present'},'Present'],
    [{entered_value:'TNTC',qualifier:'TNTC'},'TNTC'],
    [{entered_unit:'µg/L',canonical_unit:'μg/L'},'0.015'],
    [{entered_value:'>10',qualifier:'>'},'>10'],
    [{entered_value:'1 × 10^2',qualifier:'below_loq'},'<LOQ'],
    [{entered_value:'<1 × 10^2',qualifier:'<'},'<1 × 10^2'],
  ];
  it('preserves recorded qualifiers and uses the correct numeric basis', () => {
    for (const [patch, expected] of valid) expect(formatReportValue({...r,...patch})).toBe(expected);
  });
  it('preserves typed microbiology notation and qualitative evidence without inventing numeric points', () => {
    const entries: [string, string, number | null, string | null, boolean][] = [
      ['7.50x10^1','CFU/100 mL',75,null,false],
      ['<1','CFU/100 mL',null,'<',true],
      ['12','MPN/100 mL',12,null,false],
      ['TNTC','MPN/100 mL',null,'TNTC',false],
      ['Nil','CFU/100 mL',null,'Nil',false],
      ['Present','Presence/Absence',null,'present',false],
      ['Absent','Presence/Absence',null,'absent',false],
    ];
    for (const [raw,unit,number,qualifier,below] of entries) {
      expect(formatReportValue({entered_value:raw,entered_unit:unit,canonical_unit:unit,
        canonical_value:number,qualifier,is_below_mdl:below})).toBe(raw);
    }
  });
  it('rejects missing units and contradictory or unverifiable values', () => {
    const invalid: Partial<ReportValue>[] = [
      {entered_unit:null},{entered_value:''},{entered_value:'<0.005',entered_unit:'ug/L',qualifier:'<'},
      {entered_value:'ND',qualifier:'below_loq'},{qualifier:'<'},{qualifier:'ND'},
      {entered_unit:'ug/L',canonical_value:null},{entered_unit:'ML',canonical_unit:'mL',canonical_value:null},
      {entered_value:'Present',entered_unit:'ug/L',qualifier:'present'},
      {entered_value:'>10',qualifier:'>',is_below_mdl:true},{entered_value:'TNTC',qualifier:'below_loq'},
      {qualifier:'below_loq',is_below_mdl:true},{entered_unit:'ug/L',qualifier:'below_loq'},
      {entered_value:'<unknown',qualifier:'<'},
      {entered_value:'Nil',qualifier:'Nil',canonical_value:0},
      {entered_value:'12',qualifier:'Nil',canonical_value:null},
      {entered_value:'Nil',qualifier:'Nil',canonical_value:null,is_below_mdl:true},
    ];
    for (const patch of invalid) expect(() => formatReportValue({...r,...patch})).toThrow();
  });
  it('uses an approved conversion for below-MDL and LOQ and rejects inconsistent converted evidence', () => {
    const settings = {allowed_units:['ug/L'], decimal_places:3, report_below_mdl_as:'value' as const};
    const converted = {...r, entered_value:'15', entered_unit:'ug/L'};
    expect(formatReportValue(converted,settings)).toBe('0.015');
    expect(formatReportValue({...converted,qualifier:'below_mdl',is_below_mdl:true},settings)).toContain('0.015');
    expect(formatReportValue({...converted,qualifier:'below_loq'},settings)).toBe('<LOQ');
    expect(() => formatReportValue({...converted,canonical_value:0.15},settings)).toThrow();
    expect(() => formatReportValue(converted,{...settings,allowed_units:[]})).toThrow();
  });
  it('previews reporting conventions and conversions without requiring decimal or significant-figure settings', () => {
    const estimate = {...r,qualifier:'below_loq'};
    const settings = {mdl:0.005,loq:0.02,report_below_loq_as:'qualified_value',loq_reporting_reference:'Synthetic method'};
    expect(currentReportingPreview(estimate,settings)).toBe('0.015 (estimated, below LOQ)');
    expect(currentReportingPreview(estimate,{})).toBe('<LOQ');
    expect(currentReportingPreview({...r,is_below_mdl:true,qualifier:'below_mdl'},{report_below_mdl_as:'ND'})).toBe('ND');
    expect(currentReportingPreview({...r,entered_value:'15',entered_unit:'ug/L'},{allowed_units:['ug/L']})).toBe('0.015');
    expect(currentReportingPreview(estimate,{...settings,loq_reporting_reference:null})).toBeNull();
    expect(currentReportingPreview({...r,entered_value:null},settings)).toBeNull();
    expect(estimate.canonical_value).toBe(0.015);
    expect(estimate.entered_value).toBe('0.015');
  });
  it('does not relabel historical results with the current configured unit', () => {
    expect(assertReportUnit('µg/L','μg/L')).toBe('µg/L');
    expect(() => assertReportUnit('mg/L','ug/L')).toThrow();
    expect(() => assertReportUnit(null,'mg/L')).toThrow();
    expect(() => assertReportUnit('mg/L',null)).toThrow();
  });
});
