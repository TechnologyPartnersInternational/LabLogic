import { describe, expect, it } from 'vitest';
import { newPasswordError } from './newPasswordPolicy';

describe('new credential baseline (AUTH-04)', () => {
  it.each(['password', 'PASSWORD', '12345678', ' Password ', '11111111', 'aaaaaaaa', '        '])('rejects weak input %j', (password) => {
    expect(newPasswordError(password)).toContain('common password');
  });
  it.each(['', 'short', '1234567'])('retains the minimum length %j', (password) => {
    expect(newPasswordError(password)).toContain('at least 8');
  });
  it.each(['synthetic-password', 'long unique testing phrase', ' passphrase with spaces ', 'abc123XY'])('allows a non-blocklisted passphrase %j', (password) => {
    expect(newPasswordError(password)).toBeNull();
  });
});
