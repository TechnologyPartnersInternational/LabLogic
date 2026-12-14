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
import { useResultsByProject, useSubmitDraftResults } from '@/hooks/useResults';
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
  const {data:results}=useResultsByProject(projectId);
  const updateResults=useSubmitDraftResults(projectId,departmentId);
  const summary=departmentSubmissionSummary(results??[],departmentId,labSection,actor);
  const key=JSON.stringify([actor,profile?.organization_id,projectId,departmentId]);
  const [selection,setSelection]=useState<{key:string;items:Array<{id:string;expectedUpdatedAt:string}>;blank:number;other:number}|null>(null);
  const current=selection?.key===key ? selection : null;
  function changeOpen(next:boolean) {
    if (running.current || !active.current) return;
    if (!next) {setSelection(null);return;}
    if (!actor || !summary.eligible.length || summary.eligible.length>5000 || summary.eligible.some(row=>!row.updated_at)) return;
    setSelection({key,items:summary.eligible.map(row=>({id:row.id,expectedUpdatedAt:row.updated_at})),blank:summary.blank,other:summary.other});
  }
  async function handleSubmit() {
    if (!active.current || running.current || !actor || !current || !current.items.length || updateResults.isPending) return;
    running.current=true;
    try {
      await updateResults.mutateAsync(current.items);
      if(active.current)toast.success(`${current.items.length} result(s) submitted for review`);
    } catch {
      if(active.current)toast.error('Submission not confirmed. The selection may have changed; reload and check the stored statuses before retrying.');
    } finally {
      running.current=false;
      if(active.current)setSelection(null);
    }
  }

  if (!projectId || !actor) return null;

  return (
    <AlertDialog open={!!current} onOpenChange={changeOpen}>
      <AlertDialogTrigger asChild>
        <Button 
          variant="default" 
          disabled={!summary.eligible.length || summary.eligible.length>5000 || updateResults.isPending}
          className="gap-2"
        >
          <SendHorizonal className="w-4 h-4" />
          Submit for Review
          {summary.eligible.length > 0 && (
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
          <AlertDialogDescription className="space-y-2">
            <p>
              You are about to submit <strong>{current?.items.length??0}</strong> of your own saved result(s) from 
              the <strong>{labLabel}</strong> section for supervisor review.
            </p>
            <p>Visible blank drafts: <strong>{current?.blank??0}</strong>. Visible filled drafts owned by other users: <strong>{current?.other??0}</strong>. Neither is included in this submission.</p>
            <p className="text-warning">
              Once submitted, you will not be able to edit these results unless they are rejected.
            </p>
          </AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>Cancel</AlertDialogCancel>
          <AlertDialogAction 
            onClick={event=>{event.preventDefault();void handleSubmit();}}
            disabled={!current || updateResults.isPending}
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
  );
}
