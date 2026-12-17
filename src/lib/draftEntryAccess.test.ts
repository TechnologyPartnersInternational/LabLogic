import {describe,expect,it} from 'vitest';
import {canEditMeasuredDraft,canEditAnalystNote} from './analystNoteAccess';
import {draftSaveErrorMessage, DraftSaveError, UNCONFIRMED_DRAFT_SAVE} from './draftSaveError';
const result={status:'draft',is_calculated:false,entered_by:'other',entered_value:'3',canonical_value:3,parameter_config:{parameter:{department_id:'d',lab_section:'wet_chemistry'}}};
const role={role:'wet_chemistry_analyst',department_id:'d',lab_section:null};
describe('measured-draft edit and failure boundaries (#27, #28, #44)',()=>{
  it('permits claim of an empty assigned placeholder but never another filled draft',()=>{
    expect(canEditMeasuredDraft(result,'actor',[role])).toBe(false);
    expect(canEditMeasuredDraft({...result,entered_value:null,canonical_value:null},'actor',[role])).toBe(true);
    expect(canEditMeasuredDraft({...result,entered_value:null,canonical_value:0},'actor',[role])).toBe(false);
    expect(canEditMeasuredDraft({...result,entered_value:'ND',canonical_value:null},'actor',[role])).toBe(false);
    const unclaimed={...result,entered_value:null,canonical_value:null};
    expect(canEditAnalystNote(unclaimed,'actor',[role])).toBe(false);
    expect(canEditMeasuredDraft({...result,entered_by:'actor'},'actor',[role])).toBe(true);
  });
  it('requires assignment rather than administrator, QA or supervisor privileges',()=>{
    const own={...result,entered_by:'actor'};
    for(const r of [{...role,department_id:'other'},{...role,role:'admin'},{...role,role:'qa_officer'},{...role,role:'lab_supervisor'}])
      expect(canEditMeasuredDraft(own,'actor',[r])).toBe(false);
    for(const row of [{...own,status:'approved'},{...own,status:'pending_review'},{...own,is_calculated:true}])
      expect(canEditMeasuredDraft(row,'actor',[role])).toBe(false);
  });
  it('distinguishes confirmed rollback from an uncertain transport outcome, without raw error text',()=>{
    expect(draftSaveErrorMessage({code:'PT409',message:'private data'})).toContain('No batch changes were committed');
    expect(draftSaveErrorMessage({code:'42501',message:'private data'})).toContain('permission');
    expect(draftSaveErrorMessage(new Error('private network data'))).toBe(UNCONFIRMED_DRAFT_SAVE);
    expect(draftSaveErrorMessage({code:'XX000',message:'private data'})).toBe(UNCONFIRMED_DRAFT_SAVE);
    expect(draftSaveErrorMessage(new DraftSaveError('Nothing was submitted.'))).toBe('Nothing was submitted.');
  });
});
