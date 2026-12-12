import { useState, useMemo } from 'react';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { canActOnReviewStage } from '@/lib/accessPolicy';
import { readReportPages } from '@/lib/reportIntegrity';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { canSelectReview, reviewCompleteness, selectedVersions } from '@/lib/reviewBatch';
import { useProjects } from '@/hooks/useProjects';
import { useSamplesByProject } from '@/hooks/useSamples';

import { ReviewGrid } from '@/components/review/ReviewGrid';
import { Button } from '@/components/ui/button';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { 
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from '@/components/ui/alert-dialog';
import { Badge } from '@/components/ui/badge';
import { Textarea } from '@/components/ui/textarea';
import { 
  FileCheck,
  Loader2,
  Filter,
  CheckCircle,
  XCircle,
  MessageSquare
} from 'lucide-react';
import { toast } from 'sonner';
import type { Database } from '@/integrations/supabase/types';

type ResultStatus = Database['public']['Enums']['result_status'];

interface ResultWithDetails {
  id: string;
  sample_id: string;
  entered_value: string | null;
  canonical_value: number | null;
  canonical_unit: string | null;
  is_below_mdl: boolean | null;
  status: ResultStatus;
  analyst_notes: string | null;
  entered_by: string | null;
  reviewed_by: string | null;
  updated_at: string;
  parameter_config: {
    id: string;
    mdl: number;
    canonical_unit: string;
    parameter: {
      id: string;
      name: string;
      abbreviation: string;
      lab_section: string;
      department_id: string | null;
    };
  };
}

export default function ReviewQueue() {
  const { user, profile, roles, loading, isLabSupervisor, isQaOfficer, isAdmin } = useAuth();
  const queryClient = useQueryClient();
  const [selectedProjectId, setSelectedProjectId] = useState<string>('');
  const [activeTab, setActiveTab] = useState<'pending_review' | 'reviewed'>('pending_review');
  const [selected, setSelected] = useState<Map<string,string>>(new Map());
  const [showApproveDialog, setShowApproveDialog] = useState(false);
  const [comments, setComments] = useState<Map<string, string>>(new Map());
  const [showRejectDialog, setShowRejectDialog] = useState(false);
  const [rejectReason, setRejectReason] = useState('');

  const { data: projects } = useProjects();
  const sampleQuery = useSamplesByProject(selectedProjectId);
  const samples = sampleQuery.data;

  // Determine which status to fetch based on role
  const targetStatus = isQaOfficer && !isLabSupervisor && !isAdmin ? 'reviewed' : activeTab;
  const canAct = canActOnReviewStage(targetStatus, { isAdmin, isLabSupervisor, isQaOfficer });

  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const query = useQuery({
    queryKey: ['review-queue', selectedProjectId, ...scope.key],
    enabled: !!selectedProjectId && scope.enabled && (isAdmin || isLabSupervisor || isQaOfficer),
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const projectSamples = await readReportPages((from,to) => supabase.from('samples').select('id',{count:'exact'})
        .eq('organization_id',scope.orgId!).eq('project_id',selectedProjectId).order('id').range(from,to));
      const ids=projectSamples.map(s=>s.id);
      const rows:ResultWithDetails[]=[];
      for(let i=0;i<ids.length;i+=50) {
        const chunk=await readReportPages((from,to)=>supabase.from('results')
          .select('id,sample_id,entered_value,canonical_value,canonical_unit,is_below_mdl,status,analyst_notes,entered_by,reviewed_by,updated_at,parameter_config:parameter_configs(id,mdl,canonical_unit,parameter:parameters(id,name,abbreviation,lab_section,department_id))',{count:'exact'})
          .eq('organization_id',scope.orgId!).in('sample_id',ids.slice(i,i+50)).order('id').range(from,to));
        rows.push(...chunk as unknown as ResultWithDetails[]);
      }
      const cells=new Set<string>();
      for(const row of rows) {
        if(!row.parameter_config?.parameter) throw new Error('Missing review configuration');
        const key=JSON.stringify([row.sample_id,row.parameter_config.id]);
        if(cells.has(key)) throw new Error('Duplicate analytical result');
        cells.add(key);
      }
      return rows;
    },
  });
  const isLoading = query.isLoading || sampleQuery.isLoading;
  const allRows=query.data??[];
  const sampleIds=new Set((samples??[]).map(s=>s.id));
  const unavailable = !scope.enabled || !query.isSuccess || !sampleQuery.isSuccess || query.isError || sampleQuery.isError || allRows.some(r=>!sampleIds.has(r.sample_id));
  const refreshing = query.isFetching || sampleQuery.isFetching;
  const results=unavailable?[]:allRows.filter(r=>r.status===targetStatus);
  const eligible=results.filter(r=>canSelectReview(r,targetStatus,user?.id,roles));
  const eligibleIds=new Set(eligible.map(r=>r.id));
  const chosen=selectedVersions(eligible,selected);
  const completeness=unavailable?null:reviewCompleteness(samples??[],allRows,targetStatus);
  const resetSelection=()=>{setSelected(new Map());setComments(new Map());setShowApproveDialog(false);setShowRejectDialog(false);};
  const toggleSelection=(id:string)=>{
    const row=eligible.find(r=>r.id===id);
    if(!row)return;
    setSelected(prev=>{const next=new Map(prev);if(next.has(id))next.delete(id);else next.set(id,row.updated_at);return next;});
  };

  // Clear comments when project changes
  const handleProjectChange = (projectId: string) => {
    setSelectedProjectId(projectId);
    resetSelection();
  };

  const handleCommentChange = (resultId: string, comment: string) => {
    setComments(prev => {
      const next = new Map(prev);
      if (comment.trim()) {
        next.set(resultId, comment);
      } else {
        next.delete(resultId);
      }
      return next;
    });
  };

  // Get comment count
  const commentCount = useMemo(() => {
    return Array.from(comments.entries()).filter(([id,c]) => selected.has(id) && c.trim()).length;
  }, [comments, selected]);

  // Build comments summary for rejection
  const buildCommentsSummary = () => {
    const commentsList: string[] = [];
    comments.forEach((comment, resultId) => {
      if (selected.has(resultId) && comment.trim()) {
        const result = results?.find(r => r.id === resultId);
        if (result) {
          const sampleId = samples?.find(s => s.id === result.sample_id)?.sample_id || 'Unknown';
          const paramName = result.parameter_config?.parameter?.abbreviation || 'Unknown';
          commentsList.push(`• ${sampleId} / ${paramName}: ${comment}`);
        }
      }
    });
    return commentsList.join('\n');
  };

  const transition = useMutation({
    mutationFn: async (action:'approve'|'reject') => {
      if(!canAct||unavailable||refreshing||!chosen?.length||chosen.length>5000) throw new Error('Refresh and select eligible results.');
      if(action==='approve'&&commentCount)throw new Error('Resolve selected comments before approval.');
      if(action==='reject'&&!rejectReason.trim())throw new Error('Provide rejection reason.');
      const items=chosen.map(r=>({id:r.id,expectedUpdatedAt:r.updated_at,
        ...(action==='reject'?{reason:[rejectReason.trim(),comments.get(r.id)?.trim()].filter(Boolean).join('\n\n')}: {})}));
      const {data,error}=await supabase.rpc('transition_review_results',{_project_id:selectedProjectId,_stage:targetStatus,_action:action,_items:items});
      if(error)throw error;
      if(data!==items.length)throw new Error('Incomplete acknowledgement');
      return data;
    },
    onSuccess:(count,action)=>{toast.success(`${count} results ${action==='reject'?'returned for revision':targetStatus==='pending_review'?'reviewed':'approved'}`);resetSelection();setRejectReason('');},
    onError:()=>toast.error('Review batch failed or acknowledgement was lost. Refresh and verify before retrying.'),
    onSettled:()=>{for(const key of ['review-queue','results','sample-progress','project-samples-progress','releasable-projects','project-report'])queryClient.invalidateQueries({queryKey:[key]});},
  });
  const isPending=transition.isPending;
  const actionDisabled=isPending||refreshing||unavailable||!chosen?.length||chosen.length>5000;
  const handleApproveAll=()=>{if(!actionDisabled&&!commentCount)setShowApproveDialog(true);};
  const handleRejectAll=()=>{if(!actionDisabled&&rejectReason.trim())transition.mutate('reject');};

  return (
    <>
      <div className="space-y-6">
        {/* Project Filter */}
        <div className="flex items-center justify-between gap-4 flex-wrap">
          <div className="flex items-center gap-3">
            <Filter className="w-4 h-4 text-muted-foreground" />
            <label className="text-sm font-medium text-muted-foreground">Project:</label>
            <Select value={selectedProjectId} onValueChange={handleProjectChange} disabled={isPending}>
              <SelectTrigger className="w-[400px]">
                <SelectValue placeholder="Select a project to review" />
              </SelectTrigger>
              <SelectContent>
                {!projects || projects.length === 0 ? (
                  <div className="py-6 text-center text-sm text-muted-foreground">
                    No projects yet. Create a project first.
                  </div>
                ) : (
                  projects.map((project) => (
                    <SelectItem key={project.id} value={project.id}>
                      {project.code} - {project.title}
                    </SelectItem>
                  ))
                )}
              </SelectContent>
            </Select>
          </div>

          {/* Action Buttons */}
          {canAct && selectedProjectId && results && results.length > 0 && (
            <div className="flex items-center gap-2 flex-wrap">
              <Button variant="outline" disabled={isPending||refreshing||!eligible.length||eligible.length>5000} onClick={()=>setSelected(new Map(eligible.map(r=>[r.id,r.updated_at])))}>Select eligible ({eligible.length})</Button>
              <Button variant="ghost" disabled={isPending||!selected.size} onClick={()=>setSelected(new Map())}>Clear ({selected.size})</Button>
              {!chosen && <span role="alert" className="text-destructive text-sm">Selection changed. Clear and reselect.</span>}
              {commentCount > 0 && (
                <Badge variant="secondary" className="gap-1 mr-2">
                  <MessageSquare className="w-3 h-3" />
                  {commentCount} comments
                </Badge>
              )}
              <Button
                variant="destructive"
                onClick={() => setShowRejectDialog(true)}
                disabled={actionDisabled}
              >
                <XCircle className="w-4 h-4 mr-2" />
                Reject Selected
              </Button>
              <Button
                onClick={handleApproveAll}
                disabled={actionDisabled || commentCount > 0}
              >
                {isPending ? (
                  <Loader2 className="w-4 h-4 mr-2 animate-spin" />
                ) : (
                  <CheckCircle className="w-4 h-4 mr-2" />
                )}
                {targetStatus === 'pending_review' ? 'Approve Selected for QA' : 'Final Approve Selected'}
              </Button>
            </div>
          )}
        </div>

        {/* Role-based tabs */}
        {(isLabSupervisor || isAdmin) && selectedProjectId && (
          <Tabs value={activeTab} onValueChange={(v) => {
            if(isPending)return;
            setActiveTab(v as typeof activeTab);
            resetSelection();
          }}>
            <TabsList>
              <TabsTrigger value="pending_review" className="gap-2">
                Pending Review
              </TabsTrigger>
              <TabsTrigger value="reviewed" className="gap-2">
                Reviewed (QA Pending)
              </TabsTrigger>
            </TabsList>
          </Tabs>
        )}

        {!canAct && selectedProjectId && <p className="text-sm text-muted-foreground">Read-only review stage. An assigned supervisor or QA officer must authorize results at the appropriate stage.</p>}
        {/* Review Grid */}
        {!selectedProjectId ? (
          <div className="lab-section-card p-12 text-center text-muted-foreground">
            <FileCheck className="w-12 h-12 mx-auto mb-4 opacity-50" />
            <p className="text-lg font-medium">Select a project to begin review</p>
            <p className="text-sm">Choose a project from the dropdown above to view results pending review</p>
          </div>
        ) : isLoading ? (
          <div className="flex items-center justify-center h-64">
            <Loader2 className="w-8 h-8 animate-spin text-primary" />
          </div>
        ) : unavailable ? (
          <p role="alert" className="text-destructive">Complete review data could not be verified. Reload before acting.</p>
        ) : (
          <ReviewGrid
            samples={samples || []}
            results={results || []}
            isLoading={isLoading}
            comments={comments}
            onCommentChange={handleCommentChange}
            selectedIds={new Set(selected.keys())}
            eligibleIds={eligibleIds}
            onToggleSelection={toggleSelection}
            selectionDisabled={isPending||refreshing||!canAct}
          />
        )}

        <AlertDialog open={showApproveDialog} onOpenChange={setShowApproveDialog}>
          <AlertDialogContent>
            <AlertDialogHeader>
              <AlertDialogTitle>Confirm selected results</AlertDialogTitle>
              <AlertDialogDescription>Authorize {chosen?.length??0} selected results. Project readiness for this stage: {completeness?.complete??0} complete samples, {completeness?.incomplete??0} incomplete samples. This is not project release.</AlertDialogDescription>
            </AlertDialogHeader>
            <AlertDialogFooter>
              <AlertDialogCancel>Cancel</AlertDialogCancel>
              <AlertDialogAction disabled={actionDisabled||commentCount>0} onClick={()=>transition.mutate('approve')}>Confirm approval</AlertDialogAction>
            </AlertDialogFooter>
          </AlertDialogContent>
        </AlertDialog>
        {/* Reject Dialog */}
        <AlertDialog open={showRejectDialog} onOpenChange={setShowRejectDialog}>
          <AlertDialogContent className="max-w-lg">
            <AlertDialogHeader>
              <AlertDialogTitle className="flex items-center gap-2">
                <XCircle className="w-5 h-5 text-destructive" />
                Reject Selected Results
              </AlertDialogTitle>
              <AlertDialogDescription>
                This will send {chosen?.length??0} selected results back to the analyst for revision.
                {commentCount > 0 && (
                  <span className="block mt-2 text-warning">
                    Your {commentCount} individual comments will be included with each affected result.
                  </span>
                )}
              </AlertDialogDescription>
            </AlertDialogHeader>

            <div className="space-y-4">
              <div>
                <label className="text-sm font-medium">General Rejection Reason:</label>
                <Textarea
                  value={rejectReason}
                  onChange={(e) => setRejectReason(e.target.value)}
                  placeholder="Provide overall reason for rejection..."
                  rows={3}
                  className="mt-1"
                />
              </div>

              {commentCount > 0 && (
                <div className="p-3 rounded bg-muted text-sm">
                  <p className="font-medium mb-2">Individual comments ({commentCount}):</p>
                  <pre className="whitespace-pre-wrap text-xs text-muted-foreground">
                    {buildCommentsSummary()}
                  </pre>
                </div>
              )}
            </div>

            <AlertDialogFooter>
              <AlertDialogCancel>Cancel</AlertDialogCancel>
              <AlertDialogAction
                onClick={handleRejectAll}
                disabled={!rejectReason.trim() || actionDisabled}
                className="bg-destructive text-destructive-foreground hover:bg-destructive/90"
              >
                {isPending ? (
                  <Loader2 className="w-4 h-4 mr-2 animate-spin" />
                ) : (
                  <XCircle className="w-4 h-4 mr-2" />
                )}
                Reject Selected Results
              </AlertDialogAction>
            </AlertDialogFooter>
          </AlertDialogContent>
        </AlertDialog>
      </div>
    </>
  );
}
