import { describe, expect, it } from 'vitest';
import { workingCopyParameterLabel } from '../workingCopyParameterLabel';
import { assertCertificateMatrix } from '../certificateIntegrity';
import { formatReportValue } from '../reportValue';

describe('measured and derived hardness working copies (#33, #39)', () => {
  it('retains separately measured and recalculated values in the same sample', () => {
    const sample = { id: 's', sample_id: 'HARD-S1' };
    const common = { sample_id: 's', sample_name: 'HARD-S1', parameter_name: 'Total Hardness',
      lab_section: 'wet_chemistry', canonical_unit: 'mg/L as CaCO3', mdl: 0, loq: 0 };
    const measured = { ...common, id: 'measured', parameter_abbr: workingCopyParameterLabel('TH', false), method_code: 'HARD-M' };
    const computed = { ...common, id: 'computed', parameter_abbr: workingCopyParameterLabel('TH', true), method_code: 'CALC_TH' };
    expect(measured.parameter_abbr).toBe('TH');
    expect(computed.parameter_abbr).toBe('TH (calculated)');
    expect(() => assertCertificateMatrix([sample], [measured, computed])).not.toThrow();
    const value = { entered_value: '174.3', canonical_value: 174.3, entered_unit: common.canonical_unit,
      canonical_unit: common.canonical_unit, qualifier: null, is_below_mdl: false };
    expect(formatReportValue(value)).toBe('174.3');
    expect(() => assertCertificateMatrix([sample], [computed, { ...computed, id: 'duplicate' }])).toThrow();
  });
  it('does not accept empty identity or silently merge differently configured columns', () => {
    expect(() => workingCopyParameterLabel('  ', true)).toThrow();
    expect(workingCopyParameterLabel(' TH ', false)).toBe('TH');
  });
});
