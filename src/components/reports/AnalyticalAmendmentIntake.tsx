import { useLayoutEffect, useRef, useState } from 'react';
import {AnalyticalAmendmentDistribution} from './AnalyticalAmendmentDistribution';
import { Button } from '@/components/ui/button';
import { supabase } from '@/integrations/supabase/client';

type Row={id:string;sample:string;parameter:string;value:string|null;unit:string|null;calculated:boolean};
type Request={id:string;source_version:number;source_pdf_sha256:string;reason:string;result_ids:string[];requested_at:string;requested_by:string;cancelled_at:string|null;cancellation_reason:string|null;completed_at:string|null;completed_version:number|null;ready:boolean;recipient_reconciliation_required:boolean};
type Register={actor_id:string;organization_id:string;project_id:string;version:number;pdf_sha256:string;include_calculated:boolean;results:Row[];requests:Request[]};
const uuid=(v:unknown):v is string=>typeof v==='string'&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(v);
const hash=(v:unknown)=>typeof v==='string'&&/^[a-f0-9]{64}$/.test(v);
function parse(value:unknown,actor:string,lab:string,project:string):Register{
 const v=value as Register;
 if(!v||v.actor_id!==actor||v.organization_id!==lab||v.project_id!==project||!Number.isInteger(v.version)||v.version<1||v.version>1000||
 !hash(v.pdf_sha256)||typeof v.include_calculated!=='boolean'||!Array.isArray(v.results)||!v.results.every(x=>x&&uuid(x.id)&&typeof x.sample==='string'&&typeof x.parameter==='string'&&
 (x.value===null||typeof x.value==='string')&&(x.unit===null||typeof x.unit==='string')&&typeof x.calculated==='boolean')||
 new Set(v.results.map(x=>x.id)).size!==v.results.length||
 !Array.isArray(v.requests)||!v.requests.every(x=>x&&uuid(x.id)&&Number.isInteger(x.source_version)&&hash(x.source_pdf_sha256)&&typeof x.reason==='string'&&
 Array.isArray(x.result_ids)&&x.result_ids.every(uuid)&&typeof x.requested_at==='string'&&uuid(x.requested_by)&&
 (x.cancelled_at===null||typeof x.cancelled_at==='string')&&(x.cancellation_reason===null||typeof x.cancellation_reason==='string')&&
 (x.completed_at===null||typeof x.completed_at==='string')&&(x.completed_version===null||Number.isInteger(x.completed_version))&&typeof x.ready==='boolean'&&typeof x.recipient_reconciliation_required==='boolean'))throw Error('Invalid amendment register');
 return v;
}

export function AnalyticalAmendmentIntake({actor,lab,projectId,verifiedVersion,verifiedHash}:{actor:string;lab:string;projectId:string;verifiedVersion:number;verifiedHash:string}){
 const [register,setRegister]=useState<Register|null>(null),[selected,setSelected]=useState<string[]>([]);
 const [issueReason,setIssueReason]=useState(''),[issueConfirmed,setIssueConfirmed]=useState(false);
 const [reason,setReason]=useState(''),[cancelReason,setCancelReason]=useState(''),[confirmed,setConfirmed]=useState(false),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const active=useRef(false),running=useRef(false);
 useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 const identity={_expected_actor:actor,_expected_lab:lab,_project_id:projectId};
 async function verify(){
  if(!active.current)throw Error('Session ended');
  const {data,error}=await supabase.auth.getUser();
  if(error||data.user?.id!==actor||!active.current)throw Error('Session changed');
  const p=await supabase.from('profiles').select('organization_id,deactivated_at').eq('id',actor).single();
  if(p.error||p.data?.organization_id!==lab||p.data?.deactivated_at||!active.current)throw Error('Laboratory changed');
 }
 async function read(){
  const {data,error}=await supabase.rpc('get_analytical_amendment_register_for_actor',identity);
  if(error||!active.current)throw Error('Register unavailable');
  const value=parse(data,actor,lab,projectId);
  await verify();
  setRegister(value);
  setSelected([]);setConfirmed(false);setReason('');setCancelReason('');setIssueReason('');setIssueConfirmed(false);
  return value;
 }
 async function load(){
  if(running.current)return;
  running.current=true;setBusy(true);setMessage('');setRegister(null);
  try{await verify();await read();}
  catch{if(active.current)setMessage('Correction register unavailable. Check your QA access and refresh.');}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 const open=register?.requests.find(x=>x.cancelled_at===null&&x.completed_at===null);
 const exact=register?.version===verifiedVersion&&register.pdf_sha256===verifiedHash;
 const canRequest=!!register&&!open&&exact&&verifiedVersion<1000&&selected.length>0&&selected.length<=500&&!!reason.trim()&&confirmed;
 async function request(){
  if(!canRequest||running.current||!register)return;
  const id=crypto.randomUUID(), ids=[...selected], why=reason.trim();
  running.current=true;setBusy(true);setMessage('');
  try{
   await verify();
   const {data,error}=await supabase.rpc('request_analytical_amendment_for_actor',{...identity,_request_id:id,
    _source_version:verifiedVersion,_source_pdf_sha256:verifiedHash,_result_ids:ids,_reason:why});
   if(error||data!==id)throw Error('Request unconfirmed');
   await verify();
   const fresh=await read();
   if(!fresh.requests.some(x=>x.id===id))throw Error('Request unavailable');
   if(active.current)setMessage('Correction request recorded. No analytical value or certificate has changed.');
  }catch{if(active.current){setRegister(null);setConfirmed(false);setMessage('Request not confirmed. Reload the register before creating another request.');}}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 async function cancel(){
  if(!open||!cancelReason.trim()||running.current)return;
  const id=open.id;
  running.current=true;setBusy(true);setMessage('');
  try{
   await verify();
   const {data,error}=await supabase.rpc('cancel_analytical_amendment_for_actor',{...identity,_request_id:id,_reason:cancelReason.trim()});
   if(error||data!==id)throw Error('Cancellation unconfirmed');
   await verify();await read();
   if(active.current)setMessage('Correction request cancelled. Historical reason and original issued evidence retained.');
  }catch{if(active.current){setRegister(null);setMessage('Cancellation not confirmed. Reload the register before retrying.');}}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 async function issue(){
  if(!open||!register||!exact||!open.ready||!issueReason.trim()||!issueConfirmed||running.current)return;
  const id=open.id, version=verifiedVersion+1;
  running.current=true;setBusy(true);setMessage('');
  try{
   await verify();
   const {data,error}=await supabase.functions.invoke('issue-certificate',{body:{projectId,includeCalculated:register.include_calculated,
    confirmAuthorization:true,expectedActor:actor,expectedLab:lab,analyticalAmendment:{requestId:id,sourceVersion:verifiedVersion,sourceHash:verifiedHash,reason:issueReason.trim()}}});
   if(error||data?.version!==version||data?.requestId!==id)throw Error('Issuance unconfirmed');
   await verify();const fresh=await read();
   if(fresh.version!==version||!fresh.requests.some(x=>x.id===id&&x.completed_version===version))throw Error('Stored version unavailable');
   if(active.current)setMessage('Linked amended version '+version+' issued. Retrieve the latest PDF. Recipient notification remains pending.');
  }catch{if(active.current){setRegister(null);setIssueConfirmed(false);setMessage('Issuance not confirmed. Retrieve the latest certificate before retrying.');}}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 return <section className="space-y-2 border-t pt-3" aria-label="Analytical correction request">
  <h3 className="text-sm font-medium">Post-issuance analytical correction request</h3>
  <p className="text-xs text-muted-foreground">Record an issue against the verified issued version. This does not reopen released results, approve a revised value, issue an amendment or notify recipients.</p>
  <Button variant="outline" disabled={busy} onClick={()=>void load()}>Load correction register</Button>
  {register&&<fieldset disabled={busy} className="space-y-2">
   {!exact&&<p className="text-sm">A different version is now current. Retrieve the latest certificate again before making a new request.</p>}
   {open?<div className="space-y-2">
    <p className="text-sm">Open request against version {open.source_version}: {open.reason}</p>
    <p className="text-xs">{open.result_ids.length} selected result(s). {open.ready?'Independently approved; ready for issuance.':'Awaiting controlled correction and independent approval.'}</p>
    {open.ready&&exact&&<div className="space-y-2">
     <label className="block text-sm">Amendment issue reason<textarea className="block w-full border rounded p-2" maxLength={500} value={issueReason} onChange={e=>{setIssueReason(e.target.value);setIssueConfirmed(false);}}/></label>
     <label className="flex gap-2 text-sm"><input type="checkbox" checked={issueConfirmed} onChange={e=>setIssueConfirmed(e.target.checked)}/> Authorize a new linked certificate; original evidence and PDF remain immutable.</label>
     <Button disabled={!issueReason.trim()||!issueConfirmed} onClick={()=>void issue()}>Issue analytical amendment</Button>
    </div>}
    <label className="block text-sm">Cancellation reason<textarea className="block w-full border rounded p-2" maxLength={2000} value={cancelReason} onChange={e=>setCancelReason(e.target.value)}/></label>
    <Button variant="outline" disabled={!cancelReason.trim()} onClick={()=>void cancel()}>Cancel correction request</Button>
   </div>:exact&&verifiedVersion<1000&&<>
    <div className="max-h-48 overflow-auto space-y-1 border rounded p-2">
    {register.results.map(r=><label key={r.id} className="flex gap-2 text-sm"><input type="checkbox" checked={selected.includes(r.id)} disabled={!selected.includes(r.id)&&selected.length>=500}
      onChange={e=>{setSelected(ids=>e.target.checked?[...ids,r.id]:ids.filter(i=>i!==r.id));setConfirmed(false);}}/>
      <span>{r.sample} — {r.parameter}: {r.value??'—'} {r.unit??''}{r.calculated?' (calculated)':''}</span></label>)}
    </div>
    <label className="block text-sm">Analytical correction reason<textarea className="block w-full border rounded p-2" maxLength={2000} value={reason} onChange={e=>{setReason(e.target.value);setConfirmed(false);}}/></label>
    <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> I confirm the selected issued results require investigation. The original certificate must remain immutable.</label>
    <Button disabled={!canRequest} onClick={()=>void request()}>Record correction request</Button>
   </>}
   {register.requests.map(x=>x.completed_version!==null&&<div key={x.id} className="space-y-2"><p className="text-sm">Correction issued as version {x.completed_version}. {x.recipient_reconciliation_required?'Prior recipient reconciliation and notification pending.':''}</p>
    <AnalyticalAmendmentDistribution actor={actor} lab={lab} projectId={projectId} requestId={x.id} version={x.completed_version} sourceHash={x.source_pdf_sha256}/></div>)}
   {register.requests.filter(x=>x.cancelled_at!==null).length>0&&<details className="text-sm"><summary>Cancelled correction requests</summary>{register.requests.filter(x=>x.cancelled_at!==null).map(x=><p key={x.id} className="text-xs">Version {x.source_version}: {x.reason} — Cancelled: {x.cancellation_reason}</p>)}</details>}
  </fieldset>}
  {message&&<p role="status" className="text-sm">{message}</p>}
 </section>;
}
