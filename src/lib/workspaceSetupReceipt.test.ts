import {describe,expect,it} from 'vitest';
import {verifyWorkspaceSetupReceipt} from './workspaceSetupReceipt';
const receipt={lab_id:'lab-a',pack:'environmental',department_slugs:['microbiology','wet-chemistry'],settings:{lab_type:'environmental',lab_address:'Synthetic address'}};
const verify=(value:unknown)=>verifyWorkspaceSetupReceipt(value,'lab-a','environmental',['wet-chemistry','microbiology'],{lab_address:'Synthetic address'});
describe('workspace setup acknowledgement',()=>{
  it('requires exact actor-scoped configuration receipt independent of slug ordering',()=>expect(()=>verify(receipt)).not.toThrow());
  it.each([null,{...receipt,lab_id:'lab-b'},{...receipt,pack:'food_beverage'},{...receipt,department_slugs:['wet-chemistry','wet-chemistry']},{...receipt,department_slugs:['wet-chemistry']},{...receipt,settings:{...receipt.settings,lab_address:'different'}},{...receipt,settings:{...receipt.settings,lab_email:'unexpected'}}])('refuses incomplete or contradictory acknowledgement %j',value=>expect(()=>verify(value)).toThrow());
});
