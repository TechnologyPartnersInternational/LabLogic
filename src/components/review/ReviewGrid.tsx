import {DraftHandoverHistory} from '@/components/results/DraftHandoverHistory';
import {readSubmissionWarningEvidence} from '@/lib/submissionWarnings';
import { formatLabTimestamp } from '@/lib/labDates';
import { flagResolutionLabel } from '@/lib/recordedValidationFlags';
import { useState, useMemo, useRef } from 'react';
import { cn } from '@/lib/utils';
import { Badge } from '@/components/ui/badge';
import { Textarea } from '@/components/ui/textarea';
import { Button } from '@/components/ui/button';
import { 
  Popover,
  PopoverContent,
  PopoverTrigger,
} from '@/components/ui/popover';
import { 
  AlertTriangle, 
  Info, 
  MessageSquare,
  Save
} from 'lucide-react';
import { Skeleton } from '@/components/ui/skeleton';
import { ChemicalFormula } from '@/components/ui/chemical-formula';
import { toast } from 'sonner';
import type { Database } from '@/integrations/supabase/types';
import type { ReviewEvidence } from '@/lib/reviewEvidence';
import type { ValidationResult } from '@/lib/scientificValidation';
import { ResultFeedbackHistory } from '@/components/results/ResultFeedbackHistory';
import { reviewGridPage } from '@/lib/reviewBatch';
import { currentReportingPreview } from '@/lib/reportValue';

type ResultStatus = Database['public']['Enums']['result_status'];

interface ResultWithDetails {
  id: string;
  sample_id: string;
  entered_value: string | null;
  entered_unit: string | null;
  qualifier: string | null;
  entered_by: string | null;
  is_calculated: boolean;
  evidence?: ReviewEvidence;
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
  updated_at: string;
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
    canonical_unit: string;
    parameter: {
      id: string;
      name: string;
      abbreviation: string;
      lab_section: string;
    };
  };
}

interface Sample {
  id: string;
  sample_id: string;
  matrix: string;
}

export interface ReviewComment {
  resultId: string;
  sampleId: string;
  parameterName: string;
  comment: string;
}

interface ReviewGridProps {
  projectId: string;
  samples: Sample[];
  results: ResultWithDetails[];
  advisories: ReadonlyMap<string,ValidationResult[]> | null;
  isLoading: boolean;
  comments: Map<string, string>;
  commentVersions: ReadonlyMap<string,string>;
  onCommentChange: (resultId: string, comment: string, revision:string) => boolean;
  selectedIds?: ReadonlySet<string>;
  eligibleIds?: ReadonlySet<string>;
  onToggleSelection?: (id:string)=>void;
  onToggleGroup?: (ids: string[]) => void;
  selectionDisabled?: boolean;
}

export function ReviewGrid({ 
  projectId,
  samples, 
  results,
  advisories,
  isLoading,
  comments, commentVersions,
  onCommentChange, selectedIds, eligibleIds, onToggleSelection, onToggleGroup, selectionDisabled,
}: ReviewGridProps) {
  const [activePopover, setActivePopover] = useState<string | null>(null);
  // Radix closes and restores focus asynchronously. A prior cell must not
  // close a newly opened cell or steal its focus after a quick switch.
  const activePopoverRef = useRef<string | null>(null);
  const closePopover = (resultId: string) => {
    if (activePopoverRef.current !== resultId) return;
    activePopoverRef.current = null;
    setActivePopover(null);
  };
  const [tempComment, setTempComment] = useState('');
  const [tempRevision,setTempRevision]=useState('');
  const [samplePage, setSamplePage] = useState(0);

  // Build results map: sample_id -> parameter_config_id -> result
  const resultsMap = useMemo(() => {
    const map = new Map<string, Map<string, ResultWithDetails>>();
    results.forEach((result) => {
      if (!map.has(result.sample_id)) {
        map.set(result.sample_id, new Map());
      }
      map.get(result.sample_id)!.set(result.parameter_config.id, result);
    });
    return map;
  }, [results]);

  const columnRows = useMemo(() => {
    const columns = new Map<string, ResultWithDetails[]>();
    for (const row of results) {
      const key = row.parameter_config.id;
      const group = columns.get(key);
      if (group) group.push(row);
      else columns.set(key, [row]);
    }
    return columns;
  }, [results]);

  // Get unique parameter configs from results
  const parameterColumns = useMemo(() => {
    const uniqueParams = new Map<string, { 
      configId: string;
      paramId: string;
      abbreviation: string; 
      name: string;
      unit: string;
    }>();
    
    results.forEach(result => {
      const config = result.parameter_config;
      if (config && !uniqueParams.has(config.id)) {
        uniqueParams.set(config.id, {
          configId: config.id,
          paramId: config.parameter.id,
          abbreviation: config.parameter.abbreviation,
          name: config.parameter.name,
          unit: config.canonical_unit,
        });
      }
    });
    
    return Array.from(uniqueParams.values());
  }, [results]);

  // Filter samples that have results
  const samplesWithResults = useMemo(() => {
    return samples.filter(sample => resultsMap.has(sample.id));
  }, [samples, resultsMap]);

  const page = reviewGridPage(samplesWithResults, parameterColumns.length, samplePage);
  const navigatePage = (next: number) => {
    activePopoverRef.current = null;
    setActivePopover(null);
    setTempComment('');
    setTempRevision('');
    setSamplePage(next);
  };

  const handleOpenPopover = (resultId: string, revision:string) => {
    activePopoverRef.current = resultId;
    setActivePopover(resultId);
    setTempRevision(revision);
    setTempComment(commentVersions.get(resultId)===revision?comments.get(resultId)||'':'');
  };

  const handleSaveComment = (resultId: string) => {
    if(activePopoverRef.current!==resultId || !onCommentChange(resultId, tempComment,tempRevision))return;
    closePopover(resultId);
    if (tempComment.trim()) {
      toast.success('Draft added. Select the result and reject to send feedback.');
    }
  };

  const handleClearComment = (resultId: string) => {
    if(activePopoverRef.current!==resultId)return;
    setTempComment('');
    onCommentChange(resultId, '',tempRevision);
    closePopover(resultId);
  };

  if (isLoading) {
    return (
      <div className="p-4 space-y-2">
        <Skeleton className="h-10 w-full" />
        <Skeleton className="h-10 w-full" />
        <Skeleton className="h-10 w-full" />
      </div>
    );
  }

  if (samplesWithResults.length === 0) {
    return (
      <div className="p-12 text-center text-muted-foreground">
        <Info className="w-8 h-8 mx-auto mb-3 opacity-50" />
        <p className="text-lg font-medium">No results pending review</p>
        <p className="text-sm">Results submitted for review will appear here</p>
      </div>
    );
  }

  const commentCount = results.filter(row => comments.get(row.id)?.trim()).length;
  const groupControl = (rows: ResultWithDetails[], label: string) => {
    const eligible = rows.filter(row => eligibleIds?.has(row.id));
    if (!onToggleGroup || !eligible.length) return null;
    const count = eligible.filter(row => selectedIds?.has(row.id)).length;
    return <input type="checkbox" aria-label={label} disabled={selectionDisabled}
      checked={count === eligible.length}
      ref={element => { if (element) element.indeterminate = count > 0 && count < eligible.length; }}
      onChange={() => onToggleGroup(eligible.map(row => row.id))} />;
  };

  return (
    <div className="space-y-4">
      {/* Stats */}
      <div className="flex items-center gap-2">
        <Badge variant="outline" className="gap-1">
          <Info className="w-3 h-3 text-info" />
          {samplesWithResults.length} samples
        </Badge>
        <Badge variant="outline" className="gap-1">
          <Info className="w-3 h-3 text-info" />
          {results.length} results
        </Badge>
        {commentCount > 0 && (
          <Badge variant="secondary" className="gap-1">
            <MessageSquare className="w-3 h-3" />
            {commentCount} comments
          </Badge>
        )}
      </div>

      {/* Legend */}
      <div className="flex flex-wrap items-center gap-4 text-sm">
        <span className="flex items-center gap-1.5">
          <span className="w-3 h-3 rounded bg-info/20 border border-info/40"></span>
          Below MDL
        </span>
        <span className="flex items-center gap-1.5">
          <span className="w-3 h-3 rounded bg-warning/20 border border-warning/40"></span>
          Has Comment
        </span>
        <span className="flex items-center gap-1.5">
          <MessageSquare className="w-3 h-3 text-muted-foreground" />
          Click a value for analyst, limits, calculation evidence, validation and feedback. Column selection includes eligible results across all sample pages in the current department filter.
        </span>
        <span className="text-muted-foreground">Scientific checks are current sample-level advisories, not approval clearance.</span>
      </div>

      {page.pageCount > 1 && <nav aria-label="Review sample pages" className="flex flex-wrap items-center justify-between gap-2 text-sm">
        <span role="status">Showing samples {page.start+1}–{page.end} of {samplesWithResults.length} · Page {page.page+1} of {page.pageCount}</span>
        <div className="flex items-center gap-2">
          <Button variant="outline" size="sm" disabled={page.page===0 || !!activePopover} onClick={()=>navigatePage(page.page-1)}>Previous samples</Button>
          <Button variant="outline" size="sm" disabled={page.page===page.pageCount-1 || !!activePopover} onClick={()=>navigatePage(page.page+1)}>Next samples</Button>
        </div>
        <p className="basis-full text-xs text-muted-foreground">Selection and saved feedback are retained across pages. Approval confirmation covers the whole selected batch, not only this page.</p>
      </nav>}

      {/* Data Grid */}
      <div className="lab-section-card overflow-hidden">
        <div className="overflow-auto max-h-[60vh]">
          <table aria-label="Project results" className="data-grid review-matrix">
            <thead>
              <tr>
                <th className="sticky left-0 z-10 bg-[hsl(var(--table-header))] min-w-[140px]">
                  Sample ID
                </th>
                <th className="min-w-[80px]">Matrix</th>
                {parameterColumns.map(col => (
                  <th key={col.configId} className="text-center min-w-[100px]">
                    <div className="flex flex-col items-center gap-0.5">
                      <div className="flex items-center gap-2" title={col.name}>
                        {groupControl(columnRows.get(col.configId) ?? [], 'Select column '+col.name)}
                        <ChemicalFormula formula={col.abbreviation} />
                      </div>
                      <span className="text-[10px] font-normal text-muted-foreground">
                        (configured: {col.unit})
                      </span>
                    </div>
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {page.rows.map(sample => {
                const sampleResultsMap = resultsMap.get(sample.id);
                
                return (
                  <tr key={sample.id}>
                    <td className="sticky left-0 z-10 bg-card font-medium">
                      <span className="flex items-center gap-2">
                        {groupControl(Array.from(sampleResultsMap?.values() ?? []), 'Select row '+sample.sample_id)}
                        {sample.sample_id}
                      </span>
                    </td>
                    <td className="text-center text-xs text-muted-foreground capitalize">
                      {sample.matrix}
                      <div className="mt-1 normal-case">{advisories===null?'Advisories unavailable':(advisories.get(sample.id)?.length??0)>0?
                        <span className="text-warning">{advisories.get(sample.id)?.length} advisory flags</span>:'No advisory flags returned'}</div>
                    </td>
                    {parameterColumns.map(col => {
                      const result = sampleResultsMap?.get(col.configId);
                      
                      if (!result) {
                        return (
                          <td key={col.configId} className="p-1">
                            <div className="h-8 flex items-center justify-center text-xs text-muted-foreground">
                              —
                            </div>
                          </td>
                        );
                      }
                      
                      const isBelowMdl = result.is_below_mdl;
                      const hasComment = !!comments.get(result.id)?.trim();
                      const e=result.evidence;
                      const actualUnit=result.entered_unit || (result.entered_value ? 'unit not recorded' : '');
                      const reportPreview = result.status === 'pending_review' || result.status === 'reviewed'
                        ? currentReportingPreview(result, result.parameter_config) : null;
                      
                      return (
                        <td key={col.configId} className="p-1">
                          <div className="flex items-center gap-1">
                          {onToggleSelection && <label className="flex items-center gap-1 text-xs text-muted-foreground">
                            <input type="checkbox" aria-label={`Select ${sample.sample_id} / ${col.name}`} checked={!!selectedIds?.has(result.id)&&!!eligibleIds?.has(result.id)} disabled={selectionDisabled||!eligibleIds?.has(result.id)} onChange={()=>onToggleSelection(result.id)}/>
                          </label>}
                          <Popover 
                            open={activePopover === result.id} 
                            onOpenChange={(open) => {
                              if (open) {
                                handleOpenPopover(result.id,result.updated_at);
                              } else {
                                closePopover(result.id);
                              }
                            }}
                          >
                            <PopoverTrigger asChild>
                              <button
                                aria-label={`${sample.sample_id} · ${col.name} · ${result.entered_value || 'No value'} · Feedback`}
                                className={cn(
                                  'w-full min-h-12 px-2 py-1 text-center text-sm rounded border transition-all',
                                  'hover:ring-2 hover:ring-primary/50 cursor-pointer',
                                  isBelowMdl && !hasComment && 'bg-info/10 text-info border-info/30',
                                  hasComment && 'bg-warning/10 border-warning/50 ring-1 ring-warning/30',
                                  !isBelowMdl && !hasComment && 'bg-card border-border',
                                  'relative'
                                )}
                              >
                                <span className="block">{result.entered_value || '-'} {actualUnit}</span>
                                {reportPreview !== null && reportPreview !== result.entered_value && <span className="block text-[10px] text-muted-foreground">Report preview: {reportPreview} {result.canonical_unit}</span>}
                                <span className="block text-[10px] font-medium">{result.is_calculated?'Calculated':'Measured'}{e?.flag_count?` · ${e.flag_count} recorded flag(s)`:''}</span>
                                {(result.analyst_notes || result.rejection_reason || result.submission_warning_explanation || hasComment) && (
                                  <MessageSquare aria-label="Has comment" 
                                    className={cn(
                                      'w-3 h-3 absolute right-1 top-1/2 -translate-y-1/2',
                                      hasComment ? 'text-warning' : 'text-muted-foreground'
                                    )} 
                                  />
                                )}
                              </button>
                            </PopoverTrigger>
                            <PopoverContent className="w-[min(26rem,90vw)] max-h-[70vh] overflow-y-auto" align="center"
                              onCloseAutoFocus={event=>{
                                if(activePopoverRef.current!==null && activePopoverRef.current!==result.id)event.preventDefault();
                              }}>
                              <div className="space-y-3">
                                <div className="flex items-center justify-between">
                                  <div>
                                    <p className="font-medium">{col.name}</p>
                                    <p className="text-sm text-muted-foreground">
                                      {sample.sample_id}
                                    </p>
                                  </div>
                                  <Badge variant={isBelowMdl ? 'secondary' : 'outline'}>
                                    {result.entered_value} {actualUnit}
                                  </Badge>
                                </div>
                                
                                <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-xs">
                                  <dt>Source</dt><dd>{result.is_calculated?'Calculated':'Measured'}</dd>
                                  <dt>Analyst (current name)</dt><dd>{e?.analyst_name||'Name unavailable'}{result.entered_by&&<span className="block break-all text-muted-foreground">Recorded actor: {result.entered_by}</span>}</dd>
                                  <dt>Stored canonical value (not a reporting decision)</dt><dd>{result.canonical_value===null?'Not recorded':String(result.canonical_value)} {result.canonical_unit||''}</dd>
                                  <dt>Qualifier</dt><dd>{result.qualifier||'None recorded'}</dd>
                                  <dt>MDL / LOQ</dt><dd>{result.parameter_config.mdl} / {result.parameter_config.loq} {col.unit}</dd>
                                </dl>
                                {result.is_calculated && <section className="rounded border p-2 text-xs space-y-1">
                                  <p className="font-medium">Authoritative calculation evidence</p>
                                  {e?.proof ? <>
                                    <p>{e.proof.rule_id} · {e.proof.formula_version}</p>
                                    <p>Output: {e.proof.output_value} {e.proof.output_unit}</p>
                                    <p>Calculated at: {e.proof.calculated_at}</p>
                                    <p className="break-all text-muted-foreground">Evidence ID: {e.proof.id}</p>
                                    <p className="font-medium">Retained approved inputs</p>
                                    {e.proof.inputs.map(i=><div key={i.result_id} className="border-t pt-1">
                                      <p>{i.parameter||'Unnamed input'}: {i.value??'Not recorded'} {i.unit||''}</p>
                                      <p className="text-muted-foreground">Approved: {formatLabTimestamp(i.approved_at)}</p>
                                    </div>)}
                                  </> : <p>Current calculation proof unavailable to this session.</p>}
                                </section>}
                                <section className="rounded border p-2 text-xs space-y-1">
                                  <p className="font-medium">Recorded result validation flags</p>
                                  {!e ? <p>Evidence unavailable.</p> : e.flag_count===0 ? <p>No recorded flags (not validation clearance).</p> : <>
                                    {e.flags.map(f=><div key={f.id} className="border-b pb-1 last:border-0">
                                      <p className="font-medium">{f.severity} · {f.code} · {flagResolutionLabel(f,result.updated_at)}</p>
                                      <p>{f.message}</p>
                                      {f.reason&&<p>Recorded reason: {f.reason}</p>}
                                      {f.resolved_at&&<p>Recorded resolution: {formatLabTimestamp(f.resolved_at)} · {f.resolved_by_name??f.resolved_by??'Name not recorded'}</p>}
                                      {f.resolved_result_updated_at&&<p>Acknowledged revision: {formatLabTimestamp(f.resolved_result_updated_at)}</p>}
                                    </div>)}
                                    {e.flag_count>e.flags.length&&<p>Showing latest {e.flags.length} of {e.flag_count} records; review the remaining history separately.</p>}
                                  </>}
                                </section>
                                <section className="rounded border p-2 text-xs space-y-1">
                                  <p className="font-medium">Current sample scientific advisories</p>
                                  {advisories===null?<p>Unavailable; rule settings or current results could not be verified.</p>:
                                    (advisories.get(sample.id)?.length??0)===0?<p>No advisory flags returned for visible inputs. This does not mean every check was applicable.</p>:
                                    advisories.get(sample.id)?.map((v,i)=><div key={v.ruleId+'-'+i} className="border-b pb-1 last:border-0">
                                      <p className="font-medium">{v.severity} · {v.ruleName}</p><p>{v.message}</p><p>{v.expectedRelationship}</p>
                                    </div>)}
                                </section>
                                {result.rejection_reason&&<div className="p-2 rounded bg-warning/10 text-sm">
                                  <p className="text-xs font-medium mb-1">Last recorded return reason</p>
                                  <p className="whitespace-pre-wrap break-words">{result.rejection_reason}</p>
                                </div>}
                                <ResultFeedbackHistory projectId={projectId} resultId={result.id} revision={result.updated_at}/>
                                <div className="text-xs space-y-1">
                                  <p>Analysis date: {result.analysis_date||'Not recorded'}</p>
                                  <p>Batch ID: {result.batch_id||'Not recorded'}</p>
                                  <p>Instrument ID: {result.instrument_id||'Not recorded'}</p>
                                </div>
                                <DraftHandoverHistory value={result.draft_handover_history}/>
                                 {result.submission_warning_explanation!=null&&<WarningExplanationEvidence value={result.submission_warning_explanation}/>}
                                {result.analyst_notes && (
                                  <div className="p-2 rounded bg-muted text-sm">
                                    <p className="text-xs text-muted-foreground mb-1">Analyst Notes:</p>
                                    {result.analyst_notes}
                                  </div>
                                )}

                                {isBelowMdl && (
                                  <div className="flex items-center gap-2 text-sm text-info">
                                    <AlertTriangle className="w-4 h-4" />
                                    Below MDL ({result.parameter_config.mdl} {col.unit})
                                  </div>
                                )}

                                <div>
                                  <p className="text-xs text-muted-foreground mb-1">Feedback draft · sent with rejection</p>
                                  {hasComment&&commentVersions.get(result.id)!==result.updated_at&&<p role="alert" className="text-warning text-xs">Earlier revision draft (not transferable): {comments.get(result.id)}. Review the current value and write new feedback, or clear the draft.</p>}
                                  <Textarea
                                    aria-label="Feedback draft"
                                    disabled={selectionDisabled || !eligibleIds?.has(result.id) || tempRevision!==result.updated_at}
                                    value={tempComment}
                                    onChange={(e) => setTempComment(e.target.value)}
                                    placeholder="Add a comment for the analyst..."
                                    rows={3}
                                  />
                                </div>

                                <div className="flex gap-2">
                                  <Button
                                    className="flex-1"
                                    size="sm"
                                    disabled={selectionDisabled || !eligibleIds?.has(result.id) || tempRevision!==result.updated_at}
                                    onClick={() => handleSaveComment(result.id)}
                                  >
                                    <Save className="w-4 h-4 mr-1" />
                                    Save draft
                                  </Button>
                                  {(tempComment.trim()||hasComment) && (
                                    <Button
                                      size="sm"
                                      variant="outline"
                                      onClick={() => handleClearComment(result.id)}
                                    >
                                      Clear
                                    </Button>
                                  )}
                                </div>
                              </div>
                            </PopoverContent>
                          </Popover>
                          </div>
                        </td>
                      );
                    })}
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
}

function WarningExplanationEvidence({value}:{value:unknown}){
 const e=readSubmissionWarningEvidence(value);
 if(!e)return <p role="alert" className="text-destructive text-xs">Recorded warning explanation unavailable.</p>;
 return <section className="rounded border p-2 space-y-1 text-xs" aria-label="Analyst warning explanation">
   <p className="font-medium">Analyst warning explanation</p><p className="whitespace-pre-wrap break-words">{e.reason}</p>
   {e.flags.map(f=><p key={f.id}>Recorded warning: {f.code}: {f.message}</p>)}
   {e.advisories.map(v=><p key={v}>Client scientific warning: {v}</p>)}
   <p>Recorded actor: {e.actorId}</p><p>Submitted draft revision: {e.sourceRevision}</p><p>Recorded at: {e.recordedAt}</p>
 </section>;
}
