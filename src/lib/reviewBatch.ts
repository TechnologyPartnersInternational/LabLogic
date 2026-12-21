import {priorAnalyticalOwner} from './draftHandover';
import type { ReviewEvidence } from './reviewEvidence';
type Role = {role:string;department_id:string|null;lab_section:string|null};
export type ReviewRow = {id:string;sample_id:string;status:string;entered_value:string|null;entered_by:string|null;reviewed_by:string|null;draft_handover_history?:unknown;updated_at:string;parameter_config:{id:string;parameter:{department_id:string|null;lab_section:string}}};
export function canSelectReview(row:ReviewRow, stage:'pending_review'|'reviewed', actor:string|undefined, roles:readonly Role[]) {
  if (!actor || !row.entered_by || actor===row.entered_by || priorAnalyticalOwner(row.draft_handover_history,actor) || row.status!==stage || !row.entered_value?.trim()) return false;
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

// Bound mounted matrix cells while retaining all fetched rows for completeness,
// selection and atomic decisions. Columns remain stable across sample pages.
export function reviewGridPage<T>(samples:readonly T[], columnCount:number, requestedPage:number) {
  const pageSize=Math.max(1,Math.min(20,Math.floor(400/Math.max(1,columnCount))));
  const pageCount=Math.max(1,Math.ceil(samples.length/pageSize));
  const page=Math.min(Math.max(0,requestedPage),pageCount-1);
  const start=page*pageSize;
  return {page,pageCount,start,end:Math.min(start+pageSize,samples.length),rows:samples.slice(start,start+pageSize)};
}

// A review confirmation represents the exact visible project state, not merely
// a count that could stay unchanged after another analyst edits a result.
export function approvalSnapshot(
  samples:readonly {id:string;status:string;matrix:string}[],
  rows:readonly (ReviewRow & {evidence?:ReviewEvidence})[],
  selected:ReadonlyMap<string,string>,
  stage:'pending_review'|'reviewed',
) {
  const ids=new Set(samples.map(s=>s.id));
  const chosen=selectedVersions(rows,selected);
  if(ids.size!==samples.length || new Set(rows.map(r=>r.id)).size!==rows.length ||
    rows.some(r=>!ids.has(r.sample_id)) || !chosen?.length) {
    throw new Error('Incomplete approval snapshot');
  }
  const evidence=chosen.map(r=>{
    if(!r.evidence || r.evidence.result_id!==r.id || r.evidence.result_updated_at!==r.updated_at) {
      throw new Error('Selected review evidence unavailable');
    }
    return r.evidence;
  });
  return {
    ...reviewCompleteness(samples,rows,stage),
    count:selected.size,
    serverSnapshot:{
      samples:samples.map(s=>({id:s.id,status:s.status,matrix:s.matrix})),
      results:rows.map(r=>({id:r.id,sample_id:r.sample_id,updated_at:r.updated_at,status:r.status,
        entered_value:r.entered_value,entered_by:r.entered_by,reviewed_by:r.reviewed_by,
        parameter_config_id:r.parameter_config.id})),
      evidence,
    },
    fingerprint:JSON.stringify([
      stage,
      [...samples].sort((a,b)=>a.id.localeCompare(b.id)).map(s=>[s.id,s.status,s.matrix]),
      [...rows].sort((a,b)=>a.id.localeCompare(b.id)).map(r=>[
        r.id,r.sample_id,r.updated_at,r.status,r.entered_value,r.entered_by,r.reviewed_by,
        r.parameter_config.id,r.parameter_config.parameter.department_id,r.parameter_config.parameter.lab_section,
        selected.has(r.id)?r.evidence:null,
      ]),
      [...selected].sort(([a],[b])=>a.localeCompare(b)),
    ]),
  };
}
