import { describe, expect, it } from 'vitest';
import { readApprovalSnapshot } from '../approvalSnapshot';

const row = {
  "id": "r",
  "sample_id": "s",
  "parameter_config_id": "c",
  "approved_at": "2026-12-12T10:00:00.123456+00:00",
  "approved_by": "qa"
};
const snapshot = {
  "result_id": "r",
  "sample_id": "s",
  "organization_id": "lab",
  "approved_at": "2026-12-12T10:00:00.123456+00:00",
  "approved_by": "qa",
  "approver_name": "QA Person",
  "metadata": {
    "parameter_config_id": "c",
    "canonical_unit": "mg/L",
    "mdl": 0.01,
    "loq": 0.05,
    "parameter_name": "Lead",
    "parameter_abbr": "Pb",
    "lab_section": "chemistry",
    "analyte_group": "Metals",
    "method_code": "M1"
  },
  "analytical_value": {
    "entered_value": "0.15",
    "entered_unit": "mg/L",
    "canonical_value": 0.15,
    "canonical_unit": "mg/L",
    "qualifier": null,
    "is_below_mdl": false
  }
};

describe('approval snapshot reporting', () => {
  it('uses the immutable reporting basis and actual approver', () => {
    const result = readApprovalSnapshot([snapshot], row, 'lab');
    expect(result?.metadata.method_code).toBe('M1');
    expect(result?.metadata.mdl).toBe(0.01);
    expect(result?.value.canonical_value).toBe(0.15);
    expect(result?.approver_name).toBe('QA Person');
  });
  it('retains approval-time decimal places and below-MDL policy', () => {
    const s = {...snapshot, metadata:{...snapshot.metadata, decimal_places:3, report_below_mdl_as:'ND'}};
    expect(readApprovalSnapshot([s], row, 'lab')?.metadata).toMatchObject({decimal_places:3, report_below_mdl_as:'ND'});
    expect(readApprovalSnapshot([{...s,metadata:{...s.metadata, significant_figures:3}}],row,'lab')?.metadata.significant_figures).toBe(3);
    expect(() => readApprovalSnapshot([{...s,metadata:{...s.metadata, significant_figures:0}}],row,'lab')).toThrow();
    expect(() => readApprovalSnapshot([{...s,metadata:{...s.metadata, decimal_places:11}}],row,'lab')).toThrow();
    expect(() => readApprovalSnapshot([{...s,metadata:{...s.metadata, report_below_mdl_as:'unknown'}}],row,'lab')).toThrow();
  });
  it('preserves approval-time approved alternative units, not current catalogue settings', () => {
    const s = {...snapshot, metadata:{...snapshot.metadata,allowed_units:['ug/L']}};
    expect(readApprovalSnapshot([s], row, 'lab')?.metadata.allowed_units).toEqual(['ug/L']);
    expect(readApprovalSnapshot([snapshot], row, 'lab')?.metadata.allowed_units).toBeUndefined();
    expect(() => readApprovalSnapshot([{...s,metadata:{...s.metadata,allowed_units:[42]}}],row,'lab')).toThrow();
  });
  it('identifies legacy data and never substitutes an older approval', () => {
    expect(readApprovalSnapshot([], row, 'lab')).toBeNull();
    const old = { ...snapshot, approved_at: 'old' };
    expect(readApprovalSnapshot([old, snapshot], row, 'lab')?.value.entered_value).toBe('0.15');
    expect(() => readApprovalSnapshot([old], row, 'lab')).toThrow();
    expect(() => readApprovalSnapshot([snapshot, snapshot], row, 'lab')).toThrow();
  });
  it('rejects a mismatched laboratory, result, sample or approver', () => {
    for (const invalid of [
      { ...snapshot, result_id: 'other' }, { ...snapshot, sample_id: 'other' },
      { ...snapshot, organization_id: 'other' }, { ...snapshot, approved_by: 'other' },
    ]) expect(() => readApprovalSnapshot([invalid], row, 'lab')).toThrow();
  });
  it('preserves nulls, zero and false without accepting missing or incorrectly typed fields', () => {
    const value = { ...snapshot.analytical_value, entered_value: null, entered_unit: null, canonical_value: 0, canonical_unit: null, qualifier: null, is_below_mdl: false };
    const parsed = readApprovalSnapshot([{ ...snapshot, approver_name: null, analytical_value: value }], row, 'lab');
    expect(parsed?.value).toEqual(value);
    expect(parsed?.approver_name).toBeNull();
    for (const invalid of [
      { ...value, entered_unit: undefined }, { ...value, is_below_mdl: 'false' },
      { ...value, canonical_value: Infinity }, { ...value, canonical_unit: 42 },
    ]) expect(() => readApprovalSnapshot([{ ...snapshot, analytical_value: invalid }], row, 'lab')).toThrow();
  });
  it('rejects malformed or mismatched analytical metadata', () => {
    for (const invalid of [
      { ...snapshot, metadata: { ...snapshot.metadata, parameter_config_id: 'other' } },
      { ...snapshot, metadata: { ...snapshot.metadata, loq: 0 } },
      { ...snapshot, analytical_value: { ...snapshot.analytical_value, canonical_value: '0.15' } },
      { ...snapshot, metadata: null },
      { ...snapshot, analytical_value: { ...snapshot.analytical_value, qualifier: undefined } },
    ]) expect(() => readApprovalSnapshot([invalid], row, 'lab')).toThrow();
  });
});

describe('below-LOQ approval-time policy',()=>{
  it('preserves the documented configuration and refuses an estimate without a method reference',()=>{
    expect(readApprovalSnapshot([snapshot],row,'lab')?.metadata.report_below_loq_as).toBe('<LOQ');
    const configured={...snapshot,metadata:{...snapshot.metadata,report_below_loq_as:'qualified_value',loq_reporting_reference:'Synthetic SOP revision 1'}};
    expect(readApprovalSnapshot([configured],row,'lab')?.metadata).toMatchObject({report_below_loq_as:'qualified_value',loq_reporting_reference:'Synthetic SOP revision 1'});
    expect(()=>readApprovalSnapshot([{...configured,metadata:{...configured.metadata,loq_reporting_reference:null}}],row,'lab')).toThrow();
  });
});
