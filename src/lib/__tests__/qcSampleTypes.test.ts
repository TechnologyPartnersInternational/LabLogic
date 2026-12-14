import { isBlankQcSampleType, describe, expect, it } from 'vitest';
import { QC_SAMPLE_TYPES, isQcSampleType, registrationSampleType } from '../qcSampleTypes';

describe('QC sample registration (#23)', () => {
  it('preserves every supported control sample code', () => {
    expect(QC_SAMPLE_TYPES).toEqual(['CS', 'FB', 'TB', 'EB', 'DUP', 'MS', 'MSD']);
    for (const code of QC_SAMPLE_TYPES) {
      expect(isQcSampleType(code)).toBe(true);
      expect(registrationSampleType('qc', code)).toBe(code);
    }
  });
  it('preserves ordinary sample registration', () => {
    expect(registrationSampleType('normal')).toBe('grab');
    expect(registrationSampleType('normal', 'FB')).toBe('grab');
  });
  it('rejects unclassified or invalid QC samples instead of saving a generic code', () => {
    for (const code of [undefined, '', 'qc', 'blank', 'DUP ', 'other']) {
      expect(isQcSampleType(code)).toBe(false);
      expect(() => registrationSampleType('qc', code)).toThrow('Choose a valid QC sample type');
    }
  });
});

it('identifies only field, trip and equipment blanks for advisory evidence', () => {
  for (const type of ['FB','TB','EB']) expect(isBlankQcSampleType(type)).toBe(true);
  for (const type of ['CS','DUP','MS','MSD','grab','composite',null,undefined]) expect(isBlankQcSampleType(type)).toBe(false);
});
