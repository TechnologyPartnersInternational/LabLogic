import { formatLabTimestamp } from '@/lib/labDates';
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { prepareFeedbackPage } from '@/lib/resultFeedback';
import type { AuditCursor } from '@/lib/auditHistory';

type Props={projectId:string;resultId:string;revision:string};
export function ResultFeedbackHistory(props:Props) {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  if(!scope.enabled||!scope.orgId||!user)return null;
  return <FeedbackSession key={JSON.stringify([scope.key,props.projectId,props.resultId,props.revision])}
    {...props} actor={user.id} lab={scope.orgId} roleKey={scope.key[2]}/>;
}
function FeedbackSession({projectId,resultId,revision,actor,lab,roleKey}:Props&{actor:string;lab:string;roleKey:string}) {
  const [open,setOpen]=useState(false);
  const [pages,setPages]=useState<readonly (AuditCursor|null)[]>([null]);
  const cursor=pages[pages.length-1];
  const query=useQuery({
    queryKey:['result-feedback-history',actor,lab,roleKey,projectId,resultId,revision,cursor],
    enabled:open,
    queryFn:async()=>{
      const {data,error}=await supabase.rpc('result_feedback_history_for_actor',{
        _expected_actor:actor,_expected_lab:lab,_project_id:projectId,_result_id:resultId,
        _expected_updated_at:revision,
        ...(cursor?{_before_created_at:cursor.created_at,_before_id:cursor.id}:{})
      });
      if(error)throw new Error('Feedback history unavailable. Reload the result or verify your access.');
      return prepareFeedbackPage(data,{orgId:lab,resultId,revision},cursor);
    },
  });
  const labels:Record<string,string>={rejected:'Returned by reviewer',reopened:'Approved result reopened',note_saved:'Analyst note saved',resubmitted:'Resubmitted — note at submission'};
  return <section className="rounded border p-2 space-y-2 text-xs">
    <Button size="sm" variant="outline" type="button" onClick={()=>setOpen(v=>!v)}>{open?'Hide feedback history':'Load feedback history'}</Button>
    {open&&<>
      <p className="text-muted-foreground">Recorded events only. Earlier records may predate the audit trail. Names are current, not historical signatures.</p>
      {query.isFetching?<p role="status">Loading feedback history…</p>:query.isError?<p role="alert">Feedback history could not be verified. Reload the result or check your access.</p>:query.data&&<>
        {!query.data.rows.length&&<p>No recorded feedback events on this page.</p>}
        {query.data.rows.map(r=><div className="border-t pt-2 space-y-1" key={r.id}>
          <p className="font-medium">{r.event_kind==='rejected'&&r.from_status==='reviewed'&&r.to_status==='pending_review'?'Returned for supervisory review':labels[r.event_kind]} · <time dateTime={r.created_at} title={r.created_at}>{formatLabTimestamp(r.created_at)}</time></p>
          <p className="text-muted-foreground break-all">{r.actor_name||'Name unavailable'} · {r.actor_id||r.actor_source}</p>
          {r.reason!==null&&<p className="whitespace-pre-wrap break-words">{r.reason}</p>}
          {(r.event_kind==='note_saved'||r.event_kind==='resubmitted')&&<p className="whitespace-pre-wrap break-words">{r.analyst_note||'No note recorded'}</p>}
        </div>)}
        <div className="flex gap-2">
          <Button type="button" size="sm" variant="outline" disabled={pages.length===1} onClick={()=>setPages(p=>p.slice(0,-1))}>Newer events</Button>
          <Button type="button" size="sm" variant="outline" disabled={!query.data.next} onClick={()=>{const next=query.data?.next;if(next)setPages(p=>[...p,next]);}}>Older events</Button>
        </div>
      </>}
    </>}
  </section>;
}
