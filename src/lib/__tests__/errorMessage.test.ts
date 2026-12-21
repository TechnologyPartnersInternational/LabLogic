import { describe, expect, it } from 'vitest';
import { errorMessage, isConflictError, providerErrorMessage } from '../errorMessage';

describe('user-facing operation errors', () => {
  it('keeps intentional native application errors', () => {
    expect(errorMessage(new Error('Check the collection date.'), 'fallback')).toBe('Check the collection date.');
  });

  it.each([
    ['23505', 'already exists'],
    ['23503', 'linked to other records'],
    ['23514', 'required rules'],
    ['42501', 'permission'],
    ['PGRST301', 'Sign in again'],
    ['40001', 'Refresh'],
    ['PT409', 'Refresh'],
    ['LL016', 'retain at least one administrator'],
  ])('maps database error %s without leaking the message or details', (code, expected) => {
    const error = { code, message: 'raw SQL record client_name=Sensitive', details: 'secret detail', hint: 'private hint' };
    const result = errorMessage(error, 'fallback');
    expect(result).toContain(expected);
    expect(result).not.toMatch(/Sensitive|secret|private|SQL/);
  });

  it('identifies deterministic and genuine serialization conflicts without misclassifying denial or timeout', () => {
    expect(isConflictError({code:'PT409'})).toBe(true);
    expect(isConflictError({code:'40001'})).toBe(true);
    for (const failure of [{code:'42501'}, {code:'PGRST003'}, {code:'54000'}, {code:'23505'}, {status:409}, null, undefined])
      expect(isConflictError(failure)).toBe(false);
  });

  it('handles native database failures and network failures safely', () => {
    expect(errorMessage(new Error('duplicate key value violates unique constraint "clients_code_key"'), 'fallback')).toContain('already exists');
    expect(errorMessage(new Error('new row violates row-level security policy'), 'fallback')).toContain('permission');
    expect(errorMessage(new Error('Failed to fetch'), 'fallback')).toContain('connection');
    const wrapped = Object.assign(new Error('private server error'), { code: 'XX000' });
    expect(errorMessage(wrapped, 'fallback')).toBe('fallback');
  });

  it('fails closed for uncategorized server errors and untrusted objects', () => {
    for (const input of [null, undefined, 'failure', {}, { message: 1 }, { message: ' ' }, { message: 'database error' }, { code: '__proto__', message: 'secret' }, { code: 'XX000', message: 'secret' }, { message: 'secret', details: 'SQL' }]) {
      expect(errorMessage(input, 'fallback')).toBe('fallback');
    }
  });
});



describe('external provider error boundary (#44)', () => {
  it.each([
    ['invalid_credentials', 'Invalid email or password'],
    ['email_not_confirmed', 'Confirm your email'],
    ['weak_password', 'stronger password'],
    ['same_password', 'different'],
    ['over_email_send_rate_limit', 'Too many email requests'],
    ['otp_expired', 'expired'],
    ['LL016', 'retain at least one administrator'],
    ['42501', 'permission'],
  ])('maps %s without copying provider text', (code, expected) => {
    const error = Object.assign(new Error('private backend <script>secret</script>'), { code });
    const result = providerErrorMessage(error, 'Try again.');
    expect(result).toContain(expected);
    expect(result).not.toMatch(/private|secret|script/);
  });
  it('never displays unknown provider messages, even if wrapped as Error', () => {
    for (const error of [new Error('backend token abc'), { message: 'secret' }, { code: '__proto__' }, { code: 'unknown', message: 'secret' }, null, 'secret']) {
      expect(providerErrorMessage(error, 'Try again.')).toBe('Try again.');
    }
  });
  it('does not reveal whether a specific account exists', () => {
    for (const code of ['email_exists', 'user_already_exists', 'user_not_found']) {
      expect(providerErrorMessage({ code, message: 'private address' }, 'Try again.')).toBe('Try again.');
    }
  });
});
