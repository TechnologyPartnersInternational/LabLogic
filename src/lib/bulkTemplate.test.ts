import { describe, expect, it } from 'vitest';
import { bulkScopeRows, bulkScopeMatches, bulkSampleIdentity, bulkRowMatches, bulkSheetWithinLimits } from './bulkTemplate';
const configs=[{id:'b',revision:'2'},{id:'a',revision:'1'}];
const sample={sample_id:'S-1',field_id:'F1',matrix:'water',depth:'20',id:'record-1'};
describe('project-bound bulk template (#28)',()=>{
  it('refuses another laboratory, project, department or changed configuration even when sample IDs overlap',()=>{
    const expected=bulkScopeRows('lab','project','department',configs);
    expect(bulkScopeMatches(expected,bulkScopeRows('lab','project','department',[...configs].reverse()))).toBe(true);
    expect(bulkScopeMatches(expected,bulkScopeRows('lab','other','department',configs))).toBe(false);
    expect(bulkScopeMatches(expected,bulkScopeRows('other','project','department',configs))).toBe(false);
    expect(bulkScopeMatches(expected,bulkScopeRows('lab','project','other',configs))).toBe(false);
    expect(bulkScopeMatches(expected,bulkScopeRows('lab','project','department',[{id:'a',revision:'changed'},configs[0]]))).toBe(false);
    expect(bulkScopeMatches(expected,[])).toBe(false);
    expect(bulkScopeMatches(expected,[...expected,['extra']])).toBe(false);
  });
  it('identifies depth variants by exact sample record and checks all displayed identity cells',()=>{
    expect(bulkRowMatches(sample,bulkSampleIdentity(sample))).toBe(true);
    expect(bulkRowMatches({...sample,depth:'40',id:'record-2'},bulkSampleIdentity(sample))).toBe(false);
    expect(bulkRowMatches(sample,['S-1','F1','water',20,'record-1'])).toBe(true);
    expect(bulkRowMatches(sample,['S-1','F1','soil','20','record-1'])).toBe(false);
    expect(bulkRowMatches(sample,['S-1',{formula:'x'},'water','20','record-1'])).toBe(false);
  });
  it('limits worksheet dimensions before parsing cells',()=>{
    expect(bulkSheetWithinLimits(102,45)).toBe(true);
    expect(bulkSheetWithinLimits(10003,5)).toBe(false);
    expect(bulkSheetWithinLimits(3,506)).toBe(false);
    expect(bulkSheetWithinLimits(10000,50)).toBe(false);
    expect(bulkSheetWithinLimits(NaN,5)).toBe(false);
  });
});
