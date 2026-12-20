import {describe,expect,it} from 'vitest';
import {parseDraftWarningMap,warningReason,readSubmissionWarningEvidence} from './submissionWarnings';
const flag={id:'f',code:'W',message:'Check value'};
describe('submission warning evidence',()=>{
 it('requires the exact selected result map and distinct recorded flags',()=>{
  expect(parseDraftWarningMap({a:[flag],b:[]},['a','b'])).toEqual({a:[flag],b:[]});
  expect(()=>parseDraftWarningMap({a:[flag,flag]},['a'])).toThrow();
  expect(()=>parseDraftWarningMap({b:[]},['a'])).toThrow();
 });
 it('requires a nonblank bounded explanation',()=>{
  expect(warningReason(' ')).toBeNull();
  expect(warningReason('a'.repeat(2001))).toBeNull();
  expect(warningReason('  verified  ')).toBe('verified');
 });
 it('preserves recorded flags separately from scientific advisories',()=>{
  const evidence={reason:'Confirmed',flags:[flag],advisories:['OD_001'],actorId:'a',sourceRevision:'r',recordedAt:'t'};
  expect(readSubmissionWarningEvidence(evidence)).toEqual(evidence);
  expect(readSubmissionWarningEvidence({...evidence,advisories:[1]})).toBeNull();
 });
});
