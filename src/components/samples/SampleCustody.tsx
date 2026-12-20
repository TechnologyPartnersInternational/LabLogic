import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import type { Sample } from '@/hooks/useSamples';
import type { Json } from '@/integrations/supabase/types';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';

type Policy = { id: string; version: number; retention_days: number; retention_anchor: 'collection'|'release'; reason: string; recorded_by: string; recorded_by_name: string|null; recorded_at: string };
type Event = { id: string; sequence: number; event_kind: 'stored'|'disposed'; storage_location: string; container: string; storage_conditions: string; preservation: string; remaining_quantity: number|null; quantity_unit: string|null; retain_through: string|null; reason: string; recorded_by: string; recorded_by_name: string|null; recorded_at: string; policy_id: string|null; disposal_method: string|null };
type Custody = { organization_id: string; sample_id: string; policy: Policy|null; policies: Policy[]; events: Event[]; retain_through: string|null; can_dispose: boolean };
type Form = { kind: 'stored'|'disposed'|'policy'; policyId: string|null; eventId: string|null; actor: string; lab: string; sampleId: string; values: Record<string,string> };

const labels: Record<string,string> = { storage_location:'Storage location', container:'Container', storage_conditions:'Storage conditions', preservation:'Preservation', remaining_quantity:'Remaining quantity (if applicable)', quantity_unit:'Quantity unit', retain_through:'Additional retain-through date', disposal_method:'Disposal method', reason:'Reason / custody note', retention_days:'Retention days' };

function isCustody(v: unknown, lab: string, sampleId: string): v is Custody {
 if (!v || typeof v!=='object') return false;
 const c=v as Partial<Custody>;
 return c.organization_id===lab && c.sample_id===sampleId && Array.isArray(c.events) && Array.isArray(c.policies) && typeof c.can_dispose==='boolean'
  && (c.policy===null || (!!c.policy && typeof c.policy.id==='string'));
}
export function SampleCustody({sample}: {sample: Sample}) {
 const {user,profile,roles,loading}=useAuth();
 const actor=user?.id, lab=!loading && profile?.id===actor && !profile?.deactivated_at ? profile?.organization_id : null;
 const admin=roles.some(r=>r.role==='admin'), allowed=!!actor && !!lab && (admin||roles.some(r=>r.role==='qa_officer'));
 const client=useQueryClient();
 const [form,setForm]=useState<Form|null>(null);
 const [pending,setPending]=useState(false);
 const [message,setMessage]=useState('');
 const key=['sample-custody',actor,lab,sample.id];
 const {data,isLoading,isError}=useQuery({queryKey:key,enabled:allowed,queryFn:async()=>{
  if(!actor||!lab) throw new Error('Custody access required');
  const {data,error}=await supabase.rpc('get_sample_custody_for_actor',{_expected_actor:actor,_expected_lab:lab,_sample_id:sample.id});
  if(error||!isCustody(data,lab,sample.id)) throw new Error('Custody unavailable');
  return data;
 }});
 const latest=data?.events[0], policy=data?.policy;
 const current=allowed && admin && !!data && !!form && form.actor===actor && form.lab===lab && form.sampleId===sample.id
  && form.policyId===(policy?.id??null) && form.eventId===(latest?.id??null);
 function open(kind: Form['kind']) {
  if(!actor||!lab||!admin||!data) return;
  const values: Record<string,string>=kind==='policy'?{retention_days:policy?String(policy.retention_days):'',retention_anchor:policy?.retention_anchor??'release',reason:''}
    :kind==='disposed'?{disposal_method:'',reason:''}:{storage_location:latest?.storage_location??'',container:latest?.container??sample.container_type?.join(', ')??'',storage_conditions:latest?.storage_conditions??'',preservation:latest?.preservation??sample.preservation_type??'',remaining_quantity:latest?.remaining_quantity==null?'':String(latest.remaining_quantity),quantity_unit:latest?.quantity_unit??'',retain_through:latest?.retain_through??'',reason:''};
  setMessage('');setForm({kind,actor,lab,sampleId:sample.id,eventId:latest?.id??null,policyId:policy?.id??null,values});
 }
 const values=form?.values??{};
 const quantity=values.remaining_quantity?.trim();
 const valid=!!form && !!values.reason?.trim() && (form.kind==='policy'?
  /^\d+$/.test(values.retention_days??'') && Number(values.retention_days)<=36500
  : form.kind==='disposed'?!!values.disposal_method?.trim() && !!data?.can_dispose
  : ['storage_location','container','storage_conditions','preservation'].every(k=>!!values[k]?.trim())
    && ((!quantity&&!values.quantity_unit?.trim()) || (!!quantity && Number.isFinite(Number(quantity)) && Number(quantity)>=0 && !!values.quantity_unit?.trim())));
 async function save(){
  if(!current||!form||!valid||pending) return;
  setPending(true);setMessage('');
  try {
   const base={_expected_actor:form.actor,_expected_lab:form.lab,_sample_id:form.sampleId,_expected_policy:form.policyId};
   const result=form.kind==='policy'?await supabase.rpc('set_sample_custody_policy_for_actor',{...base,_retention_days:Number(values.retention_days),_retention_anchor:values.retention_anchor,_reason:values.reason.trim()})
    :await supabase.rpc('record_sample_custody_for_actor',{...base,_expected_event:form.eventId,_details:(form.kind==='disposed'?{kind:form.kind,reason:values.reason.trim(),disposal_method:values.disposal_method.trim()}:{kind:form.kind,reason:values.reason.trim(),storage_location:values.storage_location.trim(),container:values.container.trim(),storage_conditions:values.storage_conditions.trim(),preservation:values.preservation.trim(),remaining_quantity:quantity?Number(quantity):null,quantity_unit:values.quantity_unit.trim()||null,retain_through:values.retain_through||null}) as Json});
   if(result.error||typeof result.data!=='string') throw new Error('Custody change unconfirmed');
   setMessage('Recorded with your identity and time. Prior records remain unchanged.');
  } catch {
   setMessage('Change refused or unconfirmed. Refresh the history before retrying.');
  } finally {
   setForm(null);try {await client.invalidateQueries({queryKey:key});}finally{setPending(false);}
  }
 }
 if(!allowed) return null;
 return <section aria-label="Physical sample custody" className="space-y-3 border-t pt-3 max-h-[45vh] overflow-auto">
  <h3 className="font-medium">Physical sample custody</h3>
  {isLoading?<p className="text-sm">Loading custody…</p>:isError||!data?<p role="alert" className="text-sm">Custody unavailable. No change can be recorded.</p>:<>
   <p className="text-sm">Retention policy ({sample.matrix} / {sample.sample_type}): {policy?policy.retention_days+' days from '+policy.retention_anchor+' · v'+policy.version:'Not configured'}. Retain through: {data.retain_through??'Not established'}</p>
   <p className="text-sm">Physical status: {latest?.event_kind==='disposed'?'Disposed':latest?'Stored':'Not recorded'}. Analytical status is unchanged.</p>
   {latest&&<dl className="grid grid-cols-2 gap-2 text-sm">
    {Object.entries({Location:latest.storage_location,Container:latest.container,Conditions:latest.storage_conditions,Preservation:latest.preservation,Quantity:latest.remaining_quantity==null?'Not recorded':latest.remaining_quantity+' '+latest.quantity_unit,Disposal:latest.disposal_method??'—'}).map(([k,v])=><div key={k}><dt className="text-muted-foreground">{k}</dt><dd>{v}</dd></div>)}
   </dl>}
   {message&&<p role="status" className="text-sm">{message}</p>}
   {admin&&!form&&<div className="flex flex-wrap gap-2">
    <Button variant="outline" disabled={pending} onClick={()=>open('policy')}>Configure retention policy</Button>
    {latest?.event_kind!=='disposed'&&<Button variant="outline" disabled={pending} onClick={()=>open('stored')}>Record storage</Button>}
    {latest?.event_kind==='stored'&&<Button variant="outline" disabled={pending||!data.can_dispose} onClick={()=>open('disposed')}>Record disposal</Button>}
   </div>}
   {latest?.event_kind==='stored'&&!data.can_dispose&&<p className="text-xs text-muted-foreground">Disposal requires completed release and expiry of the configured retention period, including any longer recorded requirement.</p>}
   {form&&<div className="space-y-2 border rounded p-2">
    {!current&&<p role="alert" className="text-sm">Your access or the custody record changed. Cancel and refresh.</p>}
    {form.kind==='policy'&&<label className="block text-sm">Retention anchor <select className="block border rounded p-1" value={values.retention_anchor} disabled={!current||pending} onChange={e=>setForm({...form,values:{...values,retention_anchor:e.target.value}})}><option value="release">Project release date</option><option value="collection">Sample collection date</option></select></label>}
    {Object.entries(values).filter(([k])=>k!=='retention_anchor').map(([k,v])=><label className="block text-sm" key={k}>{labels[k]??k}<Input value={v} type={k==='retain_through'?'date':k==='retention_days'||k==='remaining_quantity'?'number':'text'} disabled={!current||pending} onChange={e=>setForm({...form,values:{...values,[k]:e.target.value}})}/></label>)}
    <div className="flex gap-2"><Button variant="outline" disabled={pending} onClick={()=>setForm(null)}>Cancel</Button><Button disabled={!current||!valid||pending} onClick={()=>void save()}>Confirm {form.kind==='policy'?'policy':form.kind==='stored'?'storage':'disposal'}</Button></div>
   </div>}
   {data.policies.length>0&&<details><summary className="text-sm cursor-pointer">Retention policy history ({data.policies.length})</summary><ol className="space-y-2 text-xs">{data.policies.map(p=><li key={p.id}>v{p.version} · {p.retention_days} days from {p.retention_anchor} · {p.reason} · {p.recorded_by_name??p.recorded_by} · {p.recorded_at}</li>)}</ol></details>}
   {data.events.length>0&&<details><summary className="text-sm cursor-pointer">Custody history ({data.events.length})</summary><ol className="space-y-2 text-xs">{data.events.map(e=><li key={e.id} className="border-b py-2">{e.sequence}. {e.event_kind} · {e.recorded_at}<div>{e.storage_location} · {e.container} · {e.storage_conditions} · {e.preservation}</div><div>{e.reason}{e.disposal_method?' · '+e.disposal_method:''}</div><div>Quantity: {e.remaining_quantity==null?'Not recorded':e.remaining_quantity+' '+e.quantity_unit} · Additional retention: {e.retain_through??'—'} · Policy: {data.policies.find(p=>p.id===e.policy_id)?.version??'Not bound'}</div><div>Recorded by {e.recorded_by_name??e.recorded_by}</div></li>)}</ol></details>}
  </>}
 </section>;
}
