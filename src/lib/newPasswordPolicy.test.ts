import { describe, expect, it } from 'vitest';
import { newPasswordError } from './newPasswordPolicy';

describe('new credential baseline (AUTH-04)', () => {
  it.each(['password', 'PASSWORD', '12345678', ' Password ', '11111111', 'aaaaaaaa', '        '])('rejects weak input %j', (password) => {
    expect(newPasswordError(password)).toContain('common password');
  });
  it.each(['', 'short', '1234567', 'Abcd-23456789!', '🧪🧪🧪🧪🧪🧪🧪a'])('retains the minimum length %j', (password) => {
    expect(newPasswordError(password)).toContain('at least 15');
  });
  it.each(['synthetic-password', 'long unique testing phrase', ' passphrase with spaces ', 'abc123XY-abcdef', 'abcd-1234567890', 'abc🧪12345678901'])('allows a non-blocklisted passphrase %j', (password) => {
    expect(newPasswordError(password)).toBeNull();
  });
});
