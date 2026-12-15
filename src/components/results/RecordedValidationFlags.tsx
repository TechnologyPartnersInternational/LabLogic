import {useRef,useState} from 'react';
import {useQuery,useQueryClient} from '@tanstack/react-query';
import {Link} from 'react-router-dom';
import {supabase} from '@/integrations/supabase/client';
import {useAuth} from '@/hooks/useAuth';
import {analyticalReadScope} from '@/lib/analyticalReadScope';
import {flagReason,flagResolutionLabel,prepareFlagPage,MAX_FLAG_REASON,type RecordedFlag} from '@/lib/recordedValidationFlags';
import {formatLabTimestamp} from '@/lib/labDates';
import {Button} from '@/components/ui/button';
import {Textarea} from '@/components/ui/textarea';

export function RecordedValidationFlags(){
  const {user,profile,roles,loading,isAdmin,isQaOfficer}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  if(!user||!scope.orgId||(!isAdmin&&!isQaOfficer))return null;
  return <FlagHistory key={JSON.stringify(scope.key)} actor={user.id} lab={scope.orgId} scopeKey={scope.key} qa={isQaOfficer}/>;
}
function FlagHistory({actor,lab,scopeKey,qa}:{actor:string;lab:string;scopeKey:readonly unknown[];qa:boolean}){
  const client=useQueryClient();
  const [cursors,setCursors]=useState<(string|null)[]>([null]);
  const after=cursors[cursors.length-1];
  const [selected,setSelected]=useState<{id:string;revision:string}|null>(null);
  const [reason,setReason]=useState('');
  const [error,setError]=useState('');
  const [busy,setBusy]=useState(false);
  const running=useRef(false);
  const query=useQuery({
    queryKey:['recorded-validation-flags',...scopeKey,after],
    queryFn:async()=>{
      const {data,error}=await supabase.rpc('read_recorded_validation_flags_for_actor',{_expected_actor:actor,_expected_lab:lab,_after:after});
      if(error)throw new Error('Recorded flags unavailable');
      return prepareFlagPage(data,actor,lab,after);
    },retry:false,staleTime:0,gcTime:0,
  });
  const page=query.isFetching||query.isError?undefined:query.data;
  const reset=()=>{setSelected(null);setReason('');setError('');};
  async function acknowledge(row:RecordedFlag){
    const normalized=flagReason(reason);
    if(!normalized||!qa||!row.can_acknowledge||!page||selected?.id!==row.id||selected.revision!==row.result_updated_at||running.current)return;
    running.current=true;setBusy(true);setError('');
    try{
      const {data,error}=await supabase.rpc('acknowledge_recorded_validation_flag_for_actor',{
        _expected_actor:actor,_expected_lab:lab,_project_id:row.project_id,_flag_id:row.id,
        _expected_result_updated_at:row.result_updated_at,_reason:normalized,
      });
      if(error||data!==row.id)throw new Error('Acknowledgement refused');
      reset();
    }catch{setError('Acknowledgement was not confirmed. Refresh the recorded flag and its result revision before retrying.');}
    finally{
      await Promise.all(['recorded-validation-flags','review-queue','audit-history'].map(key=>client.invalidateQueries({queryKey:[key]})));
      running.current=false;setBusy(false);
    }
  }
  return <section className="lab-section-card p-4 space-y-3" aria-label="Recorded validation flags">
    <h2 className="font-semibold">Recorded validation flags</h2>
    <p className="text-sm text-muted-foreground">Stored flag history is separate from the current scientific advisories below. Independent QA may acknowledge a recorded flag on a reviewed, unreleased result with a reason. Acknowledgement does not clear an advisory, change the result, approve it or establish a laboratory acceptance threshold.</p>
    {query.isFetching&&<p role="status">Loading recorded flags…</p>}
    {query.isError&&<p role="alert">Recorded flags unavailable. No conclusion can be drawn.</p>}
    {error&&<p role="alert">{error}</p>}
    <Button variant="outline" size="sm" disabled={busy||query.isFetching} onClick={()=>{reset();void query.refetch();}}>Refresh recorded flags</Button>
    {page&&page.rows.length===0&&<p className="text-sm">No recorded flags on this page.</p>}
    {page?.rows.map(row=><article key={row.id} className="border rounded-md p-3 text-sm space-y-1">
      <p className="font-medium">{row.code} · {row.severity} · {flagResolutionLabel(row,row.result_updated_at)}</p>
      <p><Link className="text-primary underline" to={'/projects/'+row.project_id}>{row.project_code}</Link> — {row.sample_name} / {row.parameter_name}</p>
      <p className="whitespace-pre-wrap break-words">{row.message}</p>
      <p>Recorded: {formatLabTimestamp(row.created_at)}</p>
      {row.reason&&<p className="whitespace-pre-wrap break-words">Recorded reason: {row.reason}</p>}
      {row.resolved_at&&<p>Recorded resolution: {formatLabTimestamp(row.resolved_at)} · {row.resolved_by_name??row.resolved_by??'Name not recorded'}</p>}
      {row.resolved_result_updated_at&&<p>Acknowledged result revision: {formatLabTimestamp(row.resolved_result_updated_at)}</p>}
      {selected?.id===row.id&&selected.revision!==row.result_updated_at&&<p role="alert">The result revision changed. Open a new acknowledgement and review the current recorded flag.</p>}
      {qa&&row.can_acknowledge&&(selected?.id!==row.id||selected.revision!==row.result_updated_at)&&<Button variant="outline" size="sm" disabled={busy} onClick={()=>{reset();setSelected({id:row.id,revision:row.result_updated_at});}}>Acknowledge recorded flag</Button>}
      {qa&&row.can_acknowledge&&selected?.id===row.id&&selected.revision===row.result_updated_at&&<div className="space-y-2">
        <label className="block" htmlFor={'reason-'+row.id}>Reason (required, up to {MAX_FLAG_REASON} characters)</label>
        <Textarea id={'reason-'+row.id} value={reason} disabled={busy} onChange={e=>setReason(e.target.value)}/>
        <Button size="sm" disabled={busy||!flagReason(reason)} onClick={()=>void acknowledge(row)}>Confirm acknowledgement</Button>{' '}
        <Button size="sm" variant="outline" disabled={busy} onClick={reset}>Cancel</Button>
      </div>}
    </article>)}
    <div className="flex gap-2">
      <Button variant="outline" size="sm" disabled={busy||query.isFetching||cursors.length<=1} onClick={()=>{reset();setCursors(c=>c.slice(0,-1));}}>Previous flags</Button>
      <Button variant="outline" size="sm" disabled={busy||!page?.next} onClick={()=>{if(page?.next){reset();setCursors(c=>[...c,page.next]);}}}>Next flags</Button>
    </div>
  </section>;
}
