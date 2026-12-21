import { describe, expect, it } from 'vitest';
import { formatConfiguredDecimal, formatBelowMdlValue } from '../../../supabase/functions/_shared/reportingPrecision';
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
