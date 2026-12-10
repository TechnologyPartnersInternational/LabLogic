import { describe, it, expect } from 'vitest';
import { findParameter, matchesParameter, normaliseParameterLabel } from '../parameterMatching';
import { runCalculations } from '../labCalculations';
import { validateSampleResults, SampleResult } from '../scientificValidation';

function result(abbreviation: string, parameterName: string, value: number | null): SampleResult {
  return {
    parameterId: `${abbreviation}-${parameterName}`,
    parameterName,
    abbreviation,
    value,
    unit: '',
    analyteGroup: '',
  };
}

const CONFUSABLE_NAMES = ['Cadmium', 'Nickel', 'Faecal Coliform', 'Phosphate'];

// Confusable parameters come first so a substring matcher would pick them up.
const ROW_V11: SampleResult[] = [
  result('Cd', 'Cadmium', 0.01),
  result('Ni', 'Nickel', 0.02),
  result('FC', 'Faecal Coliform', 1200),
  result('PO4', 'Phosphate', 3),
  result('Ca', 'Calcium', 40),
  result('Mg', 'Magnesium', 12),
  result('Na', 'Sodium', 23),
  result('K', 'Potassium', 3.9),
  result('Cl', 'Chloride', 35.5),
  result('SO4', 'Sulphate', 48),
  result('HCO3', 'Bicarbonate', 122),
  result('EC', 'Conductivity', 500),
  result('pH', 'pH', 7.5),
];

describe('normaliseParameterLabel', () => {
  it('ignores case, spaces, hyphens and subscript digits', () => {
    expect(normaliseParameterLabel('NH₃-N')).toBe(normaliseParameterLabel('nh3 n'));
    expect(normaliseParameterLabel('BOD₅')).toBe('bod5');
    expect(normaliseParameterLabel(' Ca-Hardness ')).toBe(normaliseParameterLabel('Ca Hardness'));
  });
});

describe('matchesParameter', () => {
  it('does not match on substrings of the parameter name', () => {
    expect(matchesParameter({ abbreviation: 'Cd', parameterName: 'Cadmium' }, ['Ca', 'Calcium'])).toBe(false);
    expect(matchesParameter({ abbreviation: 'Ni', parameterName: 'Nickel' }, ['K', 'Potassium'])).toBe(false);
    expect(matchesParameter({ abbreviation: 'Alk', parameterName: 'Alkalinity' }, ['K', 'Potassium'])).toBe(false);
    expect(matchesParameter({ abbreviation: 'FC', parameterName: 'Faecal Coliform' }, ['EC', 'Conductivity'])).toBe(false);
    expect(matchesParameter({ abbreviation: 'PO4', parameterName: 'Phosphate' }, ['pH'])).toBe(false);
    expect(matchesParameter({ abbreviation: 'o-PO4', parameterName: 'Orthophosphate' }, ['TH', 'Total Hardness'])).toBe(false);
  });

  it('still resolves the real names and abbreviations', () => {
    expect(matchesParameter({ abbreviation: 'Ca', parameterName: 'Calcium' }, ['Ca'])).toBe(true);
    expect(matchesParameter({ abbreviation: '', parameterName: 'Calcium' }, ['Calcium'])).toBe(true);
    expect(matchesParameter({ abbreviation: 'EC', parameterName: 'Conductivity' }, ['EC'])).toBe(true);
    expect(matchesParameter({ abbreviation: '', parameterName: 'Conductivity' }, ['Conductivity'])).toBe(true);
    expect(matchesParameter({ abbreviation: 'NH₃-N', parameterName: 'Ammonia Nitrogen' }, ['NH3-N'])).toBe(true);
    expect(matchesParameter({ abbreviation: 'NH3-N', parameterName: 'Ammonia Nitrogen' }, ['NH₃-N'])).toBe(true);
    expect(matchesParameter({ abbreviation: 'BOD₅', parameterName: 'Biochemical Oxygen Demand' }, ['BOD5'])).toBe(true);
    expect(matchesParameter({ abbreviation: 'BOD5', parameterName: 'Biochemical Oxygen Demand' }, ['BOD₅'])).toBe(true);
  });
});

describe('row V-11', () => {
  it('reads pH as 7.5 and conductivity as 500', () => {
    expect(findParameter(ROW_V11, ['pH'])?.value).toBe(7.5);
    expect(findParameter(ROW_V11, ['EC', 'Conductivity', 'Electrical Conductivity'])?.value).toBe(500);
  });

  it('raises no validation warnings', () => {
    expect(validateSampleResults(ROW_V11)).toEqual([]);
  });

  it('raises no warnings from confusable parameters when TDS and alkalinity are added', () => {
    const rows = [...ROW_V11, result('TDS', 'Total Dissolved Solids', 325), result('Alk', 'Total Alkalinity', 100)];
    const validations = validateSampleResults(rows);
    expect(validations).toEqual([]);
  });

  it('never lists a confusable parameter as affected', () => {
    const confusableAbbreviations = ROW_V11
      .filter(r => CONFUSABLE_NAMES.includes(r.parameterName))
      .map(r => r.abbreviation);
    const affected = validateSampleResults(ROW_V11).flatMap(v => v.affectedParameters);
    for (const abbreviation of confusableAbbreviations) {
      expect(affected).not.toContain(abbreviation);
    }
  });

  it('feeds the calculations the right inputs', () => {
    const calculated = runCalculations(ROW_V11);
    const tds = calculated.find(c => c.ruleId === 'CALC_TDS_EC');
    expect(tds?.inputValues).toEqual({ EC: 500 });
    const ionBalance = calculated.find(c => c.ruleId === 'CALC_ION_BAL');
    expect(ionBalance?.inputValues).toMatchObject({ Ca: 40, K: 3.9, Na: 23, Mg: 12 });
  });
});

describe('turbidity abbreviated T', () => {
  const turbidity = { abbreviation: 'T', parameterName: 'Turbidity', value: 12 };

  it('is not taken as temperature', () => {
    const calculated = runCalculations([
      { abbreviation: 'pH', parameterName: 'pH', value: 7.5 },
      { abbreviation: 'TDS', parameterName: 'Total Dissolved Solids', value: 325 },
      { abbreviation: 'Ca Hardness', parameterName: 'Calcium Hardness', value: 100 },
      { abbreviation: 'Alk', parameterName: 'Total Alkalinity', value: 100 },
      turbidity,
    ]);
    expect(calculated.find(c => c.ruleId === 'CALC_LSI')).toBeUndefined();
    expect(calculated.some(c => 'Temperature' in c.inputValues)).toBe(false);
  });

  it('does not override a real temperature result', () => {
    const calculated = runCalculations([
      { abbreviation: 'pH', parameterName: 'pH', value: 7.5 },
      { abbreviation: 'Temp', parameterName: 'Temperature', value: 25 },
      { abbreviation: 'TDS', parameterName: 'Total Dissolved Solids', value: 325 },
      { abbreviation: 'Ca Hardness', parameterName: 'Calcium Hardness', value: 100 },
      { abbreviation: 'Alk', parameterName: 'Total Alkalinity', value: 100 },
      turbidity,
    ]);
    expect(calculated.find(c => c.ruleId === 'CALC_LSI')?.inputValues.Temperature).toBe(25);
  });
});

describe('engines resolve subscript and full-name variants', () => {
  it('uses NH₃-N in the organic nitrogen calculation', () => {
    const calculated = runCalculations([
      { abbreviation: 'TKN', parameterName: 'Total Kjeldahl Nitrogen', value: 5 },
      { abbreviation: 'NH₃-N', parameterName: 'Ammonia Nitrogen', value: 2 },
    ]);
    expect(calculated.find(c => c.ruleId === 'CALC_ORG_N')?.value).toBe(3);
  });

  it('uses Calcium by name in the calcium hardness calculation', () => {
    const calculated = runCalculations([{ abbreviation: '', parameterName: 'Calcium', value: 40 }]);
    expect(calculated.find(c => c.ruleId === 'CALC_CA_H')?.inputValues).toEqual({ Ca: 40 });
  });

  it('uses BOD₅ in the COD ≥ BOD check', () => {
    const validations = validateSampleResults([
      result('COD', 'Chemical Oxygen Demand', 100),
      result('BOD₅', 'Biochemical Oxygen Demand', 200),
    ]);
    expect(validations.map(v => v.ruleId)).toContain('OD_001');
  });

  it('uses Conductivity by name in the TDS/EC check', () => {
    const validations = validateSampleResults([
      result('', 'Conductivity', 500),
      result('TDS', 'Total Dissolved Solids', 100),
    ]);
    expect(validations.find(v => v.ruleId === 'EC_001')?.actualValues.EC).toBe(500);
  });
});
