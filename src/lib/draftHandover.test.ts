import {describe,expect,it} from 'vitest';
import {readDraftHandoverHistory,priorAnalyticalOwner,validHandoverReason} from './draftHandover';
const event={from_actor:'original',from_name:'Original',to_actor:'receiver',to_name:'Receiving analyst',authorized_by:'supervisor',reason:'Shift handover',transferred_at:'2026-12-20',source_revision:'v1'};
describe('controlled draft handover evidence',()=>{
 it('retains actual prior, receiving and authorizing actors',()=>{
  expect(readDraftHandoverHistory([event])).toEqual([event]);
  expect(priorAnalyticalOwner([event],'original')).toBe(true);
  expect(priorAnalyticalOwner([event],'receiver')).toBe(false);
 });
 it('fails closed for malformed history and accepts legacy rows without history',()=>{
  expect(readDraftHandoverHistory(undefined)).toEqual([]);
  expect(readDraftHandoverHistory([{...event,reason:''}])).toBeNull();
  expect(priorAnalyticalOwner([{...event,reason:''}],'receiver')).toBe(true);
 });
 it('requires nonblank, bounded reason',()=>{
  expect(validHandoverReason('  ')).toBeNull();
  expect(validHandoverReason('x'.repeat(2001))).toBeNull();
  expect(validHandoverReason('  documented  ')).toBe('documented');
 });
});
