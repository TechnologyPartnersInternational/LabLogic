import { AnalyticalAmendmentReview } from '@/components/review/AnalyticalAmendmentReview';
import { WorkspaceHeading, MetricStrip, RegisterHeader } from '@/components/workspace/Workspace';
import { Input } from '@/components/ui/input';
import { Table, TableHeader, TableHead, TableBody, TableCell, TableRow } from '@/components/ui/table';
import { useDepartments } from '@/hooks/useDepartments';
import { useState, useMemo, useLayoutEffect, useRef } from 'react';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { canActOnReviewStage } from '@/lib/accessPolicy';
import { readReportPages } from '@/lib/reportIntegrity';
import { attachReviewEvidence, sampleReviewAdvisories, type ReviewEvidence } from '@/lib/reviewEvidence';
import { useValidationRuleConfigs } from '@/hooks/useValidationRuleConfigs';
import { useCalculationRuleConfigs } from '@/hooks/useCalculationRuleConfigs';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { approvalSnapshot, canSelectReview, reviewCompleteness, selectedVersions } from '@/lib/reviewBatch';
import { useProjects } from '@/hooks/useProjects';
import { useSamplesByProject } from '@/hooks/useSamples';

import { formatRejectionReason } from '@/lib/resultFeedback';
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
  entered_unit: string | null;
  qualifier: string | null;
  canonical_value: number | null;
  canonical_unit: string | null;
  is_below_mdl: boolean | null;
  status: ResultStatus;
  analyst_notes: string | null;
  submission_warning_explanation?: unknown;
  draft_handover_history?: unknown;
  analysis_date?: string | null;
  batch_id?: string | null;
  instrument_id?: string | null;
  rejection_reason: string | null;
  entered_by: string | null;
  reviewed_by: string | null;
  updated_at: string;
  approved_at: string | null;
  is_calculated: boolean;
  calculation_provenance_id: string | null;
  evidence?: ReviewEvidence;
  parameter_config: {
    id: string;
    decimal_places?: number;
    allowed_units?: string[] | null;
    significant_figures?: number | null;
    report_below_mdl_as?: string | null;
    report_below_loq_as?: string | null;
    loq_reporting_reference?: string | null;
    mdl: number;
    loq: number;
    matrix: string;
    canonical_unit: string;
    parameter: {
      id: string;
      name: string;
      abbreviation: string;
      analyte_group: string;
      lab_section: string;
      department_id: string | null;
    };
  };
}

export default function ReviewQueue() {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  // Never carry a selected approval, version or correction reason to another account
  // or a changed assignment set, even if that account can see the same project.
  if(!scope.enabled)return <p role="status" className="text-muted-foreground">Waiting for an authenticated laboratory session.</p>;
  return <SessionReviewQueue key={JSON.stringify(scope.key)}/>;
}

function SessionReviewQueue() {
  const { user, profile, roles, loading, isLabSupervisor, isQaOfficer, isAdmin } = useAuth();
  const queryClient = useQueryClient();
  const active=useRef(false), running=useRef(false);
  useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
  const [selectedProjectId, setSelectedProjectId] = useState<string>('');
  const [activeTab, setActiveTab] = useState<'pending_review' | 'reviewed'>('pending_review');
  const [selected, setSelected] = useState<Map<string,string>>(new Map());
  const [showApproveDialog, setShowApproveDialog] = useState(false);
  const [confirmedState, setConfirmedState] = useState<ReturnType<typeof approvalSnapshot> | null>(null);
  const [comments, setComments] = useState<Map<string, string>>(new Map());
  const [commentVersions,setCommentVersions]=useState<Map<string,string>>(new Map());
  const [showRejectDialog, setShowRejectDialog] = useState(false);
  const [rejectReason, setRejectReason] = useState('');
  const [rejectRoute,setRejectRoute]=useState<'analyst'|'supervisor'>('analyst');
  const [correctionTarget, setCorrectionTarget] = useState<ResultWithDetails | null>(null);
  const [correctionReason, setCorrectionReason] = useState('');
  const [confirmedCorrection,setConfirmedCorrection]=useState<{id:string;updatedAt:string;approvedAt:string;reason:string}|null>(null);

  const { data: projects, isLoading: projectsLoading, isError: projectsError } = useProjects();
  const [projectSearch, setProjectSearch] = useState('');
  const visibleProjects = (projects ?? []).filter(p => [p.code,p.title,p.client?.name,p.location].some(value => value?.toLowerCase().includes(projectSearch.toLowerCase())));
  const { data: departments } = useDepartments();
  const [department, setDepartment] = useState('');
  const departmentKey = (row: ResultWithDetails) =>
    row.parameter_config.parameter.department_id || row.parameter_config.parameter.lab_section;

  const sampleQuery = useSamplesByProject(selectedProjectId);
  const samples = sampleQuery.data;
  const validationRules=useValidationRuleConfigs();
  const calculationRules=useCalculationRuleConfigs(false);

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
        .eq('organization_id',scope.orgId!).eq('project_id',selectedProjectId).neq('status','cancelled').order('id').range(from,to));
      const ids=projectSamples.map(s=>s.id);
      const rows:ResultWithDetails[]=[];
      for(let i=0;i<ids.length;i+=50) {
        const chunk=await readReportPages((from,to)=>supabase.from('results')
          .select('id,sample_id,entered_value,entered_unit,qualifier,canonical_value,canonical_unit,is_below_mdl,status,analyst_notes,submission_warning_explanation,draft_handover_history,analysis_date,batch_id,instrument_id,rejection_reason,entered_by,reviewed_by,updated_at,approved_at,is_calculated,calculation_provenance_id,parameter_config:parameter_configs(id,mdl,loq,matrix,canonical_unit,decimal_places,significant_figures,allowed_units,report_below_mdl_as,report_below_loq_as,loq_reporting_reference,parameter:parameters(id,name,abbreviation,analyte_group,lab_section,department_id))',{count:'exact'})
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
      // Read only the evidence of the exact visible project revisions. No
      // laboratory-wide profile/validation query or client-authored evidence.
      if(!user?.id) throw new Error('Review identity unavailable');
      const evidenceIds=rows.filter(r=>['pending_review','reviewed','approved'].includes(r.status)).map(r=>r.id);
      const evidence:unknown[]=[];
      for(let i=0;i<evidenceIds.length;i+=200) {
        const {data,error}=await supabase.rpc('review_result_evidence_for_actor',{
          _expected_actor:user.id,_expected_lab:scope.orgId,_project_id:selectedProjectId,_result_ids:evidenceIds.slice(i,i+200),
        });
        if(error || !Array.isArray(data))throw new Error('Review evidence unavailable');
        evidence.push(...data);
      }
      return attachReviewEvidence(rows,evidence);
    },
  });
  const isLoading = query.isLoading || sampleQuery.isLoading;
  const allRows=query.data??[];
  const sampleIds=new Set((samples??[]).map(s=>s.id));
  const unavailable = !scope.enabled || !query.isSuccess || !sampleQuery.isSuccess || query.isError || sampleQuery.isError || allRows.some(r=>!sampleIds.has(r.sample_id));
  const refreshing = query.isFetching || sampleQuery.isFetching;
  const stageRows=unavailable?[]:allRows.filter(r=>r.status===targetStatus);
  const advisoryReady=!!query.isSuccess && !!sampleQuery.isSuccess && validationRules.isSuccess && calculationRules.isSuccess &&
    !query.isError && !sampleQuery.isError && !validationRules.isError && !calculationRules.isError &&
    !validationRules.isFetching && !calculationRules.isFetching && !refreshing;
  const advisories=useMemo(()=>advisoryReady ? sampleReviewAdvisories(query.data??[],samples??[],
    Object.fromEntries((validationRules.data??[]).map(r=>[r.rule_id,r])),
    Object.fromEntries((calculationRules.data??[]).map(r=>[r.rule_id,r]))) : null,
    [advisoryReady,query.data,samples,validationRules.data,calculationRules.data]);
  const groups = new Map<string,string>();
  for (const row of stageRows) {
    const key = departmentKey(row);
    if (groups.has(key)) continue;
    const label = departments?.find(d => d.id === key)?.name ??
      row.parameter_config.parameter.lab_section?.replace(/_/g,' ') ?? key;
    groups.set(key,label);
  }
  const results = department ? stageRows.filter(row => departmentKey(row) === department) : stageRows;
  const eligible=results.filter(r=>canSelectReview(r,targetStatus,user?.id,roles));
  const eligibleIds=new Set(eligible.map(r=>r.id));
  const chosen=selectedVersions(eligible,selected);
  const completeness=unavailable?null:reviewCompleteness(samples??[],allRows,targetStatus);
  const resetSelection=()=>{setSelected(new Map());setComments(new Map());setCommentVersions(new Map());setShowApproveDialog(false);setConfirmedState(null);setShowRejectDialog(false);};
  const toggleSelection=(id:string)=>{
    const row=eligible.find(r=>r.id===id);
    if(!row)return;
    setSelected(prev=>{const next=new Map(prev);if(next.has(id))next.delete(id);else next.set(id,row.updated_at);return next;});
  };

  const toggleGroup = (ids: string[]) => {
    if (refreshing || unavailable) return;
    const group = new Set(ids);
    const rows = eligible.filter(row => group.has(row.id));
    setSelected(previous => {
      const next = new Map(previous);
      const clear = rows.every(row => previous.has(row.id));
      for (const row of rows) {
        if (clear) next.delete(row.id);
        else if (!previous.has(row.id)) next.set(row.id, row.updated_at);
      }
      return next;
    });
  };

  // Clear comments when project changes
  const handleProjectChange = (projectId: string) => {
    setRejectReason('');
    setSelectedProjectId(projectId);
    setDepartment('');
    setCorrectionTarget(null);
    setCorrectionReason('');
    setConfirmedCorrection(null);
    resetSelection();
  };

  const handleCommentChange = (resultId: string, comment: string, revision:string):boolean => {
    const row=eligible.find(r=>r.id===resultId);
    if(comment.trim() && (refreshing || unavailable || !row || row.updated_at!==revision)) {
      toast.error('Result changed. Reload and review before saving feedback.');
      return false;
    }
    setCommentVersions(prev=>{const next=new Map(prev);if(comment.trim())next.set(resultId,revision);else next.delete(resultId);return next;});
    setComments(prev => {
      const next = new Map(prev);
      if (comment.trim()) {
        next.set(resultId, comment);
      } else {
        next.delete(resultId);
      }
      return next;
    });
    return true;
  };

  // Get comment count
  const commentCount = useMemo(() => {
    return Array.from(comments.entries()).filter(([id,c]) => selected.has(id) && c.trim()).length;
  }, [comments, selected]);

  const staleComments=Array.from(selected).some(([id,revision])=>comments.has(id)&&commentVersions.get(id)!==revision);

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
      if(!active.current||!user||!scope.orgId||!canAct||unavailable||refreshing||!chosen?.length||chosen.length>5000) throw new Error('Refresh and select eligible results.');
      if(staleComments)throw new Error('Review changed feedback before deciding.');
      if(action==='approve'&&commentCount)throw new Error('Resolve selected comments before approval.');
      if(action==='reject'&&!rejectReason.trim())throw new Error('Provide rejection reason.');
      if(action==='approve') {
        // Re-read before acting, including unselected rows that determine the
        // completeness statement. The server also checks the confirmed
        // sample/result snapshot while holding the project child-write lock.
        try {
          const [freshRows,freshSamples]=await Promise.all([
            query.refetch({throwOnError:true}),
            sampleQuery.refetch({throwOnError:true}),
          ]);
          if(!active.current || !confirmedState || !freshRows.isSuccess || !freshSamples.isSuccess ||
            !freshRows.data || !freshSamples.data ||
            approvalSnapshot(freshSamples.data,freshRows.data,selected,targetStatus).fingerprint!==confirmedState.fingerprint) {
            throw new Error('Approval snapshot changed');
          }
        } catch {
          throw new Error('Approval confirmation expired');
        }
      }
      const items=chosen.map(r=>({id:r.id,expectedUpdatedAt:r.updated_at,
        ...(action==='reject'?{reason:formatRejectionReason(rejectReason,comments.get(r.id))}: {})}));
      const args={_expected_actor:user.id,_expected_lab:scope.orgId,_project_id:selectedProjectId,_stage:targetStatus,_items:items};
      if(action==='approve'&&!confirmedState)throw new Error('Approval confirmation expired');
      const {data,error}=action==='approve'
        ? await supabase.rpc('approve_confirmed_review_for_actor',{...args,_snapshot:confirmedState!.serverSnapshot})
        : await supabase.rpc('transition_review_results_for_actor',{...args,_action:targetStatus==='reviewed'&&rejectRoute==='supervisor'?'return_supervisor':'reject'});
      if(error?.code==='PT409'&&action==='approve')throw new Error('Approval confirmation expired');
      if(error?.code==='23514'&&error.message==='Unexplained recorded warnings require QA disposition before approval')throw new Error('QA warning disposition required');
      if(error?.code==='23514'&&error.message==='Configured QC failure blocks batch approval')throw new Error('Configured QC failure');
      if(error)throw error;
      if(data!==items.length)throw new Error('Incomplete acknowledgement');
      return data;
    },
    onSuccess:(count,action)=>{if(!active.current)return;toast.success(`${count} results ${action==='reject'?'returned for revision':targetStatus==='pending_review'?'reviewed':'approved'}`);resetSelection();setRejectReason('');},
    onError:(error)=>{if(active.current){
      if(error instanceof Error && error.message==='Approval confirmation expired'){
        setShowApproveDialog(false);setConfirmedState(null);
        toast.error('Review data changed or could not be refreshed. Review the current results and confirm approval again.');
      }else if(error instanceof Error && error.message==='QA warning disposition required'){
        setShowApproveDialog(false);setConfirmedState(null);
        toast.error('A recorded warning was not explained at submission. Acknowledge it with a reason in Validations or return the result for correction, then review and confirm again.');
      }else if(error instanceof Error && error.message==='Configured QC failure'){
        setShowApproveDialog(false);setConfirmedState(null);
        toast.error('Configured QC has failed for this analytical batch. Review the blank, duplicate or spike evidence and resolve the failure before confirming approval again.');
      }else toast.error('Review batch failed or acknowledgement was lost. Refresh and verify before retrying.');
    }},
    onSettled:()=>{running.current=false;for(const key of ['review-queue','results','samples','sample','dashboard-exact-counts','sample-progress','project-samples-progress','releasable-projects','project-report','all-validations','duplicate-qc'])queryClient.invalidateQueries({queryKey:[key]});},
  });
  const project = projects?.find(p => p.id === selectedProjectId);
  const canCorrect = isQaOfficer && project?.status === 'active' && !project.results_issued_date && !unavailable;
  const correctionCandidates = canCorrect ? allRows.filter(r => r.status === 'approved' && r.approved_at &&
    (!r.is_calculated || !!r.calculation_provenance_id) && r.entered_by && r.entered_by !== user?.id &&
    samples?.some(s => s.id === r.sample_id && s.status !== 'released')) : [];
  const currentCorrection = correctionCandidates.find(r => r.id === correctionTarget?.id);
  const correctionReady = !!correctionTarget && !!currentCorrection &&
    currentCorrection.updated_at === correctionTarget.updated_at &&
    currentCorrection.approved_at === correctionTarget.approved_at &&
    !!correctionTarget.approved_at && !!correctionReason.trim() && correctionReason.trim().length <= 2000 &&
    !refreshing && !transition.isPending;
  const correctionConfirmed = !!confirmedCorrection && !!correctionTarget &&
    confirmedCorrection.id===correctionTarget.id && confirmedCorrection.updatedAt===correctionTarget.updated_at &&
    confirmedCorrection.approvedAt===correctionTarget.approved_at && confirmedCorrection.reason===correctionReason.trim();
  const correction = useMutation({
    mutationFn: async () => {
      if (!active.current || !correctionReady || !correctionConfirmed || !correctionTarget?.approved_at || !user || !scope.orgId) throw new Error('Refresh and select an eligible approval.');
      const { error } = await supabase.rpc('reopen_approval_for_actor', {
        _expected_actor:user.id,_expected_lab:scope.orgId,
        _project_id: selectedProjectId, _result_id: correctionTarget.id,
        _expected_updated_at: correctionTarget.updated_at, _expected_approved_at: correctionTarget.approved_at,
        _reason: correctionReason.trim(),
      });
      if (error) throw error;
    },
    onSuccess: () => {
      if(!active.current)return;
      setCorrectionTarget(null); setCorrectionReason(''); setConfirmedCorrection(null); resetSelection();
      toast.success('Returned to the original analyst for correction and independent re-approval.');
    },
    onError: () => {if(active.current){setConfirmedCorrection(null);toast.error('Correction was blocked or acknowledgement was lost. Refresh and verify before retrying.');}},
    onSettled: () => {
      running.current=false;
      for (const key of ['review-queue','results','samples','sample','dashboard-exact-counts','sample-progress','project-samples-progress','releasable-projects','project-report','all-validations','duplicate-qc','notifications'])
        queryClient.invalidateQueries({queryKey:[key]});
    },
  });
  const isPending=transition.isPending||correction.isPending;
  const actionDisabled=isPending||refreshing||unavailable||!chosen?.length||chosen.length>5000||staleComments;
  const handleApproveAll=()=>{
    if(actionDisabled||commentCount)return;
    try {
      setConfirmedState(approvalSnapshot(samples??[],allRows,selected,targetStatus));
      setShowApproveDialog(true);
    } catch {
      toast.error('Complete review data could not be verified. Refresh before approving.');
    }
  };
  const runTransition=(action:'approve'|'reject')=>{
    if(!active.current||running.current||actionDisabled||(action==='approve'?commentCount>0:!rejectReason.trim()))return;
    running.current=true;transition.mutate(action);
  };
  const handleRejectAll=()=>runTransition('reject');
  const requestCorrection=()=>{
    if(!correctionReady||isPending||!correctionTarget?.approved_at)return;
    setConfirmedCorrection({id:correctionTarget.id,updatedAt:correctionTarget.updated_at,approvedAt:correctionTarget.approved_at,reason:correctionReason.trim()});
  };
  const runCorrection=()=>{
    if(!active.current||running.current||isPending||!correctionReady||!correctionConfirmed)return;
    running.current=true;correction.mutate();
  };

  return (
    <>
      <div className="lab-workspace">
        <WorkspaceHeading title="Review & Approval" description="Review analytical results, record feedback and authorize at the appropriate stage."/>
        {/* Project Filter */}
        <div className="lab-section-card workspace-context">
          <div className="flex items-center gap-2 flex-wrap">
            <Filter className="w-4 h-4 text-muted-foreground" />
            <label className="text-sm font-medium text-muted-foreground">Project:</label>
            <Select value={selectedProjectId} onValueChange={handleProjectChange} disabled={isPending}>
              <SelectTrigger aria-label="Project" className="w-[min(400px,65vw)]">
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

          {selectedProjectId && <Button variant="outline" size="sm" disabled={isPending} onClick={() => handleProjectChange('')}>All projects</Button>}
          {selectedProjectId && (groups.size > 1 || department) && (
            <label className="flex items-center gap-2 text-sm">Department
              <select className="rounded-md border bg-card p-2 max-w-56" value={department}
                disabled={isPending || !!selected.size}
                onChange={e => {setDepartment(e.target.value); setRejectReason('');}}>
                <option value="">All departments</option>
                {Array.from(groups, ([key,label]) => <option key={key} value={key}>{label}</option>)}
              </select>
            </label>
          )}
        </div>
        {selectedProjectId && !unavailable && !isLoading && <MetricStrip label="Current review stage" metrics={[
          {label: targetStatus === 'pending_review' ? 'Pending supervisor review' : 'Pending QA approval', value: results.length, detail: department ? 'Selected department' : 'All visible departments'},
          {label: 'Eligible to authorize', value: canAct ? eligible.length : 'Read-only'},
          {label: 'Selected results', value: selected.size},
          {label: 'Complete samples', value: completeness?.complete ?? '—', detail: 'At this review stage, not release'},
        ]}/>}
        {(isLabSupervisor || isAdmin) && selectedProjectId && (
          <Tabs value={activeTab} onValueChange={(v) => {
            if(isPending)return;
            setDepartment('');
            setRejectReason('');
            setActiveTab(v as typeof activeTab);
            resetSelection();
          }}>
            <TabsList className="workspace-tabs flex w-full">
              <TabsTrigger value="pending_review" className="gap-2">Pending Review</TabsTrigger>
              <TabsTrigger value="reviewed" className="gap-2">Reviewed (QA Pending)</TabsTrigger>
            </TabsList>
          </Tabs>
        )}
        {selectedProjectId && <div className="flex flex-wrap items-center justify-end gap-2">
          {/* Action Buttons */}
          {canAct && selectedProjectId && results && results.length > 0 && (
            <div className="flex items-center gap-2 flex-wrap">
              <Button variant="outline" disabled={isPending||refreshing||!eligible.length||eligible.length>5000} onClick={()=>setSelected(new Map(eligible.map(r=>[r.id,r.updated_at])))}>Select eligible ({eligible.length})</Button>
              <Button variant="ghost" disabled={isPending||!selected.size} onClick={()=>setSelected(new Map())}>Clear ({selected.size})</Button>
              {!chosen && <span role="alert" className="text-destructive text-sm">Selection changed. Clear and reselect.</span>}
              {staleComments&&<span role="alert" className="text-destructive text-sm">Feedback belongs to an earlier result revision. Open the affected cell, review and replace or clear the draft.</span>}
              {commentCount > 0 && (
                <Badge variant="secondary" className="gap-1 mr-2">
                  <MessageSquare className="w-3 h-3" />
                  {commentCount} comments
                </Badge>
              )}
              <Button
                variant="destructive"
                onClick={() => {setRejectRoute('analyst');setShowRejectDialog(true);}}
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
        </div>}

        {!canAct && selectedProjectId && <p className="text-sm text-muted-foreground">Read-only review stage. An assigned supervisor or QA officer must authorize results at the appropriate stage.</p>}
        {/* Review Grid */}
        {!selectedProjectId ? (
          <div className="lab-section-card">
            <RegisterHeader title="Projects for review" count={projectsError || projectsLoading ? undefined : `${visibleProjects.length} visible projects`}>
              <Input aria-label="Search review projects" placeholder="Search by project, code or client" value={projectSearch} onChange={e => setProjectSearch(e.target.value)} className="max-w-sm"/>
            </RegisterHeader>
            {projectsLoading ? <p className="p-4 text-sm text-muted-foreground">Loading projects…</p> : projectsError ? <p role="alert" className="p-4 text-destructive">Projects unavailable. Refresh before review.</p> : <Table className="workspace-register-table">
              <TableHeader><TableRow><TableHead>Project</TableHead><TableHead>Client / location</TableHead><TableHead>Project status</TableHead><TableHead className="text-right">Review</TableHead></TableRow></TableHeader>
              <TableBody>{visibleProjects.map(p => <TableRow key={p.id}>
                <TableCell><span className="font-medium">{p.title}</span><span className="workspace-secondary">{p.code}</span></TableCell>
                <TableCell>{p.client?.name || '—'}<span className="workspace-secondary">{p.location || '—'}</span></TableCell>
                <TableCell className="capitalize">{p.status}</TableCell><TableCell className="text-right"><Button size="sm" variant="outline" onClick={() => handleProjectChange(p.id)}>Open review</Button></TableCell>
              </TableRow>)}{!visibleProjects.length && <TableRow><TableCell colSpan={4} className="text-center text-muted-foreground">No projects match your search.</TableCell></TableRow>}</TableBody>
            </Table>}
          </div>
        ) : isLoading ? (
          <div className="flex items-center justify-center h-64">
            <Loader2 className="w-8 h-8 animate-spin text-primary" />
          </div>
        ) : unavailable ? (
          <p role="alert" className="text-destructive">Complete review data and evidence could not be verified. Reload before acting.</p>
        ) : (
          <ReviewGrid
            key={JSON.stringify([selectedProjectId, targetStatus, department])}
            projectId={selectedProjectId}
            samples={samples || []}
            results={results || []}
            advisories={advisories}
            isLoading={isLoading}
            comments={comments}
            commentVersions={commentVersions}
            onCommentChange={handleCommentChange}
            selectedIds={new Set(selected.keys())}
            eligibleIds={eligibleIds}
            onToggleSelection={toggleSelection}
            onToggleGroup={toggleGroup}
            selectionDisabled={isPending||refreshing||!canAct}
          />
        )}

        {project?.status==='completed'&&user?.id&&profile?.organization_id&&(isLabSupervisor||isQaOfficer)&&
          <AnalyticalAmendmentReview key={JSON.stringify([user.id,profile.organization_id,selectedProjectId])}
           actor={user.id} lab={profile.organization_id} projectId={selectedProjectId}/>}
        {canCorrect && <section className="lab-section-card p-4 space-y-3">
          <h3 className="font-semibold">Correct an approved result before release</h3>
          <p className="text-sm text-muted-foreground">QA may return an eligible measured or verified calculated result to its original analyst. A reopened calculation is cleared and must be calculated again; manual replacement is prohibited. The prior approval is retained; the result must be reviewed and approved again. Released projects cannot be reopened. Persisted dependent calculations will be invalidated and must be recalculated; unverified legacy dependencies may block correction.</p>
          <label htmlFor="approved-correction-result" className="text-sm font-medium">Approved result</label>
          <select id="approved-correction-result" className="block w-full rounded border bg-background p-2 text-sm"
            value={correctionTarget?.id ?? ''} disabled={isPending || refreshing}
            onChange={e => {setCorrectionTarget(correctionCandidates.find(r => r.id === e.target.value) ?? null);setCorrectionReason('');}}>
            <option value="">Select an eligible approval</option>
            {correctionCandidates.map(r => <option key={r.id} value={r.id}>
              {samples?.find(s => s.id === r.sample_id)?.sample_id} — {r.parameter_config.parameter.name} {r.is_calculated ? '(calculated)' : '(measured)'}: {r.entered_value} {r.entered_unit || 'unit not recorded'}
            </option>)}
          </select>
          {correctionTarget && <>
            <label htmlFor="approved-correction-reason" className="text-sm font-medium">Reason for correction (required)</label>
            <Textarea id="approved-correction-reason" value={correctionReason} maxLength={2000}
              disabled={isPending} onChange={e => setCorrectionReason(e.target.value)} />
            {!currentCorrection || currentCorrection.updated_at !== correctionTarget.updated_at || currentCorrection.approved_at !== correctionTarget.approved_at
              ? <p role="alert" className="text-sm text-destructive">Approval changed. Select it again after refreshing.</p> : null}
            <Button variant="destructive" disabled={isPending || !correctionReady} onClick={requestCorrection}>
              Return approval for correction
            </Button>
          </>}
          {!correctionCandidates.length && <p className="text-sm text-muted-foreground">No eligible approved results.</p>}
        </section>}

        <AlertDialog open={!!confirmedCorrection} onOpenChange={open=>{if(!open&&!running.current)setConfirmedCorrection(null);}}>
          <AlertDialogContent>
            <AlertDialogHeader>
              <AlertDialogTitle>Confirm return for correction</AlertDialogTitle>
              <AlertDialogDescription>Return {samples?.find(s=>s.id===correctionTarget?.sample_id)?.sample_id} — {correctionTarget?.parameter_config.parameter.name} to its original analyst? The original approval will be retained; dependent calculations may be invalidated and independent re-approval is required.</AlertDialogDescription>
            </AlertDialogHeader>
            <p className="whitespace-pre-wrap break-words text-sm">Reason: {confirmedCorrection?.reason}</p>
            {(!correctionReady||!correctionConfirmed)&&<p role="alert" className="text-sm text-destructive">Approval or reason changed. Cancel and select the current approval again.</p>}
            <AlertDialogFooter>
              <AlertDialogCancel disabled={isPending}>Cancel</AlertDialogCancel>
              <AlertDialogAction className="bg-destructive text-destructive-foreground" disabled={isPending||!correctionReady||!correctionConfirmed} onClick={event=>{event.preventDefault();runCorrection();}}>Confirm return</AlertDialogAction>
            </AlertDialogFooter>
          </AlertDialogContent>
        </AlertDialog>

        <AlertDialog open={showApproveDialog} onOpenChange={setShowApproveDialog}>
          <AlertDialogContent>
            <AlertDialogHeader>
              <AlertDialogTitle>Confirm selected results</AlertDialogTitle>
              <AlertDialogDescription>Authorize {confirmedState?.count??0} selected results. Project readiness for this stage: {confirmedState?.complete??0} complete samples, {confirmedState?.incomplete??0} incomplete samples. This is not project release.</AlertDialogDescription>
            </AlertDialogHeader>
            <AlertDialogFooter>
              <AlertDialogCancel>Cancel</AlertDialogCancel>
              <AlertDialogAction disabled={actionDisabled||commentCount>0||!confirmedState} onClick={()=>runTransition('approve')}>Confirm approval</AlertDialogAction>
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
                This will return {chosen?.length??0} selected results {targetStatus==='reviewed'&&rejectRoute==='supervisor'?'to the assigned supervisor for renewed review, without editing values.':'to the analyst for correction and renewed review.'}
                {commentCount > 0 && (
                  <span className="block mt-2 text-warning">
                    Your {commentCount} individual comments will be included with each affected result.
                  </span>
                )}
              </AlertDialogDescription>
            </AlertDialogHeader>

            <div className="space-y-4">
              {targetStatus==='reviewed'&&<fieldset className="space-y-2">
                <legend className="text-sm font-medium">Reason category and return stage</legend>
                <label className="flex items-center gap-2 text-sm"><input type="radio" name="reject-route" checked={rejectRoute==='analyst'} onChange={()=>setRejectRoute('analyst')}/> Analytical error - analyst correction</label>
                <label className="flex items-center gap-2 text-sm"><input type="radio" name="reject-route" checked={rejectRoute==='supervisor'} onChange={()=>setRejectRoute('supervisor')}/> Review deficiency - supervisor review</label>
              </fieldset>}
              <div>
                <label className="text-sm font-medium">General Rejection Reason:</label>
                <Textarea
                  aria-label="General rejection reason"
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
