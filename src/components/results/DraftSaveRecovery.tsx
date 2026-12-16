import {useRef,useState} from 'react';
import {Button} from '@/components/ui/button';
import {compareDraftSave,type DraftSaveAttempt,type StoredDraft} from '@/lib/draftSaveRecovery';

const display=(value:unknown)=>value===undefined?'Unavailable':value===null?'Blank':String(value);

/** Re-read the actual scoped result rows; never automatically retry an uncertain write. */
export function DraftSaveRecovery({attempts,refresh,onResume}:{
  attempts:readonly DraftSaveAttempt[];
  refresh:()=>Promise<readonly StoredDraft[]>;
  onResume:()=>void;
}){
  const [rows,setRows]=useState<ReturnType<typeof compareDraftSave>|null>(null);
  const [busy,setBusy]=useState(false);
  const [failed,setFailed]=useState(false);
  const [page,setPage]=useState(0);
  const lock=useRef(false);
  async function check(){
    if(lock.current)return;
    lock.current=true;setBusy(true);setRows(null);setFailed(false);setPage(0);
    try{setRows(compareDraftSave(attempts,await refresh()));}
    catch{setFailed(true);}
    finally{lock.current=false;setBusy(false);}
  }
  const unchanged=!!rows&&rows.length>0&&rows.every(row=>row.unchanged);
  const pages=Math.max(1,Math.ceil((rows?.length??0)/50));
  return <section role="alert" className="border border-warning rounded-md p-3 space-y-3 text-sm">
    <h3 className="font-semibold">Save outcome not confirmed</h3>
    <p>The batch may have committed in full or not at all. Review fresh stored values before making another save. Matching values alone do not prove which request wrote them.</p>
    <Button type="button" variant="outline" disabled={busy} onClick={()=>void check()}>{busy?'Checking stored values…':'Check stored values'}</Button>
    {failed&&<p>Stored values could not be verified. No retry is enabled. Check your connection and try the read again.</p>}
    {rows&&<>
      <p>{rows.filter(row=>row.matches).length} of {rows.length} rows currently match the proposed fields. {rows.filter(row=>!row.visible).length} rows are unavailable.</p>
      <div className="overflow-auto max-h-80"><table aria-label="Save outcome comparison" className="w-full text-left">
        <thead><tr>{['Result','Field','Proposed','Fresh stored value','Revision'].map(label=><th key={label} scope="col" className="p-2">{label}</th>)}</tr></thead>
        <tbody>{rows.slice(page*50,(page+1)*50).flatMap(row=>row.fields.map(field=><tr key={row.id+':'+field.key} className="border-t">
          <td className="p-2">{row.label}</td><td className="p-2">{field.key.replaceAll('_',' ')}</td>
          <td className="p-2 whitespace-pre-wrap break-words">{display(field.proposed)}</td>
          <td className="p-2 whitespace-pre-wrap break-words">{display(field.stored)}</td>
          <td className="p-2">{row.unchanged?'Unchanged':row.visible?'Changed or locked':'Unavailable'}</td>
        </tr>))}</tbody>
      </table></div>
      {pages>1&&<div className="flex items-center gap-2">
        <Button type="button" variant="outline" disabled={page===0} onClick={()=>setPage(p=>p-1)}>Previous comparison page</Button>
        <span>Page {page+1} of {pages}</span>
        <Button type="button" variant="outline" disabled={page+1>=pages} onClick={()=>setPage(p=>p+1)}>Next comparison page</Button>
      </div>}
      {unchanged?<><p>All original draft revisions are still current at the time of this read. You may resume editing; any later save still checks those revisions.</p>
        <Button type="button" onClick={onResume}>Resume editing</Button></>:<p>At least one revision changed, is locked, or is unavailable. Do not re-submit this batch. Retain any needed proposed values, discard the old edits or close the import, and prepare a new batch from current records.</p>}
    </>}
  </section>;
}
