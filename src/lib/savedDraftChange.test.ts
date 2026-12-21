import {describe,expect,it} from 'vitest';
import {requiresSavedDraftReason,validSavedDraftReason} from './savedDraftChange';
describe('saved analytical edit reasons',()=>{
 const previous={entered_value:'12.0',canonical_value:12,entered_unit:'mg/L',canonical_unit:'mg/L',qualifier:null,is_below_mdl:false};
 it('requires a fresh reason for changed measured text, quantity, qualifier or clearing',()=>{
  for(const patch of [{entered_value:'12.00'},{canonical_value:13},{qualifier:'ND'},{entered_value:null,canonical_value:null}])expect(requiresSavedDraftReason(previous,patch)).toBe(true);
 });
 it('does not require a reason for a first entry or exact no-op',()=>{
  expect(requiresSavedDraftReason({entered_value:null,canonical_value:null},{entered_value:'12'})).toBe(false);
  expect(requiresSavedDraftReason(previous,previous)).toBe(false);
  expect(requiresSavedDraftReason(previous,{})).toBe(false);
 });
 it('preserves edit history after clearing and rejects blank or oversized reasons',()=>{
  expect(requiresSavedDraftReason({entered_value:null,canonical_value:null,draft_edit_number:1},{entered_value:'12'})).toBe(true);
  expect(validSavedDraftReason(' \n ')).toBe(false);expect(validSavedDraftReason('x'.repeat(2001))).toBe(false);expect(validSavedDraftReason('Instrument record correction')).toBe(true);
 });
});
