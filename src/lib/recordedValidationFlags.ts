/** Recorded flags are historical evidence, not the current calculation engine. */
export const FLAG_PAGE_SIZE = 50;
export const MAX_FLAG_REASON = 500;
export type FlagResolution = { resolved:boolean|null; reason:string|null; resolved_by:string|null; resolved_at:string|null; resolved_by_name:string|null; resolved_result_updated_at:string|null };
export type RecordedFlag = FlagResolution & { id:string; actor_id:string; organization_id:string; project_id:string; project_code:string; sample_name:string; parameter_name:string; result_id:string; result_updated_at:string; code:string; message:string; severity:string; created_at:string; can_acknowledge:boolean };
export function flagReason(value:string):string|null {
  const reason=value.trim(); return reason && Array.from(reason).length<=MAX_FLAG_REASON ? reason : null;
}
export function flagResolutionLabel(flag:FlagResolution, currentRevision:string):string {
  if(flag.resolved!==true) return 'Open recorded flag';
  if(!flag.resolved_by || !flag.resolved_at || !flag.resolved_by_name || !flag.resolved_result_updated_at || !flag.reason?.trim()) return 'Legacy resolution — incomplete evidence';
  return flag.resolved_result_updated_at===currentRevision ? 'Acknowledged at this result revision' : 'Acknowledged at an earlier result revision';
}
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
export function prepareFlagPage(rows:RecordedFlag[]|null,actor:string,lab:string,after:string|null) {
  if(!Array.isArray(rows)||rows.length>FLAG_PAGE_SIZE+1)throw new Error('Recorded flags unavailable');
  let previous=after;
  for(const row of rows){
    if(!row||!uuid.test(row.id)||row.actor_id!==actor||row.organization_id!==lab||
      !uuid.test(row.project_id)||!uuid.test(row.result_id)||
      typeof row.result_updated_at!=='string'||!row.result_updated_at||
      typeof row.can_acknowledge!=='boolean'||(previous!==null&&row.id<=previous)||
      (row.can_acknowledge&&(row.resolved===true||row.reason!==null||row.resolved_by!==null||row.resolved_at!==null||row.resolved_by_name!==null||row.resolved_result_updated_at!==null)))throw new Error('Recorded flags unavailable');
    previous=row.id;
  }
  const visible=rows.slice(0,FLAG_PAGE_SIZE);
  return {rows:visible,next:rows.length>FLAG_PAGE_SIZE?visible[visible.length-1].id:null};
}
