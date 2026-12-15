import {describe,it,expect} from 'vitest';
import {flagReason,flagResolutionLabel,prepareFlagPage,type RecordedFlag} from './recordedValidationFlags';
const id=(n:number)=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const row:RecordedFlag={id:id(1),actor_id:'actor',organization_id:'lab',project_id:id(100),project_code:'P',sample_name:'S',parameter_name:'Synthetic',result_id:id(101),result_updated_at:'v1',code:'SYN',message:'Check',severity:'warning',created_at:'date',resolved:null,reason:null,resolved_by:null,resolved_at:null,resolved_by_name:null,resolved_result_updated_at:null,can_acknowledge:true};
const ack={...row,resolved:true,reason:'reviewed',resolved_by:'qa',resolved_at:'date',resolved_by_name:'QA',resolved_result_updated_at:'v1',can_acknowledge:false};
describe('recorded flag evidence',()=>{
 it('requires a bounded nonblank reason',()=>{
   expect(flagReason('  reason  ')).toBe('reason');expect(flagReason('  ')).toBeNull();
   expect(flagReason('a'.repeat(500))).not.toBeNull();expect(flagReason('a'.repeat(501))).toBeNull();
   expect(flagReason('😀'.repeat(500))).not.toBeNull();
 });
 it('does not fabricate legacy resolution or carry a resolution forward to another revision',()=>{
   expect(flagResolutionLabel(row,'v1')).toBe('Open recorded flag');
   expect(flagResolutionLabel({...row,resolved:true},'v1')).toContain('incomplete evidence');
   expect(flagResolutionLabel(ack,'v1')).toContain('this result revision');
   expect(flagResolutionLabel(ack,'v2')).toContain('earlier result revision');
 });
 it('validates identity, cursor, duplicates and exact lookahead',()=>{
   expect(prepareFlagPage([row],'actor','lab',null).rows).toEqual([row]);
   expect(prepareFlagPage(Array.from({length:51},(_,i)=>({...row,id:id(i+1)})),'actor','lab',null).next).toBe(id(50));
   for(const rows of [null,[{...row,organization_id:'other'}],[{...row,actor_id:'other'}],[row,row],[{...ack,can_acknowledge:true}],[{...row,reason:'legacy'}]])expect(()=>prepareFlagPage(rows,'actor','lab',null)).toThrow();
   expect(()=>prepareFlagPage([row],'actor','lab',id(1))).toThrow();
 });
});
