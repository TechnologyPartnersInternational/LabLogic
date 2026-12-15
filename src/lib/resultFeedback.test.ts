import { describe,it,expect } from 'vitest';
import { formatRejectionReason,prepareFeedbackPage,type FeedbackRow } from './resultFeedback';
const identity={orgId:'lab',resultId:'result',revision:'2026-12-15T01:00:00Z'};
const make=(i:number):FeedbackRow=>({id:'f0000000-0000-4000-8000-'+String(i).padStart(12,'0'),organization_id:'lab',result_id:'result',result_updated_at:identity.revision,created_at:'2026-12-14T01:00:00.000001Z',event_kind:'rejected',actor_id:'reviewer',actor_name:null,actor_source:'authenticated',from_status:'pending_review',to_status:'draft',reason:'Recheck',analyst_note:null});
describe('result feedback history',()=>{
 it('preserves general-only and specific reasons for the intended result',()=>{
   expect(formatRejectionReason(' Review ','  ')).toBe('Review');
   expect(formatRejectionReason(' Review ',' Test 1 ')).toBe('Review\n\nSpecific issue: Test 1');
 });
 it('paginates 51 events using an exact stable cursor',()=>{
   const rows=Array.from({length:51},(_,i)=>make(51-i));
   const first=prepareFeedbackPage(rows,identity,null);
   expect(first.rows).toHaveLength(50);expect(first.next?.id).toBe(make(2).id);
   expect(prepareFeedbackPage([make(1)],identity,first.next).rows).toEqual([make(1)]);
 });
 it('refuses stale, foreign, duplicated and out-of-order history',()=>{
   const r=make(2);
   for(const rows of [[{...r,result_updated_at:'old'}],[{...r,organization_id:'other'}],[{...r,result_id:'other'}],[r,r],[make(1),r]])expect(()=>prepareFeedbackPage(rows,identity,null)).toThrow();
   expect(()=>prepareFeedbackPage([r],identity,{id:r.id,created_at:r.created_at})).toThrow();
 });
});
