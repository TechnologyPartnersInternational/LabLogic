import {useLayoutEffect,useRef,useState} from 'react';
import {useQuery,useQueryClient} from '@tanstack/react-query';
import {Button} from '@/components/ui/button';
import {Dialog,DialogContent,DialogDescription,DialogFooter,DialogHeader,DialogTitle,DialogTrigger} from '@/components/ui/dialog';
import {Textarea} from '@/components/ui/textarea';
import {useAuth} from '@/hooks/useAuth';
import {useResultsByProject} from '@/hooks/useResults';
import {useSamplesByProject} from '@/hooks/useSamples';
import {matchesDepartment} from '@/lib/accessPolicy';
import {analyticalReadScope} from '@/lib/analyticalReadScope';
import {validHandoverReason,readDraftHandoverHistory} from '@/lib/draftHandover';
import {supabase} from '@/integrations/supabase/client';
import {toast} from 'sonner';
import {DraftHandoverHistory} from './DraftHandoverHistory';

type Props={projectId:string;departmentId:string;labSection:string};
export function DraftHandoverButton(props:Props){
 const {user,profile,roles,loading}=useAuth();
 const scope=analyticalReadScope(user?.id,profile,roles,loading);
 if(!scope.orgId||!user?.id||!props.projectId||!roles.some(r=>r.role==='admin'||(r.role==='lab_supervisor'&&r.department_id===props.departmentId)))return null;
 return <Session key={JSON.stringify([scope.key,props.projectId,props.departmentId])} {...props} actor={user.id} lab={scope.orgId}/>;
}
function Session({projectId,departmentId,labSection,actor,lab}:Props&{actor:string;lab:string}){
 const [open,setOpen]=useState(false),[selection,setSelection]=useState(''),[recipient,setRecipient]=useState(''),[reason,setReason]=useState(''),[pending,setPending]=useState(false);
 const active=useRef(false),busy=useRef(false);
 useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 const client=useQueryClient(),results=useResultsByProject(projectId),samples=useSamplesByProject(projectId);
 const ready=results.isSuccess&&!results.isFetching&&!results.isError&&samples.isSuccess&&!samples.isFetching&&!samples.isError;
 const rows=(results.data??[]).filter(r=>r.status==='draft'&&!r.is_calculated&&r.entered_by&&(r.entered_value?.trim()||r.draft_edit_number)&&r.parameter_config?.parameter&&matchesDepartment(r.parameter_config.parameter,departmentId,labSection));
 const selected=rows.find(r=>JSON.stringify([r.id,r.updated_at])===selection);
 const args={_expected_actor:actor,_expected_lab:lab,_project_id:projectId,_department_id:departmentId,_result_id:selected?.id??'',_expected_revision:selected?.updated_at??''};
 const candidates=useQuery({queryKey:['draft-handover-candidates',actor,lab,projectId,departmentId,selection],enabled:open&&ready&&!!selected,staleTime:0,queryFn:async()=>{
  const {data,error}=await supabase.rpc('draft_handover_candidates_for_actor',args);
  if(error)throw error;
  if(!Array.isArray(data)||!data.every(v=>typeof v.id==='string'&&typeof v.name==='string'))throw new Error('Candidate list unavailable');
  return data;
 }});
 const choices=candidates.isSuccess&&!candidates.isFetching&&!candidates.isError?candidates.data:[];
 function reset(){setSelection('');setRecipient('');setReason('');}
 async function changeOpen(next:boolean){if(busy.current)return;reset();setOpen(next);if(next)await Promise.all([results.refetch(),samples.refetch()]);}
 async function transfer(){
  const why=validHandoverReason(reason);
  if(!active.current||busy.current||!ready||!selected||!why||!choices.some(c=>c.id===recipient))return;
  busy.current=true;setPending(true);
  try{
   const {data,error}=await supabase.rpc('transfer_draft_for_actor',{...args,_recipient:recipient,_reason:why});
   if(error)throw error;
   if(!data||typeof data!=='object'||Array.isArray(data)||data.id!==selected.id||data.entered_by!==recipient||typeof data.updated_at!=='string'||data.updated_at===selected.updated_at)throw new Error('Handover outcome unconfirmed');
   const history=readDraftHandoverHistory(data.history);
   const last=history?.[history.length-1];
   if(!last||last.from_actor!==selected.entered_by||last.to_actor!==recipient||last.authorized_by!==actor||last.reason!==why||!last.source_revision)throw new Error('Handover evidence unconfirmed');
   if(active.current){toast.success('Draft transferred with retained analyst history');reset();setOpen(false);}
  }catch{if(active.current){toast.error('Handover not confirmed. Refresh the stored draft before retrying.');reset();}}
  finally{
   busy.current=false;if(active.current)setPending(false);
   for(const prefix of ['results','draft-handover-candidates','samples','sample','project-samples-progress','review-queue','lab-work-order','audit'])void client.invalidateQueries({queryKey:[prefix]});
  }
 }
 return <Dialog open={open} onOpenChange={next=>void changeOpen(next)}>
  <DialogTrigger asChild><Button variant="outline">Transfer draft</Button></DialogTrigger>
  <DialogContent className="max-w-xl"><DialogHeader><DialogTitle>Controlled analyst handover</DialogTitle>
  <DialogDescription>Transfer a saved measured draft to another assigned analyst. The original actor, current value, reason and transfer authorization remain recorded. Reviewed or issued results cannot be transferred.</DialogDescription></DialogHeader>
  {!ready?<p role="status">Refreshing laboratory drafts…</p>:<div className="space-y-3">
   <label className="block text-sm">Saved draft<select aria-label="Saved draft" className="block w-full rounded border p-2" disabled={pending} value={selection} onChange={e=>{setSelection(e.target.value);setRecipient('');setReason('');}}>
    <option value="">Choose draft</option>{rows.map(r=><option key={r.id} value={JSON.stringify([r.id,r.updated_at])}>{samples.data?.find(s=>s.id===r.sample_id)?.sample_id??r.sample_id} — {r.parameter_config?.parameter?.name} — {r.entered_value??'Cleared draft'}</option>)}</select></label>
   {selection&&!selected&&<p role="alert">The selected draft changed. Choose its refreshed revision.</p>}
   {selected&&<><p className="text-xs break-all">Current analytical owner: {selected.entered_by}</p><DraftHandoverHistory value={selected.draft_handover_history}/>
    <label className="block text-sm">Receiving analyst<select aria-label="Receiving analyst" className="block w-full rounded border p-2" disabled={pending||!choices.length} value={recipient} onChange={e=>setRecipient(e.target.value)}>
      <option value="">Choose assigned analyst</option>{choices.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></label>
    {candidates.isFetching?<p role="status">Checking assigned analysts…</p>:candidates.isError?<p role="alert">Unable to verify eligible analysts.</p>:!choices.length?<p>No other active assigned analyst.</p>:null}
    <label className="block text-sm">Handover reason<Textarea aria-label="Handover reason" value={reason} disabled={pending} maxLength={2000} onChange={e=>setReason(e.target.value)}/></label></>}
  </div>}
  <DialogFooter><Button variant="outline" disabled={pending} onClick={()=>{reset();void results.refetch();void samples.refetch();}}>Refresh</Button><Button variant="outline" disabled={pending} onClick={()=>void changeOpen(false)}>Cancel</Button><Button disabled={pending||!ready||!selected||!choices.some(c=>c.id===recipient)||!validHandoverReason(reason)} onClick={()=>void transfer()}>{pending?'Transferring…':'Authorize handover'}</Button></DialogFooter></DialogContent>
 </Dialog>;
}
