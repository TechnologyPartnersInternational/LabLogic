type NoteResult={status:string;is_calculated:boolean;entered_by:string|null;parameter_config?:{parameter?:{department_id?:string|null;lab_section?:string|null}|null}|null};
type NoteRole={role:string;department_id:string|null;lab_section:string|null};
const analystRoles=['wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst'];
/** UI gate only. The revision-bound database save remains authoritative. */
export function canEditAnalystNote(result:NoteResult|undefined,actor:string|undefined,roles:readonly NoteRole[]):boolean{
  if(!actor||!result||result.status!=='draft'||result.is_calculated||result.entered_by!==actor)return false;
  const p=result.parameter_config?.parameter;
  if(!p)return false;
  return roles.some(r=>analystRoles.includes(r.role)&&(p.department_id
    ?r.department_id===p.department_id
    :r.department_id===null&&!!p.lab_section&&(r.lab_section===p.lab_section||(!r.lab_section&&r.role===p.lab_section+'_analyst'))));
}
