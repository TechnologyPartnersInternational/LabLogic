import { useLayoutEffect, useRef, useState } from 'react';
import { Button } from '@/components/ui/button';
import { supabase } from '@/integrations/supabase/client';

type CandidateState={stage:'draft'|'stale'|'pending_review'|'reviewed'|'returned_to_analyst'|'approved';event_no:number;token:string;last_reason:string|null};
type WorkRow={request_id:string;result_id:string;source_version:number;source_pdf_sha256:string;sample:string;parameter:string;source_value:string;unit:string|null;request_reason:string;revision:number;candidate_value:string|null;candidate_reason:string|null;state:CandidateState|null};
type Work={actor_id:string;organization_id:string;project_id:string;department_id:string;rows:WorkRow[]};
const uuid=(v:unknown):v is string=>typeof v==='string'&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(v);
function parse(v:unknown,actor:string,lab:string,project:string,dept:string):Work{
 const w=v as Work;
 if(!w||w.actor_id!==actor||w.organization_id!==lab||w.project_id!==project||w.department_id!==dept||!Array.isArray(w.rows)||
 !w.rows.every(r=>r&&uuid(r.request_id)&&uuid(r.result_id)&&Number.isInteger(r.source_version)&&r.source_version>=1&&r.source_version<=999&&
 typeof r.source_pdf_sha256==='string'&&/^[a-f0-9]{64}$/.test(r.source_pdf_sha256)&&typeof r.sample==='string'&&typeof r.parameter==='string'&&
 typeof r.source_value==='string'&&(r.unit===null||typeof r.unit==='string')&&typeof r.request_reason==='string'&&Number.isInteger(r.revision)&&r.revision>=0&&r.revision<=10000&&
 (r.candidate_value===null||typeof r.candidate_value==='string')&&(r.candidate_reason===null||typeof r.candidate_reason==='string')&&(r.state===null||(!!r.state&&['draft','stale','pending_review','reviewed','returned_to_analyst','approved'].includes(r.state.stage)&&Number.isInteger(r.state.event_no)&&r.state.event_no>=0&&/^[a-f0-9]{64}$/.test(r.state.token)&&(r.state.last_reason===null||typeof r.state.last_reason==='string'))))||
 new Set(w.rows.map(r=>r.request_id+':'+r.result_id)).size!==w.rows.length)throw Error('Invalid correction work register');
 return w;
}

export function AnalyticalAmendmentWork({actor,lab,projectId,departmentId}:{actor:string;lab:string;projectId:string;departmentId:string}){
 const [work,setWork]=useState<Work|null>(null),[selection,setSelection]=useState(''),[value,setValue]=useState(''),[reason,setReason]=useState('');
 const [busy,setBusy]=useState(false),[confirmed,setConfirmed]=useState(false),[message,setMessage]=useState('');
 const active=useRef(false),running=useRef(false);
 useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 const identity={_expected_actor:actor,_expected_lab:lab,_project_id:projectId,_department_id:departmentId};
 const selected=work?.rows.find(r=>r.request_id+':'+r.result_id===selection);
 const editable=!selected?.state||['draft','stale','returned_to_analyst'].includes(selected.state.stage);
 const submittable=!!selected?.state&&['draft','stale'].includes(selected.state.stage)&&selected.revision>0;
 async function verify(){
  if(!active.current)throw Error('Session ended');
  const a=await supabase.auth.getUser();
  if(a.error||a.data.user?.id!==actor||!active.current)throw Error('Session changed');
  const p=await supabase.from('profiles').select('organization_id,deactivated_at').eq('id',actor).single();
  if(p.error||p.data?.organization_id!==lab||p.data?.deactivated_at||!active.current)throw Error('Laboratory changed');
 }
 async function read(){
  const {data,error}=await supabase.rpc('get_analytical_amendment_work_for_actor',identity);
  if(error||!active.current)throw Error('Work unavailable');
  const next=parse(data,actor,lab,projectId,departmentId);
  await verify();setWork(next);setSelection('');setValue('');setReason('');setConfirmed(false);return next;
 }
 async function load(){
  if(running.current)return;running.current=true;setBusy(true);setMessage('');setWork(null);
  try{await verify();await read();}
  catch{if(active.current)setMessage('Correction work unavailable. Check your assignment and refresh.');}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 async function save(){
  if(!selected||!editable||!value.trim()||!reason.trim()||!confirmed||running.current)return;
  const row=selected,proposed=value.trim(),why=reason.trim();
  running.current=true;setBusy(true);setMessage('');
  try{
   await verify();
   const {data,error}=await supabase.rpc('record_analytical_amendment_candidate_for_actor',{...identity,
    _request_id:row.request_id,_result_id:row.result_id,_source_version:row.source_version,_source_pdf_sha256:row.source_pdf_sha256,
    _expected_revision:row.revision,_value:proposed,_reason:why});
   if(error||data!==row.revision+1)throw Error('Candidate not confirmed');
   const fresh=await read();
   if(!fresh.rows.some(r=>r.request_id===row.request_id&&r.result_id===row.result_id&&r.revision===data))throw Error('Candidate not recovered');
   if(active.current)setMessage('Correction candidate recorded. The released result and certificate have not changed.');
  }catch{if(active.current){setWork(null);setConfirmed(false);setMessage('Correction candidate not confirmed. Reload current work before retrying.');}}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 async function submit(){
  if(!selected?.state||!submittable||!reason.trim()||!confirmed||running.current)return;
  const row=selected, state=selected.state,why=reason.trim();
  running.current=true;setBusy(true);setMessage('');
  try{
   await verify();
   const {data,error}=await supabase.rpc('transition_analytical_amendment_for_actor',{_expected_actor:actor,_expected_lab:lab,_project_id:projectId,
    _request_id:row.request_id,_result_id:row.result_id,_revision:row.revision,_event_no:state.event_no,_token:state.token,_action:'submitted',_reason:why});
   if(error||data!==state.event_no+1)throw Error('Submission not confirmed');
   const fresh=await read();
   if(!fresh.rows.some(r=>r.result_id===row.result_id&&r.revision===row.revision&&r.state?.event_no===data&&r.state.stage==='pending_review'))throw Error('Submission changed');
   if(active.current)setMessage('Correction submitted for independent review. The original remains unchanged.');
  }catch{if(active.current){setWork(null);setConfirmed(false);setMessage('Submission not confirmed. Reload before retrying.');}}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 return <section className="lab-section-card p-4 space-y-3" aria-label="Issued-result correction work">
  <h3 className="font-semibold">Issued-result correction work</h3>
  <p className="text-sm text-muted-foreground">Record revised measured values only for correction requests assigned to you. This is a candidate, not a new approval or an amended certificate.</p>
  <Button variant="outline" disabled={busy} onClick={()=>void load()}>Load assigned correction work</Button>
  {work&&<fieldset disabled={busy} className="space-y-3">
   {!work.rows.length?<p className="text-sm">No current assigned measured correction requests.</p>:<>
    <label className="block text-sm">Issued result<select className="block w-full rounded border p-2" value={selection} onChange={e=>{setSelection(e.target.value);setValue('');setReason('');setConfirmed(false);}}>
     <option value="">Select issued result</option>
     {work.rows.map(r=><option key={r.request_id+':'+r.result_id} value={r.request_id+':'+r.result_id}>{r.sample} — {r.parameter} (version {r.source_version})</option>)}
    </select></label>
    {selected&&<>
     <p className="text-sm">Issued: {selected.source_value} {selected.unit??''} · Request: {selected.request_reason}</p>
     {selected.revision>0&&<p className="text-sm">Current candidate revision {selected.revision}: {selected.candidate_value} — {selected.candidate_reason}</p>}
     {selected.state&&<p className="text-sm">Workflow: {selected.state.stage.replaceAll('_',' ')}{selected.state.last_reason?' — '+selected.state.last_reason:''}</p>}
     {editable&&<>
     <label className="block text-sm">Revised measured value<input className="block w-full rounded border p-2" maxLength={256} value={value} onChange={e=>{setValue(e.target.value);setConfirmed(false);}}/></label>
     <label className="block text-sm">Correction reason or submission explanation<textarea className="block w-full rounded border p-2" maxLength={2000} value={reason} onChange={e=>{setReason(e.target.value);setConfirmed(false);}}/></label>
     <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> I confirm this is a revised measurement candidate and not a change to the original certificate.</label>
     <Button disabled={!value.trim()||!reason.trim()||!confirmed||selected.revision>=10000} onClick={()=>void save()}>Record revised value candidate</Button>
     {submittable&&<Button variant="outline" disabled={!!value.trim()||!reason.trim()||!confirmed} onClick={()=>void submit()}>Submit saved candidate for review</Button>}
     </>}
    </>}
   </>}
  </fieldset>}
  {message&&<p role="status" className="text-sm">{message}</p>}
 </section>;
}
