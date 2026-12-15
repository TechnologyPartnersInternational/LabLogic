import {describe,expect,it} from 'vitest';
import {canEditAnalystNote} from './analystNoteAccess';
const row={status:'draft',is_calculated:false,entered_by:'a',parameter_config:{parameter:{department_id:'d',lab_section:'wet_chemistry'}}};
const role={role:'wet_chemistry_analyst',department_id:'d',lab_section:null};
describe('result comment permissions',()=>{
  it('permits only the owning assigned analyst for a measured draft',()=>{
    expect(canEditAnalystNote(row,'a',[role])).toBe(true);
    expect(canEditAnalystNote(row,'b',[role])).toBe(false);
    expect(canEditAnalystNote(row,'a',[{...role,department_id:'other'}])).toBe(false);
    expect(canEditAnalystNote(row,'a',[{...role,role:'lab_supervisor'}])).toBe(false);
    expect(canEditAnalystNote(row,'a',[{...role,role:'qa_officer'}])).toBe(false);
    expect(canEditAnalystNote({...row,status:'approved'},'a',[role])).toBe(false);
    expect(canEditAnalystNote({...row,is_calculated:true},'a',[role])).toBe(false);
    expect(canEditAnalystNote({...row,entered_by:null},'a',[role])).toBe(false);
    expect(canEditAnalystNote({...row,parameter_config:null},'a',[role])).toBe(false);
    expect(canEditAnalystNote({...row,parameter_config:{parameter:{department_id:null,lab_section:'wet_chemistry'}}},'a',[{...role,department_id:null}])).toBe(true);
  });
});
