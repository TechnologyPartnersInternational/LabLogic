type Role = {role:string;department_id:string|null;lab_section:string|null};
export type ReviewRow = {id:string;sample_id:string;status:string;entered_value:string|null;entered_by:string|null;reviewed_by:string|null;updated_at:string;parameter_config:{id:string;parameter:{department_id:string|null;lab_section:string}}};
export function canSelectReview(row:ReviewRow, stage:'pending_review'|'reviewed', actor:string|undefined, roles:readonly Role[]) {
  if (!actor || !row.entered_by || actor===row.entered_by || row.status!==stage || !row.entered_value?.trim()) return false;
  const parameter=row.parameter_config?.parameter;
  if (!parameter) return false;
  if (stage==='reviewed') return !!row.reviewed_by && row.reviewed_by!==actor && row.reviewed_by!==row.entered_by && roles.some(r=>r.role==='qa_officer');
  return roles.some(r=>r.role==='lab_supervisor' && (parameter.department_id ? r.department_id===parameter.department_id : r.department_id===null && r.lab_section===parameter.lab_section));
}
export function reviewCompleteness(samples:readonly {id:string}[], rows:readonly ReviewRow[], stage:'pending_review'|'reviewed') {
  const counts=new Map(samples.map(s=>[s.id,{total:0,ready:0}]));
  for(const row of rows) {
    const c=counts.get(row.sample_id);
    if(!c) throw new Error('Unexpected review sample');
    c.total++;
    if((stage==='pending_review'?['pending_review','reviewed','approved']:['reviewed','approved']).includes(row.status) && row.entered_value?.trim()) c.ready++;
  }
  const complete=[...counts.values()].filter(c=>c.total>0&&c.total===c.ready).length;
  return {complete,incomplete:samples.length-complete};
}
export function selectedVersions<T extends {id:string;updated_at:string}>(rows:readonly T[], selected:ReadonlyMap<string,string>) {
  const chosen=rows.filter(r=>selected.has(r.id));
  if(chosen.length!==selected.size || chosen.some(r=>selected.get(r.id)!==r.updated_at)) return null;
  return chosen;
}
