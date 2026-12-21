/** Compare a failed save with a fresh, authorized result read, without inferring
 * that a particular network request committed. Missing values are not matches. */
export const draftSaveFields = ['entered_value','entered_unit','canonical_value','canonical_unit','qualifier','is_below_mdl','analyst_notes','analysis_date','batch_id','instrument_id','draft_edit_reason'] as const;
export type DraftSaveField = typeof draftSaveFields[number];
type DraftValue = string | number | boolean | null;
export type DraftSavePatch = Partial<Record<DraftSaveField,DraftValue>> & {id:string;expectedUpdatedAt:string};
export type DraftSaveAttempt = {label:string;patch:DraftSavePatch};
export type StoredDraft = Partial<Record<DraftSaveField,DraftValue>> & {id:string;updated_at:string;status:string};
export function compareDraftSave(attempts:readonly DraftSaveAttempt[], stored:readonly StoredDraft[]) {
  const byId=new Map(stored.map(row=>[row.id,row]));
  return attempts.map(attempt=>{
    const current=byId.get(attempt.patch.id);
    const fields=draftSaveFields.filter(key=>attempt.patch[key]!==undefined).map(key=>({
      key,proposed:attempt.patch[key],stored:current?.[key],
    }));
    const matches=!!current&&fields.length>0&&fields.every(field=>field.stored!==undefined&&field.stored===field.proposed);
    const unchanged=!!current&&current.status==='draft'&&!!attempt.patch.expectedUpdatedAt&&current.updated_at===attempt.patch.expectedUpdatedAt;
    return {label:attempt.label,id:attempt.patch.id,fields,matches,unchanged,visible:!!current};
  });
}
