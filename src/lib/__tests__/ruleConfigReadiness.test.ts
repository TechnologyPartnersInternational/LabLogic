import { describe, it, expect } from 'vitest';
import { ruleConfigReadiness as r, indexRuleConfigs as i } from '../ruleConfigReadiness';

describe('scientific configuration readiness (#32, #34)', () => {
  it('distinguishes pending, error, success and unknown reads', () => {
    expect(r({isSuccess:true,isError:false,isPending:false})).toBe('ready');
    expect(r({isSuccess:false,isError:true,isPending:false})).toBe('unavailable');
    expect(r({isSuccess:false,isError:false,isPending:true})).toBe('loading');
    expect(r({isSuccess:true,isError:true,isPending:false})).toBe('unavailable');
    expect(r({isSuccess:false,isError:false,isPending:false})).toBe('unavailable');
  });
  it('retains explicit disabled rules and rejects duplicates and empty keys', () => {
    expect(Object.keys(i([]))).toHaveLength(0);
    expect(i([{rule_id:'a',enabled:false}]).a.enabled).toBe(false);
    expect(() => i([{rule_id:'a'},{rule_id:'a'}])).toThrow();
    expect(() => i([{rule_id:''}])).toThrow();
    expect(i([{rule_id:'__proto__',enabled:true}]).__proto__.enabled).toBe(true);
  });
});
