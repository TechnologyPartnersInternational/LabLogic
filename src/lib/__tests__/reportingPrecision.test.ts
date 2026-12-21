import { describe, expect, it } from 'vitest';
import { formatConfiguredDecimal, formatConfiguredSignificant, readSignificantFigures, formatBelowMdlValue } from '../../../supabase/functions/_shared/reportingPrecision';
import { reportValue } from '../../../supabase/functions/issue-certificate/content';
import { formatReportValue, type ReportValue } from '../reportValue';

describe('configured reporting precision, not storage precision (#19, #25)', () => {
  it.each([
    ['1.23456',3,'1.235'],['1.2',3,'1.200'],['1.005',2,'1.01'],
    ['-1.005',2,'-1.01'],['9.9995',3,'10.000'],['0',3,'0.000'],
    ['-0',3,'0.000'],['9.995e1',1,'100.0'],['.5',0,'1'],['-.5',0,'-1'],
    ['999999.999999',3,'1000000.000'],['0.000001',2,'0.00 (rounded from 0.000001)'],
  ] as const)('formats %s to %s places', (raw, places, expected) => {
    expect(formatConfiguredDecimal(raw, places)).toBe(expected);
  });
  it('refuses malformed, overflowing and underflowing decimals and invalid precision', () => {
    for(const raw of ['1e999','1e-400','NaN','','1,23']) expect(()=>formatConfiguredDecimal(raw,2)).toThrow();
    for(const places of [-1,11,2.5]) expect(()=>formatConfiguredDecimal('1',places)).toThrow();
  });
  it('uses identical recorded precision in working copy and issued certificate, retaining original evidence', () => {
    const row:ReportValue={entered_value:'1.23456',entered_unit:'mg/L',canonical_value:1.23456,canonical_unit:'mg/L',qualifier:null,is_below_mdl:false};
    const before=JSON.stringify(row);
    const meta={canonical_unit:'mg/L',decimal_places:3,report_below_mdl_as:'ND'};
    const server={...row,canonical_value_text:String(row.canonical_value)};
    expect(formatReportValue(row,meta)).toBe('1.235');
    expect(reportValue(server,meta)).toBe('1.235');
    expect(formatReportValue(row)).toBe('1.23456');
    expect(JSON.stringify(row)).toBe(before);
    const converted={...row,entered_value:'1234.56',entered_unit:'ug/L'};
    expect(formatReportValue(converted,meta)).toBe('1.235');
    expect(reportValue({...converted,canonical_value_text:'1.23456'},meta)).toBe('1.235');
    const below={...row,entered_value:'0.001',canonical_value:0.001,qualifier:'below_mdl',is_below_mdl:true};
    expect(formatReportValue(below,meta)).toBe('ND');
    expect(reportValue({...below,canonical_value_text:'0.001'},meta)).toBe('ND');
    expect(formatReportValue(below,{...meta,report_below_mdl_as:'value'})).toBe('0.001 (below MDL)');
    expect(reportValue({...below,canonical_value_text:'0.001'},{...meta,report_below_mdl_as:'value'})).toBe('0.001 (below MDL)');
    expect(()=>formatBelowMdlValue('0.001',null,{report_below_mdl_as:'value'})).toThrow();
    for(const [raw,qualifier] of [['<0.00001','<'],['ND','ND'],['Nil','Nil']]) {
      const r={...row,entered_value:raw,canonical_value:null,qualifier,is_below_mdl:false};
      expect(formatReportValue(r,meta)).toBe(raw);
      expect(reportValue({...r,canonical_value_text:null},meta)).toBe(raw);
    }
  });
});

describe('significant-figure reporting', () => {
  it.each([
    ['1.23456',3,'1.23'],['1.2',3,'1.20'],['1.005',3,'1.01'],['-1.005',3,'-1.01'],
    ['999.5',3,'1.00e3'],['99.95',3,'1.00e2'],['1200',3,'1.20e3'],['120',3,'1.20e2'],
    ['102',3,'102'],['0.00000123456',3,'0.00000123'],['0.000000123456',3,'1.23e-7'],
    ['0',3,'0.00'],['-0',3,'0.00'],['0.00099',1,'0.001'],['.5',3,'0.500'],
    ['1.2e-4',3,'0.000120'],['9.99e-7',1,'0.000001'],['9.99',1,'1e1'],
    ['0.009995',3,'0.0100'],['1.234567890123456',15,'1.23456789012346'],['00120.0',4,'120.0'],
  ] as const)('formats %s with %s significant figures', (raw,figures,expected) => {
    expect(formatConfiguredSignificant(raw,figures)).toBe(expected);
  });
  it('rejects corrupt metadata and numeric underflow', () => {
    for(const v of [0,16,2.5,'3',NaN]) expect(()=>readSignificantFigures(v)).toThrow();
    for(const raw of ['1e999','1e-400','NaN','','1,23','0x1','+','.','1e401']) expect(()=>formatConfiguredSignificant(raw,2)).toThrow();
  });
  it('uses snapshot significant figures over decimals in both renderers without changing stored value or limits', () => {
    const row:ReportValue={entered_value:'1200',entered_unit:'mg/L',canonical_value:1200,canonical_unit:'mg/L',qualifier:null,is_below_mdl:false};
    const meta={canonical_unit:'mg/L',decimal_places:2,significant_figures:3};
    expect(formatReportValue(row,meta)).toBe('1.20e3');
    expect(reportValue({...row,canonical_value_text:'1200'},meta)).toBe('1.20e3');
    expect(formatReportValue(row,{...meta,significant_figures:null})).toBe('1200.00');
    const limit={...row,entered_value:'<0.00123456',qualifier:'<',canonical_value:null,is_below_mdl:true};
    expect(formatReportValue(limit,meta)).toBe('<0.00123456');
    expect(reportValue({...limit,canonical_value_text:null},meta)).toBe('<0.00123456');
    expect(row.entered_value).toBe('1200');
  });
});

describe('method-approved qualified estimates (#25 RES-07)',()=>{
  const result:ReportValue={entered_value:'0.23456',entered_unit:'mg/L',canonical_value:0.23456,canonical_unit:'mg/L',qualifier:'below_loq',is_below_mdl:false};
  const legacy={canonical_unit:'mg/L',mdl:0.1,loq:0.5,decimal_places:3};
  const approved={...legacy,report_below_loq_as:'qualified_value',loq_reporting_reference:'Synthetic SOP revision 1'};
  const edge={...result,canonical_value_text:'0.23456'};
  it('defaults conservatively and shows an estimate only under the recorded method policy',()=>{
    expect(formatReportValue(result,legacy)).toBe('<LOQ');
    expect(reportValue(edge,legacy)).toBe('<LOQ');
    expect(formatReportValue(result,approved)).toBe('0.235 (estimated, below LOQ)');
    expect(reportValue(edge,approved)).toBe('0.235 (estimated, below LOQ)');
    expect(formatReportValue({...result,entered_value:'234.56',entered_unit:'ug/L'},{...approved,allowed_units:['ug/L']})).toBe('0.235 (estimated, below LOQ)');
    expect(reportValue({...edge,entered_value:'234.56',entered_unit:'ug/L'},{...approved,allowed_units:['ug/L']})).toBe('0.235 (estimated, below LOQ)');
    expect(result.canonical_value).toBe(0.23456);
  });
  it('rejects missing method basis, invalid limits, conflicting point and absent numeric evidence',()=>{
    for(const policy of [{...approved,loq_reporting_reference:null},{...approved,loq_reporting_reference:' '},{...approved,loq:0.2},{...approved,mdl:0.3},{...approved,report_below_loq_as:'unknown'}]){
      expect(()=>formatReportValue(result,policy)).toThrow();
      expect(()=>reportValue(edge,policy)).toThrow();
    }
    expect(()=>formatReportValue({...result,canonical_value:null},approved)).toThrow();
    expect(()=>reportValue({...edge,canonical_value_text:null},approved)).toThrow();
  });
  it('rejects contradictory measured points in both renderers, including same-unit historical evidence',()=>{
    for(const raw of ['0.34567','0.2345601','1e-400','234.56']){
      expect(()=>formatReportValue({...result,entered_value:raw},approved)).toThrow();
      expect(()=>reportValue({...edge,entered_value:raw},approved)).toThrow();
    }
    expect(formatReportValue({...result,entered_value:'0.234560'},approved)).toBe('0.235 (estimated, below LOQ)');
    expect(reportValue({...edge,entered_value:'2.3456e-1'},approved)).toBe('0.235 (estimated, below LOQ)');
    expect(formatReportValue({...result,entered_value:'0.34567'},legacy)).toBe('<LOQ');
    expect(reportValue({...edge,entered_value:'0.34567'},legacy)).toBe('<LOQ');
  });
  it('verifies scientific count notation before reporting a method-qualified microbiology estimate',()=>{
    const count:ReportValue={...result,entered_value:'7.50x10^1',entered_unit:'CFU/100 mL',canonical_unit:'CFU/100 mL',canonical_value:75};
    const policy={...approved,canonical_unit:'CFU/100 mL',mdl:1,loq:100,decimal_places:0};
    const countEdge={...count,canonical_value_text:'75'};
    expect(formatReportValue(count,policy)).toBe('75 (estimated, below LOQ)');
    expect(reportValue(countEdge,policy)).toBe('75 (estimated, below LOQ)');
    expect(()=>formatReportValue({...count,entered_value:'8.50x10^1'},policy)).toThrow();
    expect(()=>reportValue({...countEdge,entered_value:'8.50x10^1'},policy)).toThrow();

  });
});


describe('below-MDL recorded measurement evidence (#25 RES-07)',()=>{
  const point:ReportValue={entered_value:'0.001',entered_unit:'mg/L',canonical_value:0.001,canonical_unit:'mg/L',qualifier:'below_mdl',is_below_mdl:true};
  const edge={...point,canonical_value_text:'0.001'};
  const policy={canonical_unit:'mg/L',mdl:0.01,loq:0.1,decimal_places:3,report_below_mdl_as:'value'};
  it('accepts only an exact measured point or an approved equivalent conversion',()=>{
    expect(formatReportValue(point,policy)).toBe('0.001 (below MDL)');
    expect(reportValue(edge,policy)).toBe('0.001 (below MDL)');
    expect(formatReportValue({...point,entered_value:'1',entered_unit:'ug/L'},{...policy,allowed_units:['ug/L']})).toBe('0.001 (below MDL)');
    expect(reportValue({...edge,entered_value:'1',entered_unit:'ug/L'},{...policy,allowed_units:['ug/L']})).toBe('0.001 (below MDL)');
    for(const raw of ['0.002','0.0010001','1e-400']){
      expect(()=>formatReportValue({...point,entered_value:raw},policy)).toThrow();
      expect(()=>reportValue({...edge,entered_value:raw},policy)).toThrow();
    }
    expect(()=>formatReportValue({...point,entered_value:'1',entered_unit:'ug/L'},policy)).toThrow();
    expect(()=>reportValue({...edge,entered_value:'1',entered_unit:'ug/L'},policy)).toThrow();
    expect(formatReportValue({...point,entered_value:'0.002'},{...policy,report_below_mdl_as:'ND'})).toBe('ND');
    expect(reportValue({...edge,entered_value:'0.002'},{...policy,report_below_mdl_as:'<MDL'})).toBe('<MDL');
  });
  it('refuses a measured below-MDL display when the recorded point is at or above the approved detection limit',()=>{
    for(const mdl of [0,0.0009,0.001,-1,NaN,'0.01']) {
      expect(()=>formatReportValue(point,{...policy,mdl})).toThrow();
      expect(()=>reportValue(edge,{...policy,mdl})).toThrow();
    }
    expect(formatReportValue(point,{...policy,mdl:0.001001})).toBe('0.001 (below MDL)');
    expect(reportValue(edge,{...policy,mdl:0.001001})).toBe('0.001 (below MDL)');
  });
});

describe('authoritative stored calculation precision (#19 CALC-14)',()=>{
  const raw:ReportValue={entered_value:'149.296123456',entered_unit:'mg/L as CaCO3',canonical_unit:'mg/L as CaCO3',canonical_value:149.296123456,qualifier:null,is_below_mdl:false,is_calculated:true};
  const edge={...raw,canonical_value_text:raw.entered_value};
  it('retains exact calculated digits and uses the same configured reporting policy in both renderers',()=>{
    const original=JSON.stringify(raw);
    for(const [settings,expected] of [
      [{decimal_places:1},'149.3'],
      [{decimal_places:4},'149.2961'],
      [{decimal_places:9},'149.296123456'],
      [{decimal_places:3,significant_figures:4},'149.3'],
      [{decimal_places:3,significant_figures:6},'149.296'],
    ] as const){
      const m={canonical_unit:raw.canonical_unit,...settings};
      expect(formatReportValue(raw,m)).toBe(expected);
      expect(reportValue(edge,m)).toBe(expected);
    }
    expect(JSON.stringify(raw)).toBe(original);
    expect(()=>formatReportValue({...raw,canonical_value:149.3},{decimal_places:1})).toThrow();
  });
  it('does not turn a small nonzero calculated output into an unqualified zero',()=>{
    const small={...raw,entered_value:'0.000000003',canonical_value:0.000000003};
    const m={canonical_unit:raw.canonical_unit,decimal_places:2};
    expect(formatReportValue(small,m)).toBe('0.00 (rounded from 3e-9)');
    expect(reportValue({...small,canonical_value_text:small.entered_value},m)).toBe('0.00 (rounded from 3e-9)');
  });
});
