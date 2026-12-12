import { describe, expect, it } from 'vitest';
import { bulkColumnHeader as h, resolveBulkColumn as r, bulkHeadersValid as v } from '../bulkColumns';

const a = {id:'a',matrix:'water',canonical_unit:'mg/L',parameter:{abbreviation:'Ca'}};
const b = {...a,id:'b'};
const c = {...a,id:'c',matrix:'soil',canonical_unit:'mg/kg'};
describe('bulk configuration identity (#26, #28)', () => {
  it('selects the exact configuration and rejects wrong matrix or ambiguity', () => {
    expect(r([a,b,c],h(a),'water')).toBe(a);
    expect(r([a,b,c],h(b),'water')).toBe(b);
    expect(r([a,b,c],h(c),'water')).toBeUndefined();
    expect(r([a,b,c],'Ca','water')).toBeUndefined();
    expect(r([a,c],'Ca','water')).toBe(a);
    expect(r([a,c],'Ca','soil')).toBe(c);
    expect(r([a],{},'water')).toBeUndefined();
  });
  it('requires identity headers, units, and unique analytical columns', () => {
    expect(v(['Sample ID','Field ID','Matrix',h(a)],['','','','(mg/L)'])).toBe(true);
    expect(v(['Sample ID','Field ID','Matrix',h(a),h(a)],['','','','(mg/L)','(mg/L)'])).toBe(false);
    expect(v(['Sample ID','Field ID','Matrix',h(a)],['','','',''])).toBe(false);
    expect(v(['Wrong','Field ID','Matrix',h(a)],['','','','(mg/L)'])).toBe(false);
  });
});
