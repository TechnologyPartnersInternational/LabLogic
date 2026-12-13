import { describe, it, expect } from 'vitest';
import { validateParameterConfig } from '../parameterConfigValidation';
const valid = { canonical_unit: ' mg/L ', mdl: '0.001', loq: '0.005', min_value: '', max_value: '', decimal_places: '2' };
describe('parameter configuration inputs', () => {
  it('preserves null optional bounds and trims the unit', () => {
    expect(validateParameterConfig(valid)).toEqual({ ok:true, values:{canonical_unit:'mg/L',mdl:0.001,loq:0.005,min_value:null,max_value:null,decimal_places:2} });
  });
  it.each([
    ['mdl','','mdl'], ['mdl','-1','mdl'], ['loq','-1','loq'], ['loq','0.0001','loq'],
    ['decimal_places','2.5','decimal_places'], ['decimal_places','11','decimal_places'], ['decimal_places','','decimal_places'],
    ['canonical_unit',' ','canonical_unit'], ['mdl','1e-7','mdl'], ['mdl','0x10','mdl'], ['mdl','Infinity','mdl'],
    ['loq','1000000','loq'], ['min_value','abc','min_value'],
  ])('rejects %s = %s', (field,value,errorField) => {
    const result = validateParameterConfig({...valid,[field]:value});
    expect(result.ok).toBe(false);
    if ('errors' in result) expect(result.errors).toHaveProperty(errorField);
  });
  it('rejects missing required form fields without throwing', () => expect(validateParameterConfig({})).toMatchObject({ok:false,errors:{canonical_unit:expect.any(String),mdl:expect.any(String),loq:expect.any(String),decimal_places:expect.any(String)}}));
  it('rejects reversed bounds', () => expect(validateParameterConfig({...valid,min_value:'10',max_value:'2'})).toMatchObject({ok:false,errors:{max_value:expect.any(String)}}));
  it.each([{mdl:'0',loq:'0'},{mdl:'1e-6'},{min_value:'-40',max_value:'100'}])('accepts valid input %j', overrides => {
    expect(validateParameterConfig({...valid,...overrides}).ok).toBe(true);
  });
});
