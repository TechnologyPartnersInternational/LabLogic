type Measurement = {
 entered_value?: string|null; entered_unit?: string|null; canonical_value?: number|null;
 canonical_unit?: string|null; qualifier?: string|null; is_below_mdl?: boolean|null;
 draft_edit_number?: number;
};
const measurementFields=['entered_value','entered_unit','canonical_value','canonical_unit','qualifier','is_below_mdl'] as const;
/** Identical to the ordinary measured-draft database guard, on a normalized patch. */
export function requiresSavedDraftReason(previous:Measurement,patch:Measurement):boolean {
 const prior=!!previous.entered_value?.trim()||previous.canonical_value!=null||(previous.draft_edit_number??0)>0;
 return prior&&measurementFields.some(field=>patch[field]!==undefined&&(previous[field]??null)!==patch[field]);
}
export function validSavedDraftReason(reason:string):boolean {
 return reason.trim().length>0&&reason.trim().length<=2000;
}
