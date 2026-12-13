import { describe, expect, it } from 'vitest';
import { assertCertificateMatrix as check } from '../certificateIntegrity';
const a = {id:'a',sample_id:'S1'}, b = {id:'b',sample_id:'S2'};
const x = {id:'r1',sample_id:'a',sample_name:'S1',parameter_abbr:'Pb',parameter_name:'Lead',lab_section:'instrumentation',canonical_unit:'mg/L',mdl:0.01,loq:0.02,method_code:'M1'};
const y = {...x,id:'r2',sample_id:'b',sample_name:'S2'};
describe('certificate matrix integrity (#39, #40)', () => {
  it('accepts compatible results and genuine zero detection limits', () => {
    expect(() => check([a,b],[x,y])).not.toThrow();
    expect(() => check([a],[{...x,mdl:0,loq:0}])).not.toThrow();
  });
  it('rejects duplicate identities and overwritten result cells', () => {
    expect(() => check([a,{...b,sample_id:'S1'}],[x])).toThrow();
    expect(() => check([a,a],[x])).toThrow();
    expect(() => check([a],[x,{...x,id:'r2'}])).toThrow();
    expect(() => check([a,b],[x,{...y,id:'r1'}])).toThrow();
    expect(() => check([a,b],[x,{...y,sample_name:'S1'}])).toThrow();
  });
  it('rejects missing or invalid analytical metadata', () => {
    expect(() => check([a],[{...x,method_code:''}])).toThrow();
    expect(() => check([a],[{...x,canonical_unit:null}])).toThrow();
    expect(() => check([a],[{...x,mdl:NaN}])).toThrow();
    expect(() => check([a],[{...x,loq:0}])).toThrow();
  });
  it('rejects mixed column metadata rather than borrowing it from another result', () => {
    for (const change of [{method_code:'M2'},{mdl:0.015},{loq:0.03},{canonical_unit:'ug/L'},{parameter_name:'Other lead'},{lab_section:'wet_chemistry'}]) {
      expect(() => check([a,b],[x,{...y,...change}])).toThrow();
    }
  });
});
