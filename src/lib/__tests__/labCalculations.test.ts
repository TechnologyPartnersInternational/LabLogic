import { describe, it, expect } from 'vitest';
import { calculateIonBalance, runCalculations, speciateAlkalinity } from '../labCalculations';
import { validateSampleResults, SampleResult } from '../scientificValidation';

type Row = { abbreviation: string; parameterName: string; value: number | null };

const row = (abbreviation: string, parameterName: string, value: number | null): Row => ({
  abbreviation,
  parameterName,
  value,
});

const SECTION_A_IONS: Row[] = [
  row('Ca', 'Calcium', 40),
  row('Mg', 'Magnesium', 12),
  row('Na', 'Sodium', 23),
  row('K', 'Potassium', 3.9),
  row('Cl', 'Chloride', 35.5),
  row('SO4', 'Sulphate', 48),
  row('HCO3', 'Bicarbonate', 122),
];

const CALCULATIONS_SHEET: Row[] = [
  ...SECTION_A_IONS,
  row('EC', 'Conductivity', 500),
  row('TDS', 'Total Dissolved Solids', 325),
  row('pH', 'pH', 7.5),
  row('Temp', 'Temperature', 25),
  row('Alk', 'Total Alkalinity', 100),
  row('Ca Hardness', 'Calcium Hardness', 100),
  row('TKN', 'Total Kjeldahl Nitrogen', 5),
  row('NH3-N', 'Ammonia Nitrogen', 2),
  row('NO3-N', 'Nitrate Nitrogen', 1.5),
  row('NO2-N', 'Nitrite Nitrogen', 0.1),
  row('TS', 'Total Solids', 350),
  row('TSS', 'Total Suspended Solids', 25),
];

const valueOf = (rows: Row[], ruleId: string) => runCalculations(rows).find(c => c.ruleId === ruleId)?.value;

function expectedLangelier(pH: number, tempC: number, tds: number, caHardness: number, alkalinity: number) {
  const A = (Math.log10(tds) - 1) / 10;
  const B = -13.12 * Math.log10(tempC + 273) + 34.55;
  const C = Math.log10(caHardness) - 0.4;
  const D = Math.log10(alkalinity);
  return pH - ((9.3 + A + B) - (C + D));
}

function expectedIonBalance(cations: number[], anions: number[]) {
  const sumCations = cations.reduce((a, b) => a + b, 0);
  const sumAnions = anions.reduce((a, b) => a + b, 0);
  return ((sumCations - sumAnions) / (sumCations + sumAnions)) * 100;
}

const SECTION_A_CATIONS = [40 / 20.04, 12 / 12.15, 23 / 22.99, 3.9 / 39.1];
const SECTION_A_ANIONS = [35.5 / 35.45, 48 / 48.03, 122 / 61.02];

describe('Calculations sheet C-01 to C-14', () => {
  it('C-01 to C-03 hardness', () => {
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_TH')).toBe(149.3);
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_CA_H')).toBe(99.9);
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_MG_H')).toBe(49.4);
  });

  it('C-04 TDS from conductivity', () => {
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_TDS_EC')).toBe(325);
  });

  it('C-05 sodium adsorption ratio', () => {
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_SAR')).toBe(0.82);
  });

  it('C-06 Langelier index uses the measured calcium hardness', () => {
    const expected = expectedLangelier(7.5, 25, 325, 100, 100);
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_LSI')).toBeCloseTo(expected, 2);
  });

  it('C-07 and C-08 nitrogen', () => {
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_ORG_N')).toBe(3);
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_TN')).toBe(6.6);
  });

  it('C-09 and C-10 solids', () => {
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_TDS_CHECK')).toBe(325);
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_TS_CHECK')).toBe(350);
  });

  it('C-11 ion balance', () => {
    const expected = expectedIonBalance(SECTION_A_CATIONS, SECTION_A_ANIONS);
    expect(expected).toBeCloseTo(1.0, 1);
    expect(valueOf(SECTION_A_IONS, 'CALC_ION_BAL')).toBeCloseTo(expected, 1);
  });

  it('C-12 and C-13 alkalinity split at pH 7.5', () => {
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_BICARB')).toBe(100);
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_CARB')).toBe(0);
  });

  it('hydroxide fraction is separate and below-boundary results are withheld', () => {
    expect(valueOf([row('pH','pH',9),row('Alk','Total Alkalinity',100)],'CALC_OH')).toBe(0.5);
    expect(valueOf(CALCULATIONS_SHEET,'CALC_OH')).toBeUndefined();
  });

  it('C-14 free carbon dioxide', () => {
    expect(valueOf(CALCULATIONS_SHEET, 'CALC_FREE_CO2')).toBe(6.2);
  });
  it('C-14 uses the bicarbonate fraction above the split boundary', () => {
    const rows = [row('pH', 'pH', 10), row('Alk', 'Total Alkalinity', 5000)];
    const expected = speciateAlkalinity(10, 5000).bicarbonate * 1.22 * Math.pow(10, 6.35 - 10) * 44 / 61;
    expect(valueOf(rows, 'CALC_FREE_CO2')).toBe(Number(expected.toFixed(1)));
    expect(expected).toBeLessThan(5000 * 1.22 * Math.pow(10, 6.35 - 10) * 44 / 61);
  });
});

describe('CALC-08 missing inputs', () => {
  it('produces no value when an input is blank', () => {
    const withoutAmmonia = CALCULATIONS_SHEET.map(r => (r.abbreviation === 'NH3-N' ? { ...r, value: null } : r));
    expect(valueOf(withoutAmmonia, 'CALC_ORG_N')).toBeUndefined();

    const withoutPotassium = SECTION_A_IONS.filter(r => r.abbreviation !== 'K');
    expect(valueOf(withoutPotassium, 'CALC_ION_BAL')).toBeUndefined();

    const withoutCalcium = CALCULATIONS_SHEET.filter(r => r.abbreviation !== 'Ca' && r.abbreviation !== 'Ca Hardness');
    expect(valueOf(withoutCalcium, 'CALC_LSI')).toBeUndefined();
  });
});

describe('CALC-09 Langelier index without a calcium hardness result', () => {
  it('uses 2.497 × Ca', () => {
    const rows = CALCULATIONS_SHEET.filter(r => r.abbreviation !== 'Ca Hardness');
    const expected = expectedLangelier(7.5, 25, 325, 2.497 * 40, 100);
    expect(valueOf(rows, 'CALC_LSI')).toBeCloseTo(expected, 2);
  });

  it('prefers a measured calcium hardness over the calculated one', () => {
    const rows = [...CALCULATIONS_SHEET.filter(r => r.abbreviation !== 'Ca Hardness'), row('Ca Hardness', 'Calcium Hardness', 150)];
    const expected = expectedLangelier(7.5, 25, 325, 150, 100);
    expect(valueOf(rows, 'CALC_LSI')).toBeCloseTo(expected, 2);
  });
});

describe('CALC-11 alkalinity split (Standard Methods 2320 B)', () => {
  it('gives bicarbonate equal to total and no carbonate below pH 8.3', () => {
    expect(speciateAlkalinity(8.29, 100)).toEqual({ bicarbonate: 100, carbonate: 0, hydroxide: 0 });
  });

  it('keeps carbonate and bicarbonate within total alkalinity at pH 9.0', () => {
    const rows = [row('pH', 'pH', 9.0), row('Alk', 'Total Alkalinity', 100)];
    const bicarbonate = valueOf(rows, 'CALC_BICARB')!;
    const carbonate = valueOf(rows, 'CALC_CARB')!;
    expect(carbonate).toBeLessThanOrEqual(100);
    expect(bicarbonate + carbonate).toBeLessThanOrEqual(100);
    expect(bicarbonate).toBe(91.0);
    expect(carbonate).toBe(8.5);
  });

  it.each([8.3, 9.0, 10.0, 11.0, 12.5])('sums the species to the total at pH %s', pH => {
    const { bicarbonate, carbonate, hydroxide } = speciateAlkalinity(pH, 100);
    expect(bicarbonate + carbonate + hydroxide).toBeCloseTo(100, 10);
    expect(Math.min(bicarbonate, carbonate, hydroxide)).toBeGreaterThanOrEqual(0);
  });
});

describe('CALC-12 ion balance shared with validation', () => {
  const asValidationRows = (rows: Row[]): SampleResult[] =>
    rows.map(r => ({ ...r, parameterId: r.abbreviation, unit: 'mg/L', analyteGroup: '' }));

  it('gives the same figure in the calculation and the validation rule', () => {
    const rows = SECTION_A_IONS.map(r => (r.abbreviation === 'Cl' ? { ...r, value: 120 } : r));
    const calculated = valueOf(rows, 'CALC_ION_BAL')!;
    const warning = validateSampleResults(asValidationRows(rows)).find(v => v.ruleId === 'ION_001')!;
    expect(Number(warning.actualValues['Error %']!.toFixed(1))).toBe(calculated);
  });

  it('counts nitrate as nitrogen at 14.01 g per equivalent', () => {
    const rows = [...SECTION_A_IONS, row('NO3-N', 'Nitrate Nitrogen', 1.5)];
    const expected = expectedIonBalance(SECTION_A_CATIONS, [...SECTION_A_ANIONS, 1.5 / 14.01]);
    expect(valueOf(rows, 'CALC_ION_BAL')).toBeCloseTo(expected, 1);
  });

  it('does not count bicarbonate as carbonate', () => {
    const balance = calculateIonBalance({ Ca: 40, Mg: 12, Na: 23, K: 3.9, Cl: 35.5, SO4: 48, HCO3: 122 })!;
    expect(balance.anions).toEqual(['Cl', 'SO4', 'HCO3']);
    expect(balance.percent).toBeCloseTo(expectedIonBalance(SECTION_A_CATIONS, SECTION_A_ANIONS), 10);
  });
});
