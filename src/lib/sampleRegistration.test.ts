import { describe, expect, it } from 'vitest';
import { maxSampleSequence, validateRegistrationSelection, planSampleIds, generateFieldIds } from './sampleRegistration';

describe('sample registration planning', () => {
  const configs = [{id:'w',matrix:'surface_water'}, {id:'s',matrix:'sediment'}, {id:'a',matrix:'air'}];
  const samples = [{matrix:'surface_water'},{matrix:'sediment'}];
  it('requires configured tests for every matrix in a mixed batch', () => {
    expect(validateRegistrationSelection(samples,['w','s'],configs)).toBeNull();
    expect(validateRegistrationSelection(samples,['w'],configs)).toContain('sediment');
  });
  it('rejects stale, duplicate and unrelated configurations', () => {
    for (const selected of [['w','s','missing'],['w','s','a'],['w','w','s']]) {
      expect(validateRegistrationSelection(samples,selected,configs)).not.toBeNull();
    }
  });
  it('rejects empty registrations', () => {
    expect(validateRegistrationSelection([],['w'],configs)).not.toBeNull();
    expect(validateRegistrationSelection(samples,[],configs)).not.toBeNull();
  });
  it('uses numeric sequence beyond 999 and never undercounts legacy IDs', () => {
    expect(maxSampleSequence([{sample_id:'SYN-999'},{sample_id:'SYN-1000'}])).toBe(1000);
    expect(maxSampleSequence([{sample_id:'legacy'},{sample_id:'other'}])).toBe(2);
    expect(maxSampleSequence([])).toBe(0);
    expect(maxSampleSequence([{sample_id:'SYN-001'},{sample_id:'SYN-001'}])).toBe(1);
  });
});

describe('physical sample identifiers', () => {
  it('assigns distinct lab IDs across depths and rows', () => {
    expect(planSampleIds('SYN',999,[{depths:['0-10','10-20'],custom_depth:' 0-10 '},{}])).toEqual([
      [{sample_id:'SYN-999',depth:'0-10'},{sample_id:'SYN-1000',depth:'10-20'}],
      [{sample_id:'SYN-1001',depth:null}],
    ]);
  });
  it('preserves typed leading zeroes and refuses invalid series', () => {
    expect(generateFieldIds('SW','0076','2',0)).toEqual(['SW-0076','SW-0077']);
    expect(generateFieldIds('','0','2',3)).toEqual(['000','001']);
    for (const [start,count] of [['','2'],['-1','2'],['1.5','2'],['1',''],['1','101'],['9007199254740991','2']]) {
      expect(generateFieldIds('SW',start,count,3)).toEqual([]);
    }
  });
});
