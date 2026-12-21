import {DraftHandoverHistory} from './DraftHandoverHistory';
import { MetricStrip } from '@/components/workspace/Workspace';
import { matchesDepartment } from '@/lib/accessPolicy';
import { analyticalGridIssue, analyticalReadScope } from '@/lib/analyticalReadScope';
import { canEditAnalystNote, canEditMeasuredDraft } from '@/lib/analystNoteAccess';
import { entryConfigRevision } from '@/lib/entryConfigRevision';
import { draftSaveErrorMessage, UNCONFIRMED_DRAFT_SAVE } from '@/lib/draftSaveError';
import { DraftSaveRecovery } from './DraftSaveRecovery';
import type { DraftSaveAttempt } from '@/lib/draftSaveRecovery';
import { AnalystNoteEditor } from './AnalystNoteEditor';
import { useState, useMemo, useRef, useLayoutEffect } from 'react';
import type { EntryActivity } from '@/lib/entryExitGuard';
import { parseResultEntryInUnit } from '@/lib/resultEntryParser';
import { alternativeEntryUnits } from '../../../supabase/functions/_shared/entryUnits';
import { currentReportingPreview } from '@/lib/reportValue';
import { cn } from '@/lib/utils';
import { requiresSavedDraftReason, validSavedDraftReason } from '@/lib/savedDraftChange';
import { Textarea } from '@/components/ui/textarea';
import { Input } from '@/components/ui/input';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { 
  Popover,
  PopoverContent,
  PopoverTrigger,
} from '@/components/ui/popover';
import { Save, AlertTriangle, CheckCircle, Info, Loader2, MessageSquare, Calculator } from 'lucide-react';
import { useSamplesByProject } from '@/hooks/useSamples';
import { useResultsByProject, useSaveDraftResults, type Result } from '@/hooks/useResults';
import { useParameterConfigs, type ParameterConfigWithRelations } from '@/hooks/useParameterConfigs';
import { toast } from 'sonner';
import { useAuth } from '@/hooks/useAuth';
import { Skeleton } from '@/components/ui/skeleton';
import { ChemicalFormula } from '@/components/ui/chemical-formula';
import { ScientificValidationPanel } from './ScientificValidationPanel';
import { CalculatedResultsPanel } from './CalculatedResultsPanel';
import { PersistHardnessPanel, isHardnessTarget, isReservedCalculationTarget } from './PersistHardnessPanel';
import { RejectedResultsAlert } from './RejectedResultsAlert';
import { ResultFeedbackHistory } from './ResultFeedbackHistory';
import { useScientificValidation } from '@/hooks/useScientificValidation';
import { useLabCalculations } from '@/hooks/useLabCalculations';
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from '@/components/ui/tooltip';

interface ResultsEntryGridProps {
  labSection: string;
  departmentId?: string;
  analyteGroups: string[];
  projectId: string;
  onActivityChange:(activity:EntryActivity)=>void;
}

export function ResultsEntryGrid(props:ResultsEntryGridProps) {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  if(!scope.enabled)return null;
  // Never expose an earlier identity's unsaved analytical notes or values.
  return <ResultsEntrySession key={JSON.stringify(scope.key)} {...props}/>;
}
function ResultsEntrySession({ labSection, departmentId, analyteGroups, projectId, onActivityChange }: ResultsEntryGridProps) {
  const [entryErrors, setEntryErrors] = useState<string[]>([]);
  const [recovery,setRecovery]=useState<DraftSaveAttempt[]|null>(null);
  const [changeReason,setChangeReason]=useState('');
  const [editedCells, setEditedCells] = useState<Record<string, Record<string, string>>>({});
  const [editedUnits,setEditedUnits]=useState<Record<string,string>>({});
  const [analystResponses, setAnalystResponses] = useState<Record<string, string>>({});
  const [metadataEdits,setMetadataEdits]=useState<Record<string,Partial<Record<'analysis_date'|'batch_id'|'instrument_id',string|null>>>>({});
  
  const { user, roles } = useAuth();
  const samplesQuery = useSamplesByProject(projectId);
  const resultsQuery = useResultsByProject(projectId);
  const configsQuery = useParameterConfigs();
  const { data: samples, isLoading: samplesLoading } = samplesQuery;
  const { data: allResults, isLoading: resultsLoading } = resultsQuery;
  const { data: parameterConfigs } = configsQuery;
  const gridIssue = useMemo(() => allResults && parameterConfigs
    ? analyticalGridIssue(allResults, new Set(parameterConfigs.map(c => c.id))) : null,
    [allResults, parameterConfigs]);
  const dataUnavailable = samplesQuery.isError || resultsQuery.isError || configsQuery.isError || !!gridIssue;
  const updateResults = useSaveDraftResults(projectId);
  const saveLock=useRef(false), active=useRef(false);
  const [savingNow,setSavingNow]=useState(false);
  const saving=savingNow||updateResults.isPending;
  useLayoutEffect(()=>{
    active.current=true;
    return ()=>{active.current=false;onActivityChange({dirty:false,saving:false});};
  },[onActivityChange]);
  // Capture the version when the edit begins; a background refetch cannot silently rebase edits.
  const editVersions = useRef(new Map<string, {resultVersion:string;configVersion:string}>());
  
  function unitFor(result:Result,config:ParameterConfigWithRelations){return editedUnits[result.id]??result.entered_unit??config.canonical_unit;}
  function parseMeasurement(raw:string,result:Result,config:ParameterConfigWithRelations){
    return parseResultEntryInUnit(raw,{type:config.parameter!.result_type,mdl:config.mdl,loq:config.loq,min:config.min_value,max:config.max_value},
      unitFor(result,config),config.canonical_unit,config.allowed_units);
  }
  // Existing calculation/validation hooks accept local edits in canonical units.
  // A selected but not yet re-entered measurement or invalid/censored conversion
  // is withheld rather than interpreted as a number on the wrong basis.
  const canonicalEdits=useMemo(()=>{
    const projected:Record<string,Record<string,string>>={};
    const configs=new Map((parameterConfigs??[]).map(c=>[c.id,c]));
    for(const result of allResults??[]){
      const raw=editedCells[result.sample_id]?.[result.parameter_config_id],chosen=editedUnits[result.id];
      if(raw===undefined&&chosen===undefined)continue;
      const config=configs.get(result.parameter_config_id);
      let value='';
      if(raw!==undefined&&config?.parameter){
        const unit=chosen??result.entered_unit??config.canonical_unit;
        if(unit===config.canonical_unit)value=raw;
        else{
          const parsed=parseResultEntryInUnit(raw,{type:config.parameter.result_type,mdl:config.mdl,loq:config.loq,min:config.min_value,max:config.max_value},unit,config.canonical_unit,config.allowed_units);
          if(parsed.ok&&parsed.value!==null&&!parsed.belowMdl&&!parsed.belowLoq)value=String(parsed.value);
        }
      }
      (projected[result.sample_id]??={})[result.parameter_config_id]=value;
    }
    return projected;
  },[allResults,parameterConfigs,editedCells,editedUnits]);
  // Scientific validation on all project results
  const { validations, warningCount: sciWarningCount, readiness: validationReadiness } = useScientificValidation(allResults || [], undefined, samples, canonicalEdits);

  // Automated calculations
  const { calculatedValues, calculatedBySample, skippedBySample, readiness: calculationReadiness } = useLabCalculations(
    allResults || [],
    undefined,
    canonicalEdits,
    samples,
  );
  // Get unique parameter_config_ids from the results for this category
  const relevantResultsMap = useMemo(() => {
    if (!allResults) return new Map<string, Map<string, Result>>();
    
    // Filter results that match this lab section and analyte groups
    const filtered = allResults.filter((result) => {
      const resultDepartmentId = result.parameter_config?.parameter?.department_id;
      const resultLabSection = result.parameter_config?.parameter?.lab_section;
      const resultAnalyteGroup = result.parameter_config?.parameter?.analyte_group;
      
      const matchesSection = departmentId 
        ? matchesDepartment({ department_id: resultDepartmentId, lab_section: resultLabSection }, departmentId, labSection)
        : resultLabSection === labSection;
        
      return matchesSection && analyteGroups.includes(resultAnalyteGroup || 'Other');
    });
    
    // Build map: sample_id -> parameter_config_id -> result
    const map = new Map<string, Map<string, Result>>();
    filtered.forEach((result) => {
      if (!map.has(result.sample_id)) {
        map.set(result.sample_id, new Map());
      }
      map.get(result.sample_id)!.set(result.parameter_config_id, result);
    });
    
    return map;
  }, [allResults, labSection, departmentId, analyteGroups]);

  // Get unique parameter configs from the filtered results (preserves order and removes duplicates)
  const relevantConfigs = useMemo(() => {
    if (!allResults || !parameterConfigs) return [];
    
    // Get all unique parameter_config_ids from filtered results
    const configIds = new Set<string>();
    allResults.forEach((result) => {
      const resultDepartmentId = result.parameter_config?.parameter?.department_id;
      const resultLabSection = result.parameter_config?.parameter?.lab_section;
      const resultAnalyteGroup = result.parameter_config?.parameter?.analyte_group;
      
      const matchesSection = departmentId 
        ? matchesDepartment({ department_id: resultDepartmentId, lab_section: resultLabSection }, departmentId, labSection)
        : resultLabSection === labSection;
        
      if (matchesSection && analyteGroups.includes(resultAnalyteGroup || 'Other')) {
        configIds.add(result.parameter_config_id);
      }
    });
    
    // Return the full config objects in order
    return parameterConfigs.filter(config => configIds.has(config.id));
  }, [allResults, parameterConfigs, labSection, departmentId, analyteGroups]);

  // Samples that have results for this category
  const samplesWithResults = useMemo(() => {
    if (!samples) return [];
    return samples.filter(sample => relevantResultsMap.has(sample.id));
  }, [samples, relevantResultsMap]);
  
  const handleCellChange = (sampleId: string, configId: string, value: string) => {
    const result = relevantResultsMap.get(sampleId)?.get(configId);
    if (!result || !measuredEditable(result) || saving || saveLock.current || dataUnavailable || !captureEdit(result)) return;
    setEditedCells(prev => ({
      ...prev,
      [sampleId]: {
        ...prev[sampleId],
        [configId]: value,
      },
    }));
  };

  function changeEntryUnit(result:Result,config:ParameterConfigWithRelations,nextUnit:string){
    if(!measuredEditable(result)||saving||saveLock.current||dataUnavailable||!captureEdit(result))return;
    if(nextUnit!==config.canonical_unit&&!alternativeEntryUnits(config.canonical_unit,config.allowed_units).includes(nextUnit))return;
    const raw=editedCells[result.sample_id]?.[config.id];
    if(raw?.trim())return;
    // Never reinterpret a saved or unsaved number when the selected unit changes.
    setEditedCells(prev=>{
      const next={...prev},sampleEdits={...next[result.sample_id]};
      delete sampleEdits[config.id];
      if(Object.keys(sampleEdits).length)next[result.sample_id]=sampleEdits;else delete next[result.sample_id];
      return next;
    });
    setEditedUnits(prev=>{
      const next={...prev};
      if(nextUnit===(result.entered_unit??config.canonical_unit))delete next[result.id];
      else next[result.id]=nextUnit;
      return next;
    });
  }
  const getCellValue = (sampleId: string, configId: string) => {
    // Check if edited
    if (editedCells[sampleId]?.[configId] !== undefined) {
      return editedCells[sampleId][configId];
    }
    // Get from DB data
    const result = relevantResultsMap.get(sampleId)?.get(configId);
    return result&&editedUnits[result.id]!==undefined?'':result?.entered_value || '';
  };

  const isBelowMdl = (sampleId: string, configId: string) => {
    const result = relevantResultsMap.get(sampleId)?.get(configId);
    return result?.is_below_mdl || false;
  };

  const getResultId = (sampleId: string, configId: string) => {
    const result = relevantResultsMap.get(sampleId)?.get(configId);
    return result?.id;
  };

  const getResultConfig = (sampleId: string, configId: string) => {
    const result = relevantResultsMap.get(sampleId)?.get(configId);
    return result?.parameter_config;
  };

  const getResult = (sampleId: string, configId: string) => {
    return relevantResultsMap.get(sampleId)?.get(configId);
  };

  const isRejected = (sampleId: string, configId: string) => {
    const result = relevantResultsMap.get(sampleId)?.get(configId);
    return result?.status === 'draft' && !!result?.rejection_reason;
  };

  // Check if result is editable (only draft status can be edited by analysts)
  const isEditable = (sampleId: string, configId: string) => {
    const result = relevantResultsMap.get(sampleId)?.get(configId);
    return measuredEditable(result);
  };

  const measuredEditable = (result:Result|undefined) => !recovery && !!result && canEditMeasuredDraft(result,user?.id,roles) && !isReservedCalculationTarget(result);
  function captureEdit(result:Result) {
    const config=parameterConfigs?.find(c=>c.id===result.parameter_config_id);
    if(!config?.parameter || !result.updated_at)return false;
    if(!editVersions.current.has(result.id))editVersions.current.set(result.id,{
      resultVersion:result.updated_at,configVersion:entryConfigRevision(config),
    });
    return true;
  }
  function currentEdit(result:Result) {
    const original=editVersions.current.get(result.id);
    const config=parameterConfigs?.find(c=>c.id===result.parameter_config_id);
    return original && config?.parameter && original.resultVersion===result.updated_at &&
      original.configVersion===entryConfigRevision(config) ? original.resultVersion : null;
  }

  const noteEditable = (result:Result|undefined) => !recovery && canEditAnalystNote(result,user?.id,roles)&&!!result&&!isReservedCalculationTarget(result);

  const handleAnalystResponseChange = (resultId: string, value: string) => {
    const result = allResults?.find(r => r.id === resultId);
    if (!result || !noteEditable(result) || saving || saveLock.current || dataUnavailable || !captureEdit(result)) return;
    setAnalystResponses(prev => ({
      ...prev,
      [resultId]: value,
    }));
  };

  const getAnalystResponse = (resultId: string) => {
    return analystResponses[resultId] ?? '';
  };

  const metadataFields = [['analysis_date','Analysis date'],['batch_id','Batch ID'],['instrument_id','Instrument ID']] as const;
  function editMetadata(result:Result,field:typeof metadataFields[number][0],value:string){
    if(!noteEditable(result)||saving||saveLock.current||dataUnavailable||!captureEdit(result))return;
    setMetadataEdits(prev=>({...prev,[result.id]:{...prev[result.id],[field]:value||null}}));
  }
  function metadataError(result:Result){
    const date=metadataEdits[result.id]?.analysis_date;
    const sample=samples?.find(s=>s.id===result.sample_id);
    if(date&&(!sample?.collection_date||date<sample.collection_date))return 'Analysis date cannot precede sample collection.';
    return null;
  }
  const handleSaveAll = async () => {
    if (!active.current || saveLock.current || saving || recovery || !user || dataUnavailable || !samples || !allResults || !parameterConfigs) return;
    const updates: Parameters<typeof updateResults.mutateAsync>[0] = [];
    const errors: string[] = [];
    const addedResultIds = new Set<string>();
    const configs = new Map((parameterConfigs || []).map(c => [c.id,c]));
    for(const result of allResults){if(editedUnits[result.id]!==undefined&&!editedCells[result.sample_id]?.[result.parameter_config_id]?.trim())errors.push('Re-enter a measurement in the newly selected unit before saving, or restore its original unit.');}
    for (const [sampleId, edits] of Object.entries(editedCells)) {
      for (const [configId, raw] of Object.entries(edits)) {
        const result = getResult(sampleId, configId);
        const config = configs.get(configId);
        const label = (samples?.find(s => s.id === sampleId)?.sample_id || sampleId) + ' / ' + (config?.parameter?.abbreviation || configId);
        if (!result || !measuredEditable(result) || !config?.parameter) { errors.push(label + ': result is no longer editable or configuration is missing'); continue; }
        const expectedUpdatedAt=currentEdit(result);
        if(!expectedUpdatedAt){errors.push(label + ': result or parameter configuration changed since editing began. Review the current record and discard/re-enter the unsaved edit.');continue;}
        const parsed = parseMeasurement(raw,result,config);
        if (!parsed.ok) { errors.push(label + ': ' + ('error' in parsed ? parsed.error : 'Invalid value')); continue; }
        if ((analystResponses[result.id]?.trim()||metadataEdits[result.id]) && !noteEditable(result)) { errors.push(label + ': analysis details or comment are no longer editable'); continue; }
        const detailError=metadataError(result);
        if(detailError){errors.push(label+': '+detailError);continue;}
        const measurement={
          entered_value:parsed.text,entered_unit:parsed.text===null?null:unitFor(result,config),
          canonical_unit:parsed.text===null?null:config.canonical_unit,canonical_value:parsed.value,
          qualifier:parsed.qualifier,is_below_mdl:parsed.belowMdl,
        };
        const requiresReason=requiresSavedDraftReason(result,measurement);
        if(requiresReason&&!validSavedDraftReason(changeReason)){errors.push(label+': explain the change to the saved value.');continue;}
        updates.push({
          ...(requiresReason?{draft_edit_reason:changeReason.trim()}:{}),
          id:result.id, expectedUpdatedAt, entered_value:parsed.text,
          entered_unit:parsed.text === null ? null : unitFor(result,config),
          canonical_unit:parsed.text === null ? null : config.canonical_unit,
          canonical_value:parsed.value, qualifier:parsed.qualifier, is_below_mdl:parsed.belowMdl,
          analyst_notes:analystResponses[result.id]?.trim() ? analystResponses[result.id] : undefined,
          ...metadataEdits[result.id]
        });
        addedResultIds.add(result.id);
      }
    }
    for (const id of new Set([...Object.keys(analystResponses),...Object.keys(metadataEdits)])) {
      const response=analystResponses[id];
      if (addedResultIds.has(id) || (!response?.trim()&&!metadataEdits[id])) continue;
      const result = [...relevantResultsMap.values()].flatMap(m => [...m.values()]).find(r => r.id === id);
      if (!result || !noteEditable(result)) { errors.push('Analysis details or a comment refer to a result that is no longer editable by you.'); continue; }
      const expectedUpdatedAt=currentEdit(result);
      if(!expectedUpdatedAt){errors.push('Analysis details or a comment refer to a changed result or parameter configuration. Review the current record before re-entering the details.');continue;}
      const detailError=metadataError(result);
      if(detailError){errors.push(detailError);continue;}
      updates.push({id,expectedUpdatedAt,...(response?.trim()?{analyst_notes:response}:{}),...metadataEdits[id]});
    }
    if (errors.length) { setEntryErrors(errors); toast.error('Correct the listed results before saving. Nothing was submitted.'); return; }
    setEntryErrors([]);
    if (updates.length === 0) {
      toast.info('No changes to save');
      return;
    }

    saveLock.current=true;
    setSavingNow(true);
    onActivityChange({dirty:true,saving:true});
    try {
      await updateResults.mutateAsync(updates);
      if(!active.current)return;
      toast.success(`${updates.length} result(s) saved`);
      setEditedCells({});
      setEditedUnits({});
      setAnalystResponses({});
      setMetadataEdits({});
      setChangeReason('');
      editVersions.current.clear();
    } catch (error) {
      if(active.current){
        const message=draftSaveErrorMessage(error);
        if(message===UNCONFIRMED_DRAFT_SAVE)setRecovery(updates.map(patch=>{
          const row=allResults.find(r=>r.id===patch.id);
          const sample=samples.find(s=>s.id===row?.sample_id);
          const config=row&&configs.get(row.parameter_config_id);
          return {label:[sample?.sample_id,config?.parameter?.abbreviation,config?.method?.code].filter(Boolean).join(' / ')||'Selected result',patch};
        }));
        toast.error(message);
      }
    } finally {
      saveLock.current=false;
      if(active.current)setSavingNow(false);
    }
  };

  const savedEditCount=Object.entries(editedCells).reduce((count,[sampleId,edits])=>count+Object.entries(edits).filter(([configId,raw])=>{
    const result=getResult(sampleId,configId);
    const config=parameterConfigs?.find(c=>c.id===configId);
    if(!result||!config?.parameter)return false;
    const parsed=parseMeasurement(raw,result,config);
    return parsed.ok&&requiresSavedDraftReason(result,{entered_value:parsed.text,entered_unit:parsed.text===null?null:unitFor(result,config),
      canonical_unit:parsed.text===null?null:config.canonical_unit,canonical_value:parsed.value,qualifier:parsed.qualifier,is_below_mdl:parsed.belowMdl});
  }).length,0);
  const unitSelectionPending=(allResults??[]).some(result=>editedUnits[result.id]!==undefined&&!editedCells[result.sample_id]?.[result.parameter_config_id]?.trim());
  const hasChanges = Object.keys(editedCells).some(sampleId => 
    Object.keys(editedCells[sampleId]).length > 0
  ) || Object.keys(editedUnits).length>0 || Object.values(analystResponses).some(r => r.trim() !== '') || Object.keys(metadataEdits).length>0;
  useLayoutEffect(()=>{
    onActivityChange({dirty:hasChanges,saving});
  },[hasChanges,saving,onActivityChange]);
  function discardChanges(){
    if(saving||saveLock.current||!hasChanges||!window.confirm('Discard all unsaved values, comments and analysis details in this grid?'))return;
    setEditedCells({});
    setEditedUnits({});
    setAnalystResponses({});
    setMetadataEdits({});
    setChangeReason('');
    setEntryErrors([]);
    setRecovery(null);
    editVersions.current.clear();
  }
  const isLoading = projectId && (samplesLoading || resultsLoading || configsQuery.isLoading);
  const recoveryPanel=recovery&&<DraftSaveRecovery attempts={recovery} refresh={async()=>{
    const response=await resultsQuery.refetch();
    if(!active.current||!response.isSuccess||!response.data)throw new Error('Read unavailable');
    return response.data;
  }} onResume={()=>setRecovery(null)}/>;

  // Count stats
  const belowMdlCount = useMemo(() => {
    let count = 0;
    samplesWithResults.forEach(sample => {
      relevantResultsMap.get(sample.id)?.forEach((result) => {
        if (result.is_below_mdl) count++;
      });
    });
    return count;
  }, [samplesWithResults, relevantResultsMap]);

  // Count rejected results
  const rejectedCount = useMemo(() => {
    let count = 0;
    samplesWithResults.forEach(sample => {
      relevantResultsMap.get(sample.id)?.forEach((result) => {
        if (result.status === 'draft' && result.rejection_reason) count++;
      });
    });
    return count;
  }, [samplesWithResults, relevantResultsMap]);

  // A configuration is its own column; never overwrite same-matrix methods.
  const configColumns = useMemo(() => relevantConfigs.map(config => ({
    paramId: config.id,
    abbreviation: config.parameter?.abbreviation || 'Parameter',
    config,
  })), [relevantConfigs]);

  // Group samples by Field ID to support nested row rendering
  const groupedSamples = useMemo(() => {
    const groups: { fieldId: string, location: string, matrix: string, samples: typeof samplesWithResults }[] = [];
    
    samplesWithResults.forEach(sample => {
      // Use sample_id as fallback if field_id is null (e.g. for pure QC samples)
      const fieldId = sample.field_id || sample.sample_id;
      
      let group = groups.find(g => g.fieldId === fieldId);
      if (!group) {
        group = { 
          fieldId, 
          location: sample.location || '',
          matrix: sample.matrix,
          samples: [] 
        };
        groups.push(group);
      }
      group.samples.push(sample);
    });
    
    return groups;
  }, [samplesWithResults]);

  if (projectId && (dataUnavailable || (!isLoading && (!samples || !allResults || !parameterConfigs)))) {
    return (
      <div role="alert" className="rounded-md border border-destructive p-4 space-y-3">
        <p className="text-sm text-destructive">{gridIssue || 'The complete visible analytical dataset could not be verified. Entry and scientific previews are unavailable.'}</p>
        <p className="text-xs text-muted-foreground">{hasChanges?'Unsaved edits have been retained.':'No unsaved edits in this grid.'}</p>
        {recoveryPanel}
        {hasChanges&&<Button variant="outline" disabled={saving} onClick={discardChanges}>Discard changes</Button>}
        <Button variant="outline" onClick={() => { void samplesQuery.refetch(); void resultsQuery.refetch(); void configsQuery.refetch(); }}>Retry</Button>
      </div>
    );
  }

  const visibleResults = samplesWithResults.flatMap(sample => [...(relevantResultsMap.get(sample.id)?.values() ?? [])]);
  const entered = visibleResults.filter(result => result.entered_value !== null && result.entered_value !== '').length;
  const approved = visibleResults.filter(result => result.status === 'approved').length;

  return (
    <div className="workspace-grid">
      {recoveryPanel}
      {projectId && !isLoading && !dataUnavailable && <div className="p-3">
        <MetricStrip label="Saved results in selected group" metrics={[
          { label: 'Results entered', value: visibleResults.length ? `${Math.round(entered / visibleResults.length * 100)}%` : '—', detail: `${entered} of ${visibleResults.length} saved results` },
          { label: 'Samples', value: samplesWithResults.length, detail: `${configColumns.length} parameter configurations` },
          { label: 'Approved results', value: approved, detail: 'Read-only' },
          { label: 'Returned results', value: rejectedCount, detail: 'Review feedback' },
        ]}/>
      </div>}
      {entryErrors.length > 0 && <div role="alert" className="rounded-md border border-destructive p-3 text-sm text-destructive"><p className="font-medium">Correct these entries before saving:</p><ul className="list-disc pl-5">{entryErrors.map((error,i)=><li key={i}>{error}</li>)}</ul></div>}

      {/* Rejected Results Alert */}
      {projectId && allResults && samples && rejectedCount > 0 && (
        <RejectedResultsAlert results={Array.from(relevantResultsMap.values()).flatMap(m=>Array.from(m.values()))} samples={samples} />
      )}

      {/* Legend */}
      <div className="flex items-center gap-3 text-xs flex-wrap px-4 pb-3">
        <span className="flex items-center gap-1.5">
          <span className="w-3 h-3 rounded bg-info/20 border border-info/40"></span>
          Below MDL
        </span>
        <span className="flex items-center gap-1.5">
          <span className="w-3 h-3 rounded bg-warning/20 border border-warning/50"></span>
          Has Review Comment
        </span>
        <span className="flex items-center gap-1.5">
          <span className="w-3 h-3 rounded bg-muted/50 border border-border"></span>
          Pending Review
        </span>
        <span className="flex items-center gap-1.5">
          <span className="w-3 h-3 rounded bg-success/10 border border-success/30"></span>
          Approved
        </span>
        <span className="flex items-center gap-1.5">
          <span className="w-3 h-3 rounded bg-primary/10 border border-primary/30"></span>
          <Calculator className="w-3 h-3 text-primary" />
          Calculated
        </span>
      </div>

      {/* Data Grid */}
      <div className="border-t border-b">
        {!projectId ? (
          <div className="p-12 text-center text-muted-foreground">
            <Info className="w-8 h-8 mx-auto mb-3 opacity-50" />
            <p className="text-lg font-medium">Select a project to begin</p>
            <p className="text-sm">Choose a project from the dropdown above to view and enter results</p>
          </div>
        ) : isLoading ? (
          <div className="p-4 space-y-2">
            <Skeleton className="h-10 w-full" />
            <Skeleton className="h-10 w-full" />
            <Skeleton className="h-10 w-full" />
            <Skeleton className="h-10 w-full" />
          </div>
        ) : samplesWithResults.length === 0 ? (
          <div className="p-12 text-center text-muted-foreground">
            <AlertTriangle className="w-8 h-8 mx-auto mb-3 opacity-50" />
            <p className="text-lg font-medium">No samples with results for this section</p>
            <p className="text-sm">Register samples with parameters assigned to this lab section first</p>
          </div>
        ) : configColumns.length === 0 ? (
          <div className="p-12 text-center text-muted-foreground">
            <AlertTriangle className="w-8 h-8 mx-auto mb-3 opacity-50" />
            <p className="text-lg font-medium">No parameters for this category</p>
            <p className="text-sm">Ensure samples have parameters assigned for this lab section</p>
          </div>
        ) : (
          <div className="table-scroll-wrapper">
            <table className="data-grid">
              <thead>
                <tr>
                  <th className="sticky-col workspace-station min-w-[200px]" style={{ zIndex: 12 }}>
                    Sampling Station ID
                  </th>
                  <th className="sticky-col min-w-[100px]" style={{ left: '200px', zIndex: 12 }}>
                    Depth
                  </th>
                  <th className="min-w-[80px]">Matrix</th>
                  {configColumns.map(col => (
                    <th key={col.paramId} className="text-center min-w-[100px]">
                      <div className="flex flex-col items-center">
                        <ChemicalFormula formula={col.abbreviation} />
                        <span className="text-[10px] text-muted-foreground">{col.config.canonical_unit}</span>
                        <span className="text-[10px] text-muted-foreground">{col.config.matrix} · {col.config.method?.code || 'Method unavailable'}</span>
                        {col.config.parameter?.result_type === 'presence_absence' ? (
                          <span className="text-[10px] text-muted-foreground">Qualitative · Present or Absent</span>
                        ) : col.config.parameter?.result_type === 'cfu' || col.config.parameter?.result_type === 'mpn' ? (
                          <>
                            <span className="text-[10px] text-muted-foreground">{col.config.parameter.result_type === 'cfu' ? 'Colony count (CFU)' : 'Most probable number (MPN)'}</span>
                            <span className="text-[10px] text-muted-foreground">MDL {col.config.mdl ?? '—'} · LOQ {col.config.loq ?? '—'}</span>
                          </>
                        ) : col.config.parameter?.result_type === 'text' ? (
                          <span className="text-[10px] text-muted-foreground">Text result</span>
                        ) : <span className="text-[10px] text-muted-foreground">MDL {col.config.mdl ?? '—'} · LOQ {col.config.loq ?? '—'}</span>}
                      </div>
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {groupedSamples.map(group => (
                  group.samples.map((sample, sampleIndex) => {
                    const sampleMatrix = sample.matrix;
                    const sampleResultsMap = relevantResultsMap.get(sample.id);
                    const isFirstInGroup = sampleIndex === 0;
                    
                    return (
                      <tr key={sample.id}>
                        {isFirstInGroup && (
                          <td 
                            className="sticky-col workspace-station font-medium align-middle bg-muted/10 border-r"
                            rowSpan={group.samples.length}
                          >
                            <div className="flex flex-col gap-1">
                              <span>{group.fieldId}</span>
                              {group.location && (
                                <span className="text-xs font-normal text-muted-foreground flex items-center gap-1">
                                  {group.location}
                                </span>
                              )}
                            </div>
                          </td>
                        )}
                        
                        <td className="sticky-col text-sm border-r font-medium" style={{ left: '200px' }}>
                          <div className="flex flex-col">
                            {sample.depth ? sample.depth : <span className="text-muted-foreground italic">N/A</span>}
                            <span className="text-[10px] text-muted-foreground">{sample.sample_id}</span>
                          </div>
                        </td>
                        
                        <td className="text-center text-xs text-muted-foreground capitalize border-r">
                          {sampleMatrix}
                        </td>
                        
                        {configColumns.map(col => {
                          // Find the config for this sample's matrix
                          const config = col.config.matrix === sampleMatrix ? col.config : undefined;
                          if (!config) {
                            return (
                              <td key={col.paramId} className="p-1">
                                <div className="h-8 flex items-center justify-center text-xs text-muted-foreground">
                                  —
                                </div>
                              </td>
                            );
                          }
                          
                          const result = sampleResultsMap?.get(config.id);
                          if (!result) {
                            return (
                              <td key={col.paramId} className="p-1">
                                <div className="h-8 flex items-center justify-center text-xs text-muted-foreground">
                                  —
                                </div>
                              </td>
                            );
                          }
                          
                          const value = getCellValue(sample.id, config.id);
                          // Preview the current edit, not the last saved qualifier. A valid edit
                          // must not inherit an unrelated old MDL/LOQ status.
                          const rawEdit = editedCells[sample.id]?.[config.id];
                          const preview = rawEdit === undefined || !config.parameter ? undefined :
                            parseMeasurement(rawEdit,result,config);
                          const belowMdl = preview ? preview.ok && preview.belowMdl : isBelowMdl(sample.id, config.id);
                          const belowLoq = preview ? preview.ok && preview.belowLoq : result.qualifier === 'below_loq';
                          const previewError = preview && !preview.ok ? preview.error : undefined;
                          const reportPreview = result.status !== 'draft' || previewError || (editedUnits[result.id]!==undefined && rawEdit===undefined) ? null : currentReportingPreview(preview?.ok ? {
                            entered_value:preview.text, entered_unit:unitFor(result,config), canonical_value:preview.value,
                            canonical_unit:config.canonical_unit, qualifier:preview.qualifier, is_below_mdl:preview.belowMdl,
                          } : {...result, qualifier:result.qualifier??null},config);
                          const previewErrorId = `entry-error-${result.id}`;
                          const qualifierId = `entry-qualifier-${result.id}`;
                          const rejected = isRejected(sample.id, config.id);
                          const fullResult = getResult(sample.id, config.id);
                          
                          const canEdit = isEditable(sample.id, config.id);
                          const selectableUnits=config.parameter?.result_type==='numeric'?[config.canonical_unit,...alternativeEntryUnits(config.canonical_unit,config.allowed_units)]:[config.canonical_unit];
                          const selectedUnit=unitFor(result,config);
                          const isPendingOrReviewed = fullResult?.status === 'pending_review' || fullResult?.status === 'reviewed';
                          const isApproved = fullResult?.status === 'approved';
                          const returnReason = fullResult?.rejection_reason || null;

                          // Check if there's a calculated value for this parameter
                          const sampleCalcs = calculatedBySample.get(sample.id);
                          const calcMatch = sampleCalcs?.find(c => 
                            c.outputParam.toLowerCase() === (config.parameter?.abbreviation || '').toLowerCase() ||
                            c.outputParam.toLowerCase() === (config.parameter?.name || '').toLowerCase()
                          );
                          const isCalcCell = !!calcMatch;
                          
                          const cellInput = (
                            <Input
                              aria-label={`${sample.sample_id} / ${config.parameter?.abbreviation || 'Parameter'}`}
                              aria-invalid={previewError ? true : undefined}
                              aria-describedby={previewError ? previewErrorId : belowMdl || belowLoq ? qualifierId : undefined}
                              value={value}
                              onChange={(e) => handleCellChange(sample.id, config.id, e.target.value)}
                              disabled={!canEdit || saving}
                              className={cn(
                                'h-8 text-right scientific-value',
                                previewError && 'border-destructive',
                                belowMdl && !rejected && 'bg-info/10 text-info border-info/30',
                                returnReason && 'bg-warning/10 border-warning/50 ring-1 ring-warning/30',
                                rejected && !returnReason && 'border-destructive/30',
                                isPendingOrReviewed && 'bg-muted/50 text-muted-foreground cursor-not-allowed',
                                isApproved && 'bg-success/10 text-success border-success/30 cursor-not-allowed',
                              )}
                              placeholder={!canEdit ? '' : config.parameter?.result_type === 'presence_absence'
                                ? 'Present / Absent' : config.parameter?.result_type === 'cfu' || config.parameter?.result_type === 'mpn'
                                ? 'Count / ND / TNTC / Nil' : config.parameter?.result_type === 'text'
                                ? 'Text result' : `< ${config.mdl}`}
                            />
                          );
                          
                          return (
                            <td key={col.paramId} className="p-1">
                              <div className="flex flex-col gap-0.5">
                                {returnReason ? (
                                  <>
                                    {cellInput}
                                    <Popover>
                                    <PopoverTrigger asChild>
                                      <Button type="button" variant="ghost" size="sm" className="h-6 text-warning" aria-label={`Feedback for ${sample.sample_id} / ${config.parameter?.abbreviation||'Parameter'}`}>
                                        <MessageSquare className="w-3 h-3 mr-1" /> Feedback
                                      </Button>
                                    </PopoverTrigger>
                                    <PopoverContent className="w-[min(26rem,90vw)] max-h-[70vh] overflow-y-auto" align="center">
                                      <div className="space-y-3">
                                        <div>
                                          <p className="font-medium text-sm">
                                            {config.parameter?.abbreviation || 'Parameter'}
                                          </p>
                                          <p className="text-xs text-muted-foreground">
                                            {sample.sample_id}
                                          </p>
                                        </div>
                                        
                                        <div className="p-2 rounded bg-warning/10 border border-warning/30">
                                          <p className="text-xs font-medium text-warning mb-1">Last recorded return reason:</p>
                                          <p className="text-sm whitespace-pre-wrap break-words">{returnReason}</p>
                                        </div>

                                        <ResultFeedbackHistory projectId={projectId} resultId={result.id} revision={result.updated_at}/>
                                        <AnalystNoteEditor savedNote={fullResult?.analyst_notes} draftNote={getAnalystResponse(result.id)}
                                          editable={rejected&&noteEditable(result)} saving={saving} returned
                                          onChange={value=>handleAnalystResponseChange(result.id,value)} onSave={()=>void handleSaveAll()}/>
                                      </div>
                                    </PopoverContent>
                                  </Popover>
                                  </>
                                ) : isCalcCell ? (
                                  <TooltipProvider>
                                    <Tooltip>
                                      <TooltipTrigger asChild>
                                        <div className="relative">
                                          {cellInput}
                                          <Calculator className="w-3 h-3 absolute right-1 top-1/2 -translate-y-1/2 text-primary" />
                                        </div>
                                      </TooltipTrigger>
                                      <TooltipContent side="top" className="max-w-xs">
                                        <p className="font-medium text-xs">{calcMatch!.ruleName}</p>
                                        <p className="text-xs text-muted-foreground font-mono">{calcMatch!.formulaDescription}</p>
                                        <p className="text-[10px] text-muted-foreground mt-1">{calcMatch!.source}: {calcMatch!.value} {calcMatch!.outputUnit} (not saved as measured)</p>
                                      </TooltipContent>
                                    </Tooltip>
                                  </TooltipProvider>
                                ) : (
                                  cellInput
                                )}
                                <DraftHandoverHistory value={result.draft_handover_history}/>
                                {!returnReason&&(noteEditable(result)||!!result.analyst_notes)&&<Popover>
                                  <PopoverTrigger asChild><Button variant="ghost" size="sm" className="h-6"
                                    aria-label={`Comment for ${sample.sample_id} / ${config.parameter?.abbreviation||'Parameter'}`}>
                                    <MessageSquare className="w-3 h-3 mr-1"/>{result.analyst_notes?'Comment saved':'Add comment'}
                                  </Button></PopoverTrigger>
                                  <PopoverContent className="w-[min(26rem,90vw)] max-h-[70vh] overflow-y-auto">
                                    <p className="text-sm font-medium mb-2">{sample.sample_id} / {config.parameter?.abbreviation||'Parameter'}</p>
                                    <AnalystNoteEditor savedNote={result.analyst_notes} draftNote={getAnalystResponse(result.id)}
                                      editable={noteEditable(result)} saving={saving}
                                      onChange={value=>handleAnalystResponseChange(result.id,value)} onSave={()=>void handleSaveAll()}/>
                                  </PopoverContent>
                                </Popover>}
                                {(noteEditable(result)||metadataFields.some(([field])=>!!result[field]))&&<Popover>
                                  <PopoverTrigger asChild><Button variant="ghost" size="sm" className="h-6"
                                    aria-label={`Analysis details for ${sample.sample_id} / ${config.parameter?.abbreviation||'Parameter'}`}>Analysis details</Button></PopoverTrigger>
                                  <PopoverContent className="w-[min(26rem,90vw)] space-y-2">
                                    <p className="text-sm font-medium">Analysis details — {sample.sample_id}</p>
                                    {metadataFields.map(([field,label])=><label key={field} className="block text-sm">
                                      {label}
                                      <Input aria-label={label} type={field==='analysis_date'?'date':'text'}
                                        value={(metadataEdits[result.id]?.[field]!==undefined?metadataEdits[result.id][field]:result[field])??''}
                                        disabled={!noteEditable(result)||saving}
                                        onChange={e=>editMetadata(result,field,e.target.value)}/>
                                    </label>)}
                                    <p className="text-xs text-muted-foreground">Optional recorded details. Save All commits them with the result; blank means not recorded.</p>
                                  </PopoverContent>
                                </Popover>}
                                {(selectableUnits.length>1||selectedUnit!==config.canonical_unit)&&
                                  (canEdit&&config.parameter?.result_type==='numeric'?
                                    <select aria-label={`Entry unit for ${sample.sample_id} / ${config.parameter?.abbreviation||'Parameter'}`} className="text-[10px] border rounded bg-background p-0.5" value={selectedUnit}
                                      disabled={saving||!!rawEdit?.trim()} onChange={e=>changeEntryUnit(result,config,e.target.value)}>
                                      {!selectableUnits.includes(selectedUnit)&&<option value={selectedUnit} disabled>{selectedUnit} (recorded; unavailable for new entry)</option>}
                                      {selectableUnits.map(unit=><option key={unit} value={unit}>{unit}</option>)}
                                    </select>:<span className="text-[10px] text-muted-foreground">Entered unit: {selectedUnit}</span>)}
                                {editedUnits[result.id]!==undefined&&rawEdit===undefined&&<span className="text-[10px] text-muted-foreground">Enter the measurement in the selected unit; saved value unchanged until save.</span>}
                                {reportPreview !== null && (reportPreview !== value || selectedUnit!==config.canonical_unit) && <span className="text-[10px] text-center text-muted-foreground">Report preview: {reportPreview} {config.canonical_unit}</span>}
                                {previewError && <span id={previewErrorId} className="text-xs text-destructive">{previewError}</span>}
                                {belowMdl && <span id={qualifierId} className="text-[10px] text-center text-info">Below MDL</span>}
                                {belowLoq && <span id={qualifierId} className="text-[10px] text-center text-warning">Below LOQ</span>}
                                {value && <span className="text-[10px] text-center text-muted-foreground">{result.is_calculated ? 'Stored calculated' : fullResult && isReservedCalculationTarget(fullResult) ? 'Unverified calculation — review required' : 'Measured'}</span>}
                                {fullResult && isReservedCalculationTarget(fullResult) && !isHardnessTarget(fullResult) && <span className="text-[10px] text-center text-warning">Preview only — no authorized persistence</span>}
                                {calcMatch && <span className="text-[10px] text-center text-primary">
                                  {calcMatch.source}: {calcMatch.value} {calcMatch.outputUnit}
                                </span>}
                              </div>
                            </td>
                          );
                        })}
                      </tr>
                    );
                  })
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      {savedEditCount>0&&<div className="space-y-2 border rounded-md p-3">
        <label htmlFor="saved-draft-change-reason" className="text-sm font-medium">Reason for changing saved results</label>
        <p className="text-xs text-muted-foreground">This reason is required and will be recorded separately for each of the {savedEditCount} changed saved measurements. First entries do not need a reason.</p>
        <Textarea id="saved-draft-change-reason" value={changeReason} onChange={e=>setChangeReason(e.target.value)} maxLength={2000} disabled={saving||!!recovery} required/>
      </div>}
      <div className="workspace-entry-footer">
        <span role="status" className={cn("text-xs font-medium", hasChanges ? "text-warning" : "text-muted-foreground")}>{saving ? 'Saving changes…' : hasChanges ? 'Unsaved changes' : 'All changes saved'}</span>
        <div className="flex items-center flex-wrap gap-2">
          {hasChanges && <Button variant="outline" size="sm" disabled={saving} onClick={discardChanges}>Discard changes</Button>}
          <Button size="sm" onClick={handleSaveAll} disabled={!hasChanges || !!isLoading || dataUnavailable || saving || !!recovery || unitSelectionPending || (savedEditCount>0&&!validSavedDraftReason(changeReason))}>
            {saving ? <Loader2 className="w-4 h-4 mr-2 animate-spin"/> : <Save className="w-4 h-4 mr-2"/>}Save All
          </Button>
        </div>
      </div>

      {/* Validation Summary */}
      {projectId && samplesWithResults.length > 0 && (
        <div className="flex items-center gap-4 p-4 rounded-lg bg-muted/50">
          <AlertTriangle className="w-5 h-5 text-warning" />
          <div>
            <p className="text-sm font-medium">Validation Summary</p>
            <p className="text-sm text-muted-foreground">
              {belowMdlCount} saved results below MDL • {validationReadiness !== 'ready' ? 'Scientific checks not verified' : ''} {sciWarningCount > 0 ? `${sciWarningCount} scientific warnings${hasChanges ? ' (unsaved preview)' : ''}` : ''} • {hasChanges ? 'Unsaved changes' : 'All changes saved'}
            </p>
          </div>
        </div>
      )}

      {projectId && (calculationReadiness !== 'ready' || validationReadiness !== 'ready') && (
        <p role="status" className="rounded-md border p-3 text-sm text-muted-foreground">
          {calculationReadiness === 'loading' || validationReadiness === 'loading'
            ? 'Loading laboratory scientific rules. Unavailable checks are not verified passes.'
            : 'Scientific rule configuration could not be verified. Affected calculations and checks are withheld; reload before relying on them.'}
        </p>
      )}
      {projectId && !dataUnavailable && <PersistHardnessPanel projectId={projectId}
        results={Array.from(relevantResultsMap.values()).flatMap(rows=>Array.from(rows.values()))}
        samples={samples??[]} disabled={hasChanges||saving||resultsQuery.isFetching||samplesQuery.isFetching}/>}
      {/* Automated Calculations Panel */}
      {projectId && (calculatedValues.length > 0 || skippedBySample.size > 0) && (
        <CalculatedResultsPanel calculatedValues={calculatedValues} skippedBySample={skippedBySample} samples={samples} />
      )}

      {/* Scientific Validation Panel */}
      {projectId && validationReadiness === 'ready' && allResults && allResults.length > 0 && (
        <ScientificValidationPanel validations={validations} />
      )}
    </div>
  );
}
