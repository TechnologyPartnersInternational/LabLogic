import {describe,expect,it} from 'vitest';
import {errorMessage} from '../errorMessage';
describe('unknown error handling',()=>{
 it('handles native and database errors without unsafe casts',()=>{
  expect(errorMessage(new Error('failed'),'fallback')).toBe('failed');
  expect(errorMessage({message:'database error'},'fallback')).toBe('database error');
  for(const input of [null,undefined,'failure',{}, {message:1},{message:' '}]) expect(errorMessage(input,'fallback')).toBe('fallback');
 });
});
