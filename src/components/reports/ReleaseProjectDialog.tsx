import { useLayoutEffect, useRef, useState } from 'react';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { useProjectReportData } from '@/hooks/useReportData';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@/components/ui/dialog';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Textarea } from '@/components/ui/textarea';
import { Label } from '@/components/ui/label';
import { 
  Send, 
  Loader2, 
  AlertTriangle,
  CheckCircle,
  Lock,
} from 'lucide-react';
import { toast } from 'sonner';

interface ReleaseProjectDialogProps {
  projectId: string;
  projectCode: string;
  isReadyForRelease: boolean;
}

export function ReleaseProjectDialog(props: ReleaseProjectDialogProps) {
  const {user,profile,isAdmin,isLabSupervisor}=useAuth();
  if(!user || profile?.id!==user.id || !profile.organization_id || (!isAdmin&&!isLabSupervisor))return null;
  return <ReleaseProjectDialogContent key={JSON.stringify([user.id,profile.organization_id,props.projectId,isAdmin,isLabSupervisor])}
    {...props} actor={user.id} lab={profile.organization_id}/>;
}

function ReleaseProjectDialogContent({ 
  projectId, 
  projectCode, 
  isReadyForRelease, actor, lab
}: ReleaseProjectDialogProps & {actor:string;lab:string}) {
  const [open, setOpen] = useState(false);
  const [releaseNotes, setReleaseNotes] = useState('');
  const active=useRef(false);
  const running=useRef(false);
  useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
  const queryClient = useQueryClient();

  const { data: reportData, isLoading, isFetching, error } = useProjectReportData(projectId);

  const releaseMutation = useMutation({
    mutationFn: async () => {
      if(!active.current)throw new Error('Release session ended');
      const {data,error:authError}=await supabase.auth.getUser();
      if(authError||data.user?.id!==actor||!active.current)throw new Error('Release identity changed');
      const profile=await supabase.from('profiles').select('organization_id').eq('id',actor).single();
      if(profile.error||profile.data?.organization_id!==lab||!active.current)throw new Error('Release laboratory changed');
      const { error: releaseError } = await supabase.rpc('release_project_for_actor', {
        _expected_actor:actor,_expected_lab:lab,_project_id:projectId,_release_notes:releaseNotes,
      });
      if (releaseError) throw releaseError;

      return true;
    },
    onSuccess: () => {
      // Release changes the recorded project and sample lifecycle in one transaction.
      // Refresh every reader of that lifecycle, not just the Reports register.
      for (const key of ['projects','samples','sample','sample-progress','project-samples-progress',
        'dashboard-exact-counts','dashboard-workflow-control','releasable-projects','completed-projects']) {
        void queryClient.invalidateQueries({queryKey:[key]});
      }
      void queryClient.invalidateQueries({queryKey:['project',projectId]});
      void queryClient.invalidateQueries({queryKey:['project-report',projectId]});
      if(active.current){toast.success(`Project ${projectCode} has been released to client`);
        setOpen(false);setReleaseNotes('');}
    },
    onError: () => {
      if(active.current)toast.error('Project release was not confirmed. Verify the project dates, current session, named user profile and analytical approval evidence before retrying.');
    },
    onSettled:()=>{running.current=false;},
  });

  const handleRelease = () => {
    if (!isReadyForRelease || !reportData?.summary.allApproved || isFetching || error || !active.current || running.current || releaseMutation.isPending) return;
    running.current=true;
    releaseMutation.mutate();
  };

  return (
    <Dialog open={open} onOpenChange={v=>{if(!running.current){setOpen(v);if(!v)setReleaseNotes('');}}}>
      <DialogTrigger asChild>
        <Button 
          variant="default" 
          className="gap-2"
          disabled={!isReadyForRelease}
        >
          <Send className="w-4 h-4" />
          Release to Client
        </Button>
      </DialogTrigger>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2">
            <Lock className="w-5 h-5" />
            Release Project to Client
          </DialogTitle>
          <DialogDescription>
            This will mark project {projectCode} as released and record the results issued date.
          </DialogDescription>
        </DialogHeader>

        {isLoading ? (
          <div className="flex items-center justify-center py-8">
            <Loader2 className="w-6 h-6 animate-spin text-muted-foreground" />
          </div>
        ) : error ? (
          <p role="alert" className="text-sm text-destructive">Report data could not be loaded. Reopen the dialog to retry.</p>
        ) : reportData ? (
          <div className="space-y-6">
            {/* Status Check */}
            <div className="p-4 rounded-lg bg-muted/50 space-y-3">
              <div className="flex items-center justify-between">
                <span className="text-sm text-muted-foreground">All Results Approved</span>
                {reportData.summary.allApproved ? (
                  <Badge className="gap-1 bg-emerald-500">
                    <CheckCircle className="w-3 h-3" />
                    Yes
                  </Badge>
                ) : (
                  <Badge variant="destructive" className="gap-1">
                    <AlertTriangle className="w-3 h-3" />
                    No{reportData.summary.pendingResults > 0 ? ` (${reportData.summary.pendingResults} pending)` : ' — incomplete approval evidence'}
                  </Badge>
                )}
              </div>
              <div className="flex items-center justify-between">
                <span className="text-sm text-muted-foreground">Samples</span>
                <span className="font-medium">{reportData.summary.totalSamples}</span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-sm text-muted-foreground">Results</span>
                <span className="font-medium">{reportData.summary.approvedResults}</span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-sm text-muted-foreground">Client</span>
                <span className="font-medium">{reportData.client?.name || 'N/A'}</span>
              </div>
            </div>

            {!reportData.summary.allApproved && (
              <div className="p-3 rounded-md bg-amber-500/10 border border-amber-500/30 text-sm text-amber-700 dark:text-amber-400">
                <AlertTriangle className="w-4 h-4 inline mr-2" />
                Every sample must have complete, independently approved results with current approval evidence before release.
              </div>
            )}

            {/* Release Notes */}
            <div>
              <Label htmlFor="releaseNotes">Release Notes (optional)</Label>
              <Textarea
                id="releaseNotes"
                value={releaseNotes}
                onChange={(e) => setReleaseNotes(e.target.value)}
                placeholder="Any notes about this release..."
                disabled={releaseMutation.isPending}
                rows={3}
                className="mt-1"
              />
            </div>

            {/* Warning */}
            <div className="p-3 rounded-md bg-muted text-sm text-muted-foreground">
              <strong>This action will:</strong>
              <ul className="list-disc list-inside mt-1 space-y-1">
                <li>Mark all samples as "Released"</li>
                <li>Set project status to "Completed"</li>
                <li>Record the Nigerian local issue date, releaser and release notes</li>
                <li>Lock project, sample and result records from ordinary edits</li>
              </ul>
            </div>

            {/* Actions */}
            <div className="flex justify-end gap-2">
              <Button variant="outline" disabled={releaseMutation.isPending} onClick={() => {setOpen(false);setReleaseNotes('');}}>
                Cancel
              </Button>
              <Button
                onClick={handleRelease}
                disabled={!isReadyForRelease || !reportData.summary.allApproved || isFetching || !!error || releaseMutation.isPending}
                className="gap-2"
              >
                {releaseMutation.isPending ? (
                  <Loader2 className="w-4 h-4 animate-spin" />
                ) : (
                  <Send className="w-4 h-4" />
                )}
                Confirm Release
              </Button>
            </div>
          </div>
        ) : null}
      </DialogContent>
    </Dialog>
  );
}
