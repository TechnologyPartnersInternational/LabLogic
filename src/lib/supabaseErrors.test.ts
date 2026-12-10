import { describe, expect, it } from 'vitest';
import { isDuplicateKeyError } from './supabaseErrors';

describe('isDuplicateKeyError', () => {
  it('recognises a duplicate key error', () => {
    expect(isDuplicateKeyError({ code: '23505', message: 'duplicate key' })).toBe(true);
    expect(isDuplicateKeyError({ code: '42501' })).toBe(false);
    expect(isDuplicateKeyError(new Error('boom'))).toBe(false);
    expect(isDuplicateKeyError(null)).toBe(false);
  });
});
