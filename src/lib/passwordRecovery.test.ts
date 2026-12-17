import { describe, expect, it, vi } from 'vitest';
import { createPasswordRecoveryTracker } from './passwordRecovery';

const user = (id: string) => ({ user: { id } });
describe('password recovery authorization marker', () => {
  it('requires the provider recovery event and consumes only the matching identity', () => {
    const t = createPasswordRecoveryTracker();
    const listener = vi.fn();
    const unsubscribe = t.subscribe(listener);
    t.onAuthEvent('INITIAL_SESSION', user('a'));
    t.onAuthEvent('SIGNED_IN', user('a'));
    expect(t.snapshot()).toBeNull();
    t.onAuthEvent('PASSWORD_RECOVERY', user('a'));
    expect(t.snapshot()).toBe('a');
    t.onAuthEvent('TOKEN_REFRESHED', user('a'));
    expect(listener).toHaveBeenCalledTimes(1);
    expect(t.consume('b')).toBe(false);
    expect(t.consume('a')).toBe(true);
    expect(t.consume('a')).toBe(false);
    expect(t.snapshot()).toBeNull();
    t.onAuthEvent('SIGNED_IN', user('a'));
    expect(t.snapshot()).toBeNull();
    unsubscribe();
    t.onAuthEvent('PASSWORD_RECOVERY', user('a'));
    expect(listener).toHaveBeenCalledTimes(2);
  });
  it('clears recovery on identity change or sign-out', () => {
    const t = createPasswordRecoveryTracker();
    t.onAuthEvent('PASSWORD_RECOVERY', user('a'));
    t.onAuthEvent('SIGNED_IN', user('b'));
    expect(t.snapshot()).toBeNull();
    t.onAuthEvent('PASSWORD_RECOVERY', user('b'));
    t.onAuthEvent('SIGNED_OUT', null);
    expect(t.snapshot()).toBeNull();
  });
});
