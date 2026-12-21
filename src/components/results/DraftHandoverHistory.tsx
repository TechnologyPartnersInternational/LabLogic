import {readDraftHandoverHistory} from '@/lib/draftHandover';
export function DraftHandoverHistory({value}:{value:unknown}){
 const history=readDraftHandoverHistory(value);
 if(!history)return <p role="alert">Recorded handover history unavailable.</p>;
 if(!history.length)return null;
 return <details className="text-xs space-y-1"><summary className="cursor-pointer">Analyst handover history ({history.length})</summary>
 {history.map((event,i)=><div key={event.source_revision+':'+i} className="border rounded p-2 space-y-1 break-words">
 <p>Prior analyst: {event.from_name} ({event.from_actor})</p><p>Receiving analyst: {event.to_name} ({event.to_actor})</p>
 <p>Authorized by: {event.authorized_by}</p><p>Transferred: {event.transferred_at}</p><p>Reason: {event.reason}</p>
 </div>)}</details>;
}
