import {useLayoutEffect,useRef,useState} from 'react';
import {Button} from '@/components/ui/button';
import {supabase} from '@/integrations/supabase/client';

type Notice={dispatch_reference:string;dispatched_at:string;recorded_by:string};
type Recipient={recipient_no:number;recipient:string;channel:'email'|'secure_portal';original_dispatch_reference:string;notice:Notice|null};
type Register={actor_id:string;organization_id:string;project_id:string;request_id:string;version:number;source_pdf_sha256:string;amended_pdf_sha256:string;issued_at:string;pending:boolean;reconciliation:{reconciliation_reference:string;recipient_count:number}|null;recipients:Recipient[]};
const validHash=(v:unknown)=>typeof v==='string'&&/^[a-f0-9]{64}$/.test(v);

export function AnalyticalAmendmentDistribution({actor,lab,projectId,requestId,version,sourceHash}:{actor:string;lab:string;projectId:string;requestId:string;version:number;sourceHash:string}){
 const [data,setData]=useState<Register|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const [reference,setReference]=useState(''),[rows,setRows]=useState(''),[none,setNone]=useState(false),[confirmed,setConfirmed]=useState(false);
 const [recipientNo,setRecipientNo]=useState<number|null>(null),[dispatchRef,setDispatchRef]=useState(''),[dispatchAt,setDispatchAt]=useState(''),[sentConfirmed,setSentConfirmed]=useState(false);
 const active=useRef(false),running=useRef(false);
 useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 const identity={_expected_actor:actor,_expected_lab:lab,_project_id:projectId,_request_id:requestId};
 async function verify(){
  if(!active.current)throw Error('Session ended');
  const {data,error}=await supabase.auth.getUser();
  if(error||data.user?.id!==actor||!active.current)throw Error('Session changed');
  const p=await supabase.from('profiles').select('organization_id,deactivated_at').eq('id',actor).single();
  if(p.error||p.data?.organization_id!==lab||p.data?.deactivated_at||!active.current)throw Error('Laboratory changed');
 }
 async function read(){
  const result=await supabase.rpc('get_analytical_amendment_distribution_for_actor',identity);
  const v=result.data as unknown as Register;
  if(result.error||!active.current||!v||v.actor_id!==actor||v.organization_id!==lab||v.project_id!==projectId||v.request_id!==requestId||
    v.version!==version||v.source_pdf_sha256!==sourceHash||!validHash(v.amended_pdf_sha256)||typeof v.pending!=='boolean'||!Number.isFinite(Date.parse(v.issued_at))||
    !Array.isArray(v.recipients)||v.recipients.length>100||!v.recipients.every(r=>r&&Number.isInteger(r.recipient_no)&&r.recipient_no>0&&typeof r.recipient==='string'&&
      (r.channel==='email'||r.channel==='secure_portal')&&typeof r.original_dispatch_reference==='string'&&
      (r.notice===null||(typeof r.notice?.dispatch_reference==='string'&&Number.isFinite(Date.parse(r.notice.dispatched_at))&&typeof r.notice.recorded_by==='string')))||
    new Set(v.recipients.map(r=>r.recipient_no)).size!==v.recipients.length||
    (v.reconciliation===null?(v.recipients.length!==0||!v.pending):(typeof v.reconciliation?.reconciliation_reference!=='string'||v.reconciliation.recipient_count!==v.recipients.length||v.pending!==v.recipients.some(r=>r.notice===null))))throw Error('Invalid dispatch register');
  await verify();setData(v);setReference('');setRows('');setNone(false);setConfirmed(false);setRecipientNo(null);setDispatchRef('');setDispatchAt('');setSentConfirmed(false);return v;
 }
 async function operate(action:()=>Promise<void>,success:string){
  if(running.current)return;
  running.current=true;setBusy(true);setMessage('');
  try{await verify();await action();if(active.current)setMessage(success);}
  catch{if(active.current){setData(null);setMessage('Action not confirmed. Reload dispatch evidence before retrying.');}}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 function parsedRows(){
  if(none)return [];
  return rows.split(/\r?\n/).filter(x=>x.trim()).map(line=>{
   const p=line.split('|').map(x=>x.trim());
   if(p.length!==3||!p[1]||!p[2]||!['email','secure_portal'].includes(p[0]))throw Error('Each row requires channel, recipient and reference');
   return {channel:p[0],recipient:p[1],reference:p[2]};
  });
 }
 async function reconcile(){
  if(!data||data.reconciliation||!reference.trim()||!confirmed||(!none&&!rows.trim()))return;
  let recipients:ReturnType<typeof parsedRows>;
  try{recipients=parsedRows();if((!none&&!recipients.length)||recipients.length>100)throw Error('Invalid set');}
  catch{setMessage('Use one valid channel | recipient | original dispatch reference per line (maximum 100).');return;}
  const hash=data.amended_pdf_sha256;
  await operate(async()=>{
   const {error,data:count}=await supabase.rpc('record_analytical_amendment_recipient_set_for_actor',{...identity,_version:version,_source_hash:sourceHash,
    _amended_hash:hash,_reference:reference.trim(),_recipients:recipients,_confirmed:true});
   if(error||count!==recipients.length)throw Error('Reconciliation unconfirmed');
   const fresh=await read();if(fresh.reconciliation?.recipient_count!==count)throw Error('Reconciliation unavailable');
  },'Prior recipient set recorded from the confirmed distribution records.');
 }
 async function recordNotice(){
  if(!data||recipientNo===null||!dispatchRef.trim()||!dispatchAt||!sentConfirmed||!data.recipients.some(r=>r.recipient_no===recipientNo&&r.notice===null))return;
  const date=new Date(dispatchAt);if(!Number.isFinite(date.getTime())){setMessage('Enter the actual dispatch date and time.');return;}
  const number=recipientNo,hash=data.amended_pdf_sha256;
  await operate(async()=>{
   const {error,data:result}=await supabase.rpc('record_analytical_amendment_notice_for_actor',{...identity,_version:version,_amended_hash:hash,
    _recipient_no:number,_dispatch_reference:dispatchRef.trim(),_dispatched_at:date.toISOString(),_confirmed:true});
   if(error||result!==number)throw Error('Notice unconfirmed');
   const fresh=await read();if(!fresh.recipients.some(r=>r.recipient_no===number&&r.notice))throw Error('Notice evidence unavailable');
  },'External dispatch evidence recorded. This is a QA attestation, not automated provider delivery confirmation.');
 }
 return <div className="space-y-2 rounded border p-2" aria-label={'Amended version '+version+' distribution'}>
  <Button variant="outline" disabled={busy} onClick={()=>void operate(async()=>{await read();},'Dispatch register loaded.')}>Load version {version} distribution evidence</Button>
  {data&&<fieldset disabled={busy} className="space-y-2">
   <p className="text-sm">{data.pending?'Prior-recipient notification evidence pending.':'All reconciled recipient dispatch evidence recorded.'}</p>
   <p className="text-xs break-all">Source PDF SHA-256: {data.source_pdf_sha256}<br/>Amended PDF SHA-256: {data.amended_pdf_sha256}</p>
   <p className="text-xs">Use your approved email or secure client portal to send the exact amended certificate. Record actual dispatch evidence below; this screen does not send messages.</p>
   {!data.reconciliation?<div className="space-y-2">
    <label className="block text-sm">Prior distribution record reference<input className="block w-full border rounded p-2" maxLength={1000} value={reference} onChange={e=>{setReference(e.target.value);setConfirmed(false);}}/></label>
    <label className="flex gap-2 text-sm"><input type="checkbox" checked={none} onChange={e=>{setNone(e.target.checked);setRows('');setConfirmed(false);}}/> Actual records confirm no prior recipients.</label>
    {!none&&<label className="block text-sm">Prior recipients (one per line: channel | recipient | original dispatch reference)<textarea className="block w-full border rounded p-2" placeholder="email | recipient@example.invalid | original email reference" value={rows} maxLength={150000} onChange={e=>{setRows(e.target.value);setConfirmed(false);}}/></label>}
    <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> I have reconciled the complete actual prior-recipient set for this issued source, not an assumed contact list.</label>
    <Button disabled={!reference.trim()||!confirmed||(!none&&!rows.trim())} onClick={()=>void reconcile()}>Record prior recipient set</Button>
   </div>:<>
    <p className="text-xs">Reconciled from: {data.reconciliation.reconciliation_reference} ({data.reconciliation.recipient_count} recipients)</p>
    {data.recipients.map(r=><div key={r.recipient_no} className="text-sm border rounded p-2">
     <p>{r.recipient} · {r.channel}</p><p className="text-xs">Original record: {r.original_dispatch_reference}</p>
     {r.notice?<p className="text-xs">Dispatch evidence: {r.notice.dispatch_reference} · {new Date(r.notice.dispatched_at).toLocaleString()}</p>:<Button variant="outline" onClick={()=>{setRecipientNo(r.recipient_no);setDispatchRef('');setDispatchAt('');setSentConfirmed(false);}}>Record notice for {r.recipient}</Button>}
    </div>)}
    {recipientNo!==null&&<div className="space-y-2">
     <label className="block text-sm">Actual dispatch reference<input className="block w-full border rounded p-2" maxLength={1000} value={dispatchRef} onChange={e=>{setDispatchRef(e.target.value);setSentConfirmed(false);}}/></label>
     <label className="block text-sm">Actual dispatch date and time (local)<input type="datetime-local" step={1} className="block w-full border rounded p-2" value={dispatchAt} onChange={e=>{setDispatchAt(e.target.value);setSentConfirmed(false);}}/></label>
     <label className="flex gap-2 text-sm"><input type="checkbox" checked={sentConfirmed} onChange={e=>setSentConfirmed(e.target.checked)}/> I confirm this prior recipient was sent the exact amended artifact by the recorded approved channel.</label>
     <Button disabled={!dispatchRef.trim()||!dispatchAt||!sentConfirmed} onClick={()=>void recordNotice()}>Record actual dispatch evidence</Button>
    </div>}
   </>}
  </fieldset>}
  {message&&<p role="status" className="text-xs">{message}</p>}
 </div>;
}
