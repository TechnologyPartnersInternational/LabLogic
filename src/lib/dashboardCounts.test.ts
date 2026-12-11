import { describe, expect, it } from 'vitest';
import { requireExactCount } from './dashboardCounts';

describe('dashboard exact counts', () => {
  it('preserves counts beyond the default 1000 row cap', () => {
    expect(requireExactCount({ count: 12501, error: null })).toBe(12501);
  });
  it('accepts a genuine zero', () => {
    expect(requireExactCount({ count: 0, error: null })).toBe(0);
  });
  it('rejects missing counts and read failures', () => {
    expect(() => requireExactCount({ count: null, error: null })).toThrow();
    expect(() => requireExactCount({ count: 0, error: new Error('denied') })).toThrow('denied');
    expect(() => requireExactCount({ count: -1, error: null })).toThrow();
    expect(() => requireExactCount({ count: NaN, error: null })).toThrow();
  });
});
