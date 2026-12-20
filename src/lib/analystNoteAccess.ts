type DraftResult={status:string;is_calculated:boolean;entered_by:string|null;parameter_config?:{parameter?:{department_id?:string|null;lab_section?:string|null}|null}|null};
type NoteRole={role:string;department_id:string|null;lab_section:string|null};
const analystRoles=['wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst'];
function assignedMeasuredDraft(result:DraftResult|undefined,actor:string|undefined,roles:readonly NoteRole[]):boolean{
  if(!actor||!result||result.status!=='draft'||result.is_calculated)return false;
  const p=result.parameter_config?.parameter;
  if(!p)return false;
  return roles.some(r=>analystRoles.includes(r.role)&&(p.department_id
    ?r.department_id===p.department_id
    :r.department_id===null&&!!p.lab_section&&(r.lab_section===p.lab_section||(!r.lab_section&&r.role===p.lab_section+'_analyst'))));
}
/** Mirrors the server's measured-draft gate, including the right to claim an empty registration placeholder.
 *  The database remains authoritative; no transfer of another analyst's filled draft is implied.
 */
export function canEditMeasuredDraft(result:(DraftResult&{entered_value:string|null;canonical_value:number|null;draft_edit_number?:number;draft_handover_history?:unknown})|undefined,actor:string|undefined,roles:readonly NoteRole[]):boolean{
  return !!result&&assignedMeasuredDraft(result,actor,roles)&&
    (result.entered_by===actor||(!result.entered_value?.trim()&&result.canonical_value==null&&!result.draft_edit_number&&(result.draft_handover_history===undefined||(Array.isArray(result.draft_handover_history)&&!result.draft_handover_history.length))));
}
/** Comments alone cannot claim an empty placeholder from a different user. */
export function canEditAnalystNote(result:DraftResult|undefined,actor:string|undefined,roles:readonly NoteRole[]):boolean{
  return !!result&&assignedMeasuredDraft(result,actor,roles)&&result.entered_by===actor;
}
