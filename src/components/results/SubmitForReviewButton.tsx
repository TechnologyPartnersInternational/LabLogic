import { useLayoutEffect, useRef, useState } from 'react';
import { Button } from '@/components/ui/button';
import { SendHorizonal, Loader2, CheckCircle } from 'lucide-react';
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
  AlertDialogTrigger,
} from '@/components/ui/alert-dialog';
import { useResultsByProject, useSubmitDraftResults,readDraftSubmissionWarnings } from '@/hooks/useResults';
import { useSamplesByProject } from '@/hooks/useSamples';
import { useScientificValidation } from '@/hooks/useScientificValidation';
import {Textarea} from '@/components/ui/textarea';
import {warningReason,type DraftWarningMap,type ExplainedSubmissionItem} from '@/lib/submissionWarnings';
import { useAuth } from '@/hooks/useAuth';
import { departmentSubmissionSummary } from '@/lib/accessPolicy';
import { toast } from 'sonner';

interface SubmitForReviewButtonProps {
  projectId: string;
  labSection: string;
  departmentId: string;
  labLabel: string;
}

export function SubmitForReviewButton(props: SubmitForReviewButtonProps) {
  const {user,profile,isAnalyst}=useAuth();
  return <SessionSubmit key={JSON.stringify([user?.id,profile?.id,profile?.organization_id,isAnalyst,props.projectId,props.departmentId,props.labSection])} {...props}/>;
}

function SessionSubmit({ projectId, labSection, departmentId, labLabel }: SubmitForReviewButtonProps) {
  const {user,profile,isAnalyst}=useAuth();
  const active=useRef(false), running=useRef(false);
  useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
  const actor=profile?.id===user?.id && profile?.organization_id && isAnalyst ? user?.id : undefined;
  const query=useResultsByProject(projectId);
  const samplesQuery=useSamplesByProject(projectId);
  const scientific=useScientificValidation(query.data??[],undefined,samplesQuery.data);
  const ready=query.isSuccess&&!query.isFetching&&!query.isError&&Array.isArray(query.data)&&
    samplesQuery.isSuccess&&!samplesQuery.isFetching&&!samplesQuery.isError&&Array.isArray(samplesQuery.data)&&scientific.readiness==='ready';
  const fingerprint=(rows:readonly {id:string;updated_at:string}[],samples:readonly {id:string;matrix:string}[])=>JSON.stringify([
    rows.map(r=>[r.id,r.updated_at]).sort((a,b)=>a[0].localeCompare(b[0])),
    samples.map(s=>[s.id,s.matrix]).sort((a,b)=>a[0].localeCompare(b[0]))
  ]);
  const updateResults=useSubmitDraftResults(projectId,departmentId);
  const summary=departmentSubmissionSummary(query.data??[],departmentId,labSection,actor);
  const key=JSON.stringify([actor,profile?.organization_id,projectId,departmentId]);
  const [selection,setSelection]=useState<{key:string;items:Array<{id:string;expectedUpdatedAt:string}>;blank:number;other:number;visible:string;flags:DraftWarningMap}|null>(null);
  const current=selection?.key===key ? selection : null;
  const checkingRef=useRef(false);
  const [checking,setChecking]=useState(false);
  const revisions=new Map(summary.eligible.map(row=>[row.id,row.updated_at]));
  const [explanation,setExplanation]=useState({key:'',reason:''});
  const rowById=new Map((query.data??[]).map(r=>[r.id,r]));
  const sampleById=new Map((samplesQuery.data??[]).map(s=>[s.id,s]));
  const warningRows=(current?.items??[]).map(item=>{
    const row=rowById.get(item.id);
    const sample=row?sampleById.get(row.sample_id):undefined;
    const advisories=row?[...new Set((scientific.validationsBySample.get(row.sample_id)??[])
      .filter(v=>v.severity==='warning').map(v=>v.ruleId+': '+v.message))]:[];
    return {item,advisories,flags:current?.flags[item.id]??[],label:(sample?.sample_id??row?.sample_id??item.id)+' / '+(row?.parameter_config?.parameter?.abbreviation??'Result')};
  }).filter(w=>w.flags.length||w.advisories.length);
  const warningKey=JSON.stringify([current?.visible,warningRows]);
  const reason=explanation.key===warningKey?warningReason(explanation.reason):null;
  const explanationReady=!warningRows.length||!!reason;
  const matchesCurrent=!!current&&ready&&current.visible===fingerprint(query.data??[],samplesQuery.data??[])&&current.blank===summary.blank&&current.other===summary.other&&
    current.items.length===summary.eligible.length&&current.items.every(item=>revisions.get(item.id)===item.expectedUpdatedAt);
  async function changeOpen(next:boolean) {
    if (running.current || checkingRef.current || !active.current) return;
    if (!next) {setSelection(null);setExplanation({key:'',reason:''});return;}
    if (!actor || !ready || !summary.eligible.length || summary.eligible.length>5000) return;
    checkingRef.current=true;setChecking(true);
    try {
      // Confirm only a freshly retrieved complete result set, never a failed read's cached counts.
      const [response,sampleResponse]=await Promise.all([query.refetch(),samplesQuery.refetch()]);
      if (!active.current) return;
      if (!response.isSuccess || response.isError || !Array.isArray(response.data)||!sampleResponse.isSuccess||sampleResponse.isError||!Array.isArray(sampleResponse.data)) throw new Error('Draft refresh failed');
      const fresh=departmentSubmissionSummary(response.data,departmentId,labSection,actor);
      if (!fresh.eligible.length || fresh.eligible.length>5000 || fresh.eligible.some(row=>!row.updated_at)) {
        toast.error('No confirmable draft selection. Check the refreshed results before submitting.');return;
      }
      const items=fresh.eligible.map(row=>({id:row.id,expectedUpdatedAt:row.updated_at}));
      const flags=await readDraftSubmissionWarnings(actor,profile!.organization_id!,projectId,departmentId,items.map(i=>i.id));
      if(!active.current)return;
      setExplanation({key:'',reason:''});
      setSelection({key,items,blank:fresh.blank,other:fresh.other,visible:fingerprint(response.data,sampleResponse.data),flags});
    } catch {
      if(active.current)toast.error('Draft results could not be refreshed. No results were submitted.');
    } finally {
      checkingRef.current=false;
      if(active.current)setChecking(false);
    }
  }
  async function handleSubmit() {
    if (!active.current || running.current || checkingRef.current || !actor || !current || !matchesCurrent || !explanationReady || updateResults.isPending) return;
    running.current=true;
    try {
      const byId=new Map(warningRows.map(w=>[w.item.id,w]));
      const items:ExplainedSubmissionItem[]=current.items.map(item=>{
        const warning=byId.get(item.id);
        return warning&&reason?{...item,warningExplanation:{reason,sourceRevision:item.expectedUpdatedAt,
          flagIds:warning.flags.map(f=>f.id),advisories:warning.advisories}}:item;
      });
      await updateResults.mutateAsync(items);
      if(active.current)toast.success(`${current.items.length} result(s) submitted for review`);
    } catch {
      if(active.current)toast.error('Submission not confirmed. The selection may have changed; reload and check the stored statuses before retrying.');
    } finally {
      running.current=false;
      if(active.current){setSelection(null);setExplanation({key:'',reason:''});}
    }
  }

  if (!projectId || !actor) return null;

  return (
    <>
    {query.isError&&<p role="alert" className="text-sm text-destructive">Draft results unavailable. Refresh before submitting. <Button type="button" variant="link" size="sm" onClick={()=>void query.refetch()} disabled={query.isFetching}>Refresh drafts</Button></p>}
    <AlertDialog open={!!current} onOpenChange={next=>void changeOpen(next)}>
      <AlertDialogTrigger asChild>
        <Button 
          variant="default" 
          disabled={!ready || checking || !summary.eligible.length || summary.eligible.length>5000 || updateResults.isPending}
          className="gap-2"
        >
          <SendHorizonal className="w-4 h-4" />
          {checking?'Checking draft results…':'Submit for Review'}
          {ready && summary.eligible.length > 0 && (
            <span className="ml-1 px-1.5 py-0.5 text-xs rounded-full bg-primary-foreground/20">
              {summary.eligible.length}
            </span>
          )}
        </Button>
      </AlertDialogTrigger>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle className="flex items-center gap-2">
            <CheckCircle className="w-5 h-5 text-success" />
            Submit Results for Review
          </AlertDialogTitle>
          <AlertDialogDescription asChild><div className="space-y-2">
            <p>
              You are about to submit <strong>{current?.items.length??0}</strong> of your own saved result(s) from 
              the <strong>{labLabel}</strong> section for supervisor review.
            </p>
            <p>Visible blank drafts: <strong>{current?.blank??0}</strong>. Visible filled drafts owned by other users: <strong>{current?.other??0}</strong>. Neither is included in this submission.</p>
            {!matchesCurrent&&<p role="alert" className="text-destructive">{query.isFetching?'Refreshing draft results; wait before confirming.':'The draft selection changed or is unavailable. Cancel and reopen the confirmation after refreshing.'}</p>}
            {warningRows.length>0&&<section className="space-y-2 border rounded p-2" aria-label="Submission warnings">
              <p className="font-medium text-warning">Explain unresolved warnings before submitting.</p>
              <p>Recorded warnings and current visible scientific warnings require an explanation. This does not resolve the warning or approve the result.</p>
              <div className="max-h-40 overflow-y-auto space-y-2">{warningRows.map(w=><div key={w.item.id}>
                <p className="font-medium">{w.label}</p>
                {w.flags.map(f=><p key={f.id}>{f.code}: {f.message}</p>)}
                {w.advisories.map(v=><p key={v}>{v}</p>)}
              </div>)}</div>
              <label htmlFor="submission-warning-reason">Warning explanation (required)</label>
              <Textarea id="submission-warning-reason" maxLength={2000} value={explanation.key===warningKey?explanation.reason:''}
                disabled={updateResults.isPending||!matchesCurrent} onChange={e=>setExplanation({key:warningKey,reason:e.target.value})}/>
            </section>}
            <p className="text-warning">
              Once submitted, you will not be able to edit these results unless they are rejected.
            </p>
          </div></AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>Cancel</AlertDialogCancel>
          <AlertDialogAction 
            onClick={event=>{event.preventDefault();void handleSubmit();}}
            disabled={!current || !matchesCurrent || !explanationReady || checking || updateResults.isPending}
          >
            {updateResults.isPending ? (
              <>
                <Loader2 className="w-4 h-4 mr-2 animate-spin" />
                Submitting...
              </>
            ) : (
              'Submit for Review'
            )}
          </AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
    </>
  );
}
