import { describe, expect, it } from 'vitest';
import { bodiesInUse, isListedBody } from './methodBodies';

describe('method bodies', () => {
  it('knows the listed bodies', () => {
    expect(isListedBody('AOAC')).toBe(true);
    expect(isListedBody('NIOSH')).toBe(true);
    expect(isListedBody('USP')).toBe(false);
  });

  it('orders bodies in use with listed bodies first, then others alphabetically', () => {
    expect(bodiesInUse(['USP', 'Internal', 'APHA', 'JIS', 'APHA', 'DIN'])).toEqual(['APHA', 'DIN', 'Internal', 'JIS', 'USP']);
  });
});
