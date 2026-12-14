import { describe, expect, it } from 'vitest';
import { parseCalculationDraft } from './calculationSettings';

describe('calculation draft numeric integrity', () => {
  it.each(['', '  ', '1x', '0x10', 'Infinity', '1e999', 'NaN', '1e-', '2,5'])('rejects invalid input %j', value => {
    expect(parseCalculationDraft({ value })).toBeNull();
  });
  it('preserves explicit zero, sign, fractions and scientific notation', () => {
    expect({ ...parseCalculationDraft({ value: '0', negative: '-1', fraction: '.5', exponent: '1.5e2' }) }).toEqual({ value: 0, negative: -1, fraction: .5, exponent: 150 });
  });
  it('preserves an untouched empty configuration', () => {
    expect({ ...parseCalculationDraft({}) }).toEqual({});
  });
});
