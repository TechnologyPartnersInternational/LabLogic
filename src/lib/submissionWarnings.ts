export type DraftWarning = { id:string; code:string; message:string };
export type DraftWarningMap = Record<string,DraftWarning[]>;
export type WarningExplanation = { reason:string; flagIds:string[]; advisories:string[]; sourceRevision:string };
export type ExplainedSubmissionItem = {id:string;expectedUpdatedAt:string;warningExplanation?:WarningExplanation};
export type SubmissionWarningEvidence = {reason:string;flags:DraftWarning[];advisories:string[];actorId:string;sourceRevision:string;recordedAt:string};
const obj=(v:unknown):v is Record<string,unknown>=>!!v&&typeof v==='object'&&!Array.isArray(v);
const flags=(v:unknown):v is DraftWarning[]=>Array.isArray(v)&&v.every(f=>obj(f)&&typeof f.id==='string'&&typeof f.code==='string'&&typeof f.message==='string')&&new Set(v.map(f=>f.id)).size===v.length;
export function parseDraftWarningMap(value:unknown,ids:string[]):DraftWarningMap {
  if(!obj(value)||Object.keys(value).length!==ids.length||ids.some(id=>!Object.prototype.hasOwnProperty.call(value,id)||!flags(value[id])))throw new Error('Draft warnings unavailable');
  return Object.fromEntries(ids.map(id=>[id,value[id] as DraftWarning[]]));
}
export function warningReason(value:string):string|null {
  const reason=value.trim();return reason&&Array.from(reason).length<=2000?reason:null;
}
export function readSubmissionWarningEvidence(value:unknown):SubmissionWarningEvidence|null {
  if(!obj(value)||typeof value.reason!=='string'||!warningReason(value.reason)||!flags(value.flags)||
    !Array.isArray(value.advisories)||!value.advisories.every(v=>typeof v==='string')||
    typeof value.actorId!=='string'||typeof value.sourceRevision!=='string'||typeof value.recordedAt!=='string')return null;
  return {reason:value.reason,flags:value.flags,advisories:value.advisories as string[],actorId:value.actorId,sourceRevision:value.sourceRevision,recordedAt:value.recordedAt};
}
