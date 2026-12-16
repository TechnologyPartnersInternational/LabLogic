import { describe, expect, it } from 'vitest';
import { hasClientNameMatch } from '../clientNameMatch';

describe('advisory duplicate client detection', () => {
  const clients = [{ name: 'Technology Partners International' }, { name: 'Acme Oil' }];
  it('detects exact, case-insensitive and whitespace-normalized matches', () => {
    expect(hasClientNameMatch('Acme Oil', clients)).toBe(true);
    expect(hasClientNameMatch('  ACME   oil ', clients)).toBe(true);
    expect(hasClientNameMatch('Ａｃｍｅ Oil', clients)).toBe(true);
  });
  it('does not confuse distinct names or empty inputs', () => {
    expect(hasClientNameMatch('Acme Oil Services', clients)).toBe(false);
    expect(hasClientNameMatch('Acme', clients)).toBe(false);
    expect(hasClientNameMatch('   ', clients)).toBe(false);
    expect(hasClientNameMatch('Acme Oil', [])).toBe(false);
  });
});

