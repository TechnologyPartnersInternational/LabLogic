import { describe, expect, it } from 'vitest';
import { maxSampleSequence, validateRegistrationSelection } from './sampleRegistration';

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
