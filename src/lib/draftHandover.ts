export type DraftHandoverEvent={from_actor:string;from_name:string;to_actor:string;to_name:string;authorized_by:string;reason:string;transferred_at:string;source_revision:string};
const fields=['from_actor','from_name','to_actor','to_name','authorized_by','reason','transferred_at','source_revision'] as const;
export function readDraftHandoverHistory(value:unknown):DraftHandoverEvent[]|null{
  if(value===undefined)return [];
  if(!Array.isArray(value)||!value.every(v=>v&&typeof v==='object'&&fields.every(k=>typeof (v as Record<string,unknown>)[k]==='string'&&!!String((v as Record<string,unknown>)[k]).trim())))return null;
  return value as DraftHandoverEvent[];
}
export function priorAnalyticalOwner(value:unknown,actor:string):boolean{
  const history=readDraftHandoverHistory(value);return !history||history.some(v=>v.from_actor===actor);
}
export function validHandoverReason(value:string){const reason=value.trim();return reason&&Array.from(reason).length<=2000?reason:null;}
