import { useRef, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import type { Sample } from '@/hooks/useSamples';
import { Button } from '@/components/ui/button';
import { Textarea } from '@/components/ui/textarea';

type Action = 'request' | 'supervisor' | 'finalize' | 'withdraw';
type Authorization = { action: string; actor_id: string; actor_name: string|null; reason: string; recorded_at: string; config_count: number };
type Request = { id: string; reason: string; requested_by: string; requested_by_name: string|null; requested_at: string; requires_supervision: boolean; authorizations: Authorization[] };
type Cancellation = { sample_id: string; organization_id: string; sample_status: string; started: boolean; evidence_token: string; request_id: string|null; request_reason: string|null; blocked_by_qc: boolean; stale: boolean; history: Request[]; required_config_count: number; eligible_config_count: number; can_request: boolean; can_withdraw: boolean; can_supervise: boolean; can_finalize: boolean };
type Confirmation = { action: Action; actor: string; lab: string; sample: string; token: string; request: string|null };

function isCancellation(value: unknown, lab: string, sample: string): value is Cancellation {
 if (!value || typeof value !== 'object') return false;
 const s=value as Partial<Cancellation>;
 return s.organization_id===lab && s.sample_id===sample && typeof s.sample_status==='string' && typeof s.evidence_token==='string'
  && (s.request_id===null||typeof s.request_id==='string') && Array.isArray(s.history)
  && [s.started,s.blocked_by_qc,s.stale,s.can_request,s.can_withdraw,s.can_supervise,s.can_finalize].every(v=>typeof v==='boolean');
}
function permitted(s: Cancellation, action: Action) {
 return action==='request'?s.can_request:action==='supervisor'?s.can_supervise:action==='finalize'?s.can_finalize:s.can_withdraw;
}
const labels: Record<Action,string>={request:'Request cancellation',supervisor:'Authorize assigned scope',finalize:'Finalize cancellation',withdraw:'Withdraw request'};

export function SampleCancellation({sample}: {sample: Sample}) {
 const {user,profile,roles,loading}=useAuth();
 const actor=user?.id, lab=!loading && profile?.id===actor && !profile?.deactivated_at ? profile?.organization_id : null;
 const allowed=!!actor&&!!lab&&roles.some(r=>['admin','lab_supervisor','qa_officer'].includes(r.role));
 const client=useQueryClient();
 const [confirmation,setConfirmation]=useState<Confirmation|null>(null);
 const [reason,setReason]=useState('');
 const [message,setMessage]=useState('');
 const [pending,setPending]=useState(false);
 const inFlight=useRef(false);
 const key=['sample-cancellation',actor,lab,sample.id];
 const q=useQuery({queryKey:key,enabled:allowed,queryFn:async()=>{
  if(!actor||!lab) throw new Error('Laboratory access required');
  const {data,error}=await supabase.rpc('get_sample_cancellation_for_actor',{_expected_actor:actor,_expected_lab:lab,_sample_id:sample.id});
  if(error||!isCancellation(data,lab,sample.id)) throw new Error('Cancellation state unavailable');
  return data;
 }});
 const data=q.data;
 const current=allowed && !!confirmation && !!data && !q.isError && !q.isFetching
  && confirmation.actor===actor && confirmation.lab===lab && confirmation.sample===sample.id
  && confirmation.token===data.evidence_token && confirmation.request===data.request_id && permitted(data,confirmation.action);
 function begin(action:Action) {
  if(!actor||!lab||!data||q.isFetching||q.isError||!permitted(data,action)) return;
  setConfirmation({action,actor,lab,sample:sample.id,token:data.evidence_token,request:data.request_id});setReason('');setMessage('');
 }
 async function apply() {
  if(!current||!confirmation||!reason.trim()||reason.trim().length>2000||inFlight.current) return;
  inFlight.current=true;setPending(true);setMessage('');
  try {
   const {data:receipt,error}=await supabase.rpc('apply_sample_cancellation_for_actor',{
    _expected_actor:confirmation.actor,_expected_lab:confirmation.lab,_sample_id:confirmation.sample,
    _expected_request:confirmation.request,_expected_token:confirmation.token,_action:confirmation.action,_reason:reason.trim()
   });
   if(error||typeof receipt!=='string') throw new Error('Change not confirmed');
   setMessage('Action recorded. Check the updated status and authorization history.');
  } catch {
   setMessage('Action refused or unconfirmed. Refresh the authorization history before retrying; do not replay the previous request.');
  } finally {
   setConfirmation(null);setReason('');
   try {await Promise.all(['sample-cancellation','sample-custody','samples','sample','results','sample-progress','project-samples-progress','projects','project-report','releasable-projects','review-queue','dashboard-exact-counts','lab-work-order','all-validations','duplicate-qc'].map(k=>client.invalidateQueries({queryKey:[k]})));}
   finally {inFlight.current=false;setPending(false);}
  }
 }
 if(!allowed) return null;
 return <section aria-label="Sample cancellation" className="space-y-2 border-t pt-3">
  <h3 className="font-medium">Sample cancellation</h3>
  {q.isLoading?<p className="text-sm">Loading cancellation history…</p>:q.isError||!data?<p role="alert" className="text-sm">Cancellation information unavailable or outside your assigned scope.</p>:<>
   <p className="text-sm">{data.sample_status==='cancelled'?'Cancelled. Analytical evidence is retained; the sample is excluded from active work and release.':data.sample_status==='released'?'Released samples cannot be cancelled. Use the controlled amendment route.':data.started?'Work has commenced. Cancellation requires assigned supervisor coverage and independent QA authorization.':'No analytical work recorded. An authorized administrator may cancel with a reason.'}</p>
   {data.blocked_by_qc&&<p role="alert" className="text-sm">Resolve linked active QC samples before cancelling this parent.</p>}
   {data.stale&&<p role="alert" className="text-sm">The sample evidence changed after the request. Previous approvals cannot authorize cancellation of the changed record.</p>}
   {data.request_reason&&<p className="text-sm">Latest request: {data.request_reason}</p>}
   {message&&<p role="status" className="text-sm">{message}</p>}
   {!confirmation&&<div className="flex flex-wrap gap-2">{(Object.keys(labels) as Action[]).filter(a=>permitted(data,a)).map(a=><Button key={a} variant="outline" disabled={pending||q.isFetching} onClick={()=>begin(a)}>{labels[a]}</Button>)}</div>}
   {confirmation&&<div className="space-y-2 border rounded p-2">
    <p className="text-sm">{labels[confirmation.action]} for {sample.sample_id}. No sample or result will be deleted.</p>
    {!current&&<p role="alert" className="text-sm">The request, evidence or your access changed. Cancel and refresh before continuing.</p>}
    <label className="block text-sm">Reason (required)<Textarea value={reason} maxLength={2000} onChange={e=>setReason(e.target.value)} disabled={!current||pending}/></label>
    <div className="flex gap-2"><Button variant="outline" disabled={pending} onClick={()=>setConfirmation(null)}>Back</Button><Button disabled={!current||!reason.trim()||pending} onClick={()=>void apply()}>Confirm action</Button></div>
   </div>}
   {!!data.history.length&&<details><summary className="cursor-pointer text-sm">Cancellation history ({data.history.length})</summary>
    <ol className="space-y-2 text-xs">{data.history.map(h=><li className="border-b py-2" key={h.id}><div>{h.reason} · requested by {h.requested_by_name??h.requested_by} · {h.requested_at}</div>
     <div>{h.requires_supervision?'Supervisor and QA required':'Unstarted sample'}</div>
     {h.authorizations.map((a,i)=><div key={i}>{a.action} · {a.actor_name??a.actor_id} · {a.recorded_at} · {a.reason}{a.config_count>0?' · '+a.config_count+' test configurations':''}</div>)}
    </li>)}</ol></details>}
  </>}
 </section>;
}
