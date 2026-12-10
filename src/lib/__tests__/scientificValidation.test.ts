import { describe, it, expect } from 'vitest';
import { validateSampleResults, SampleResult, ValidationRuleConfig } from '../scientificValidation';

const result = (abbreviation: string, parameterName: string, value: number): SampleResult => ({
  parameterId: abbreviation,
  parameterName,
  abbreviation,
  value,
  unit: '',
  analyteGroup: '',
});

const SECTION_A_IONS: SampleResult[] = [
  result('Ca', 'Calcium', 40),
  result('Mg', 'Magnesium', 12),
  result('Na', 'Sodium', 23),
  result('K', 'Potassium', 3.9),
  result('Cl', 'Chloride', 35.5),
  result('SO4', 'Sulphate', 48),
  result('HCO3', 'Bicarbonate', 122),
];

const find = (rows: SampleResult[], ruleId: string, configs?: Record<string, ValidationRuleConfig>) =>
  validateSampleResults(rows, configs).find(v => v.ruleId === ruleId);

describe('Calculations sheet V-01 to V-12', () => {
  it('V-01 THC ≥ TPH', () => {
    expect(find([result('THC', 'Total Hydrocarbons', 5), result('TPH', 'Total Petroleum Hydrocarbons', 8)], 'HC_001')?.severity).toBe('warning');
    expect(find([result('THC', 'Total Hydrocarbons', 10), result('TPH', 'Total Petroleum Hydrocarbons', 8)], 'HC_001')).toBeUndefined();
  });

  it('V-02 TPH ≥ PAH + BTEX', () => {
    const rows = (tph: number) => [
      result('TPH', 'Total Petroleum Hydrocarbons', tph),
      result('PAH', 'Polycyclic Aromatic Hydrocarbons', 0.8),
      result('BTEX', 'BTEX', 0.5),
    ];
    expect(find(rows(1), 'HC_002')?.severity).toBe('warning');
    expect(find(rows(2), 'HC_002')).toBeUndefined();
  });

  it('V-03 COD ≥ BOD', () => {
    expect(find([result('COD', 'Chemical Oxygen Demand', 20), result('BOD5', 'BOD', 30)], 'OD_001')?.severity).toBe('warning');
    expect(find([result('COD', 'Chemical Oxygen Demand', 60), result('BOD5', 'BOD', 30)], 'OD_001')).toBeUndefined();
  });

  it('V-04 COD:BOD below the typical minimum', () => {
    expect(find([result('COD', 'Chemical Oxygen Demand', 100), result('BOD5', 'BOD', 80)], 'OD_002')?.severity).toBe('info');
    expect(find([result('COD', 'Chemical Oxygen Demand', 200), result('BOD5', 'BOD', 80)], 'OD_002')).toBeUndefined();
  });

  it('V-05 COD:BOD above the configured maximum', () => {
    const configs = {
      cod_bod_ratio: { rule_id: 'cod_bod_ratio', enabled: true, thresholds: { typical_ratio_min: 1.5, typical_ratio_max: 4 } },
    };
    const rows = (cod: number) => [result('COD', 'Chemical Oxygen Demand', cod), result('BOD5', 'BOD', 100)];
    expect(find(rows(600), 'OD_002', configs)?.severity).toBe('info');
    expect(find(rows(600), 'OD_002')?.severity).toBe('info');
    expect(find(rows(300), 'OD_002', configs)).toBeUndefined();
  });

  it('V-06 TDS:EC ratio', () => {
    expect(find([result('TDS', 'Total Dissolved Solids', 450), result('EC', 'Conductivity', 500)], 'EC_001')?.severity).toBe('warning');
    expect(find([result('TDS', 'Total Dissolved Solids', 325), result('EC', 'Conductivity', 500)], 'EC_001')).toBeUndefined();
  });

  it('V-07 TKN ≥ NH3-N', () => {
    expect(find([result('TKN', 'Total Kjeldahl Nitrogen', 2), result('NH3-N', 'Ammonia Nitrogen', 3)], 'N_001')?.severity).toBe('warning');
    expect(find([result('TKN', 'Total Kjeldahl Nitrogen', 5), result('NH3-N', 'Ammonia Nitrogen', 2)], 'N_001')).toBeUndefined();
  });

  it('V-08 TS = TSS + TDS', () => {
    const rows = (ts: number, tss: number, tds: number) => [
      result('TS', 'Total Solids', ts),
      result('TSS', 'Total Suspended Solids', tss),
      result('TDS', 'Total Dissolved Solids', tds),
    ];
    expect(find(rows(500, 100, 300), 'S_001')?.severity).toBe('warning');
    expect(find(rows(350, 25, 325), 'S_001')).toBeUndefined();
  });

  it('V-09 alkalinity at low pH', () => {
    expect(find([result('pH', 'pH', 4.0), result('Alk', 'Total Alkalinity', 20)], 'ALK_001')?.severity).toBe('warning');
    expect(find([result('pH', 'pH', 7.5), result('Alk', 'Total Alkalinity', 100)], 'ALK_001')).toBeUndefined();
  });

  it('V-10 total hardness = Ca + Mg hardness', () => {
    const rows = (th: number, ca: number, mg: number) => [
      result('Total Hardness', 'Total Hardness', th),
      result('Ca Hardness', 'Calcium Hardness', ca),
      result('Mg Hardness', 'Magnesium Hardness', mg),
    ];
    expect(find(rows(200, 100, 50), 'H_001')?.severity).toBe('warning');
    expect(find(rows(149.3, 99.9, 49.4), 'H_001')).toBeUndefined();
  });

  it('V-12 cation-anion balance', () => {
    const withChloride = (cl: number) => SECTION_A_IONS.map(r => (r.abbreviation === 'Cl' ? { ...r, value: cl } : r));
    const warning = find(withChloride(120), 'ION_001');
    expect(warning?.severity).toBe('warning');
    expect(warning?.affectedParameters).toEqual(['Ca', 'Mg', 'Na', 'K', 'Cl', 'SO4', 'HCO3']);
    expect(find(withChloride(35.5), 'ION_001')).toBeUndefined();
  });
});
