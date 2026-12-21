import { useLayoutEffect, useRef, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { Sample } from '@/hooks/useSamples';
import { supabase } from '@/integrations/supabase/client';
import type { Database } from '@/integrations/supabase/types';
import { assessMatrixSpike, parseSpikeAddedConcentration } from '@/lib/qcCalculations';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { toast } from 'sonner';

type Evidence = Database['public']['Functions']['get_matrix_spike_qc_evidence']['Returns'][number];

export function SpikeQcEvidence({ sample, actor, lab, scopeKey, open, canRecord = false }: {
  sample: Sample; actor: string; lab: string; scopeKey: readonly (string|null)[]; open: boolean; canRecord?: boolean;
}) {
  if (canRecord) return <RecordedSpikeEvidence sample={sample} actor={actor} lab={lab} scopeKey={scopeKey} open={open}/>;
  return <AdvisorySpikeEvidence sample={sample} actor={actor} lab={lab} scopeKey={scopeKey} open={open}/>;
}

function AdvisorySpikeEvidence({sample,actor,lab,scopeKey,open}:{sample:Sample;actor:string;lab:string;scopeKey:readonly (string|null)[];open:boolean}) {
  const evidence = useQuery({
    queryKey: ['duplicate-qc','spike',sample.id,sample.qc_parent_sample_id,sample.qc_paired_at,...scopeKey],
    enabled: open && !!sample.qc_parent_sample_id,
    staleTime: 0, refetchOnMount: 'always',
    queryFn: async () => {
      const {data,error} = await supabase.rpc('get_matrix_spike_qc_evidence',{
        _expected_actor:actor,_expected_lab:lab,_sample_id:sample.id,
        _expected_parent:sample.qc_parent_sample_id??null,_expected_paired_at:sample.qc_paired_at??null,
      });
      if(error) throw error;
      return data;
    },
  });
  if(!sample.qc_parent_sample_id) return <p className="text-sm text-muted-foreground">Record the native sample before requesting spike evidence.</p>;
  return <div className="space-y-2">
    <p className="text-sm font-medium">Matrix spike recovery — advisory preview</p>
    <p className="text-xs text-muted-foreground">Use the documented final added analyte concentration after preparation and dilution, on the same reporting basis as both approved results. This preview does not store the dose, certify recovery, apply acceptance limits or authorize release.</p>
    <Button type="button" size="sm" variant="outline" disabled={evidence.isFetching} onClick={()=>void evidence.refetch()}>Refresh spike evidence</Button>
    {evidence.isFetching ? <p>Checking evidence…</p> : evidence.isError ? <p role="alert">Spike evidence unavailable. Refresh the pair and check permissions.</p> :
      !evidence.data?.length ? <p>No comparable recorded analytical results.</p> : <div className="space-y-2">
        <p className="text-xs text-muted-foreground">Checked: {new Date(evidence.dataUpdatedAt).toLocaleString()}. Refresh after corrections; entered concentrations will be cleared.</p>
        {evidence.data.map(row=><SpikeRow key={row.parameter_config_id+':'+evidence.dataUpdatedAt} row={row} sample={sample}/>)}
      </div>}
  </div>;
}

function SpikeRow({row,sample}:{row:Evidence;sample:Sample}) {
  const [raw,setRaw]=useState('');
  const added=parseSpikeAddedConcentration(raw);
  const comparable=row.assessment==='Comparable quantified evidence; added concentration required' &&
    row.native_value!==null && row.spike_value!==null && !!row.unit && !!row.batch_id && !!sample.qc_parent_sample_id;
  const recovery=comparable && added!==null && row.unit && sample.qc_parent_sample_id
    ? assessMatrixSpike(
      {sampleId:sample.qc_parent_sample_id,parameterConfigId:row.parameter_config_id,unit:row.unit,value:row.native_value,quantified:true},
      {sampleId:sample.id,parameterConfigId:row.parameter_config_id,unit:row.unit,value:row.spike_value,quantified:true},
      {value:added,unit:row.unit}) : null;
  return <div className="border rounded p-3 space-y-2">
    <p className="text-sm font-medium">{row.parameter_name}</p>
    {!comparable ? <p className="text-xs">{row.assessment}</p> : <>
      <p className="text-xs">Native: {row.native_value} {row.unit}; spike: {row.spike_value} {row.unit}; batch: {row.batch_id}</p>
      <label className="text-xs block">Final added concentration ({row.unit})
        <Input value={raw} maxLength={40} inputMode="decimal" onChange={e=>setRaw(e.target.value)} placeholder="Enter documented concentration" />
      </label>
      {raw.trim() && added===null && <p role="alert" className="text-xs">Enter a positive numerical concentration in the displayed unit.</p>}
      <p className="text-sm">Recovery: {recovery?.value==null?'—':recovery.value.toFixed(2)+'%'} — not assessed</p>
    </>}
  </div>;
}

type RecordedEvidence = Database['public']['Functions']['get_recorded_spike_qc_assessment']['Returns'][number];

function RecordedSpikeEvidence({sample,actor,lab,scopeKey,open}:{sample:Sample;actor:string;lab:string;scopeKey:readonly (string|null)[];open:boolean}) {
  const queryClient=useQueryClient();
  const evidence=useQuery({
    queryKey:['duplicate-qc','recorded-spike',sample.id,sample.qc_parent_sample_id,sample.qc_paired_at,...scopeKey],
    enabled:open && !!sample.qc_parent_sample_id && !!sample.qc_paired_at,
    staleTime:0,refetchOnMount:'always',
    queryFn:async()=>{
      const {data,error}=await supabase.rpc('get_recorded_spike_qc_assessment',{
        _expected_actor:actor,_expected_lab:lab,_sample_id:sample.id,
        _expected_parent:sample.qc_parent_sample_id??null,_expected_paired_at:sample.qc_paired_at??null,
      });
      if(error)throw error;
      return data;
    },
  });
  if(!sample.qc_parent_sample_id||!sample.qc_paired_at) return <p>Record the native sample before requesting spike evidence.</p>;
  return <div className="space-y-2">
    <p className="text-sm font-medium">Matrix spike recovery — recorded QA assessment</p>
    <p className="text-xs text-muted-foreground">Record the documented final added analyte concentration on the same reporting basis as both approved results. The server compares unrounded evidence against the approved recovery range. A missing range is not assessed. Corrections or pairing changes invalidate the current comparison. This is not release authorization.</p>
    <Button type="button" size="sm" variant="outline" disabled={evidence.isFetching} onClick={()=>void evidence.refetch()}>Refresh spike evidence</Button>
    {evidence.isFetching?<p>Checking evidence…</p>:evidence.isError?<p role="alert">Spike evidence unavailable. Refresh the pair and check permissions.</p>:!evidence.data?.length?<p>No comparable recorded analytical results.</p>:
      evidence.data.map(row=><RecordedSpikeRow key={row.parameter_config_id+':'+evidence.dataUpdatedAt} row={row} sample={sample} actor={actor} lab={lab} refresh={()=>{void queryClient.invalidateQueries({queryKey:['duplicate-qc']});}}/>)}
  </div>;
}
function RecordedSpikeRow({row,sample,actor,lab,refresh}:{row:RecordedEvidence;sample:Sample;actor:string;lab:string;refresh:()=>void}) {
  const [raw,setRaw]=useState(''),[reason,setReason]=useState('');
  const active=useRef(false),running=useRef(false);
  useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
  const record=useMutation({
    mutationFn:async()=>{
      if(!active.current||!sample.qc_parent_sample_id||!sample.qc_paired_at||row.source_revisions==null||!row.unit||!reason.trim())throw new Error('Comparable current spike evidence required');
      const {error}=await supabase.rpc('record_spike_qc_assessment',{
        _expected_actor:actor,_expected_lab:lab,_sample_id:sample.id,_expected_parent:sample.qc_parent_sample_id,
        _expected_paired_at:sample.qc_paired_at,_parameter_config_id:row.parameter_config_id,_source_revisions:row.source_revisions,
        _expected_record_id:row.recorded_id,_added:raw.trim(),_unit:row.unit,_reason:reason.trim(),
      });
      if(error)throw error;
    },
    onSuccess:()=>{if(active.current){toast.success('Spike assessment recorded');setRaw('');setReason('');}},
    onError:()=>{if(active.current)toast.error('Spike assessment could not be recorded. Refresh current evidence and verify permissions and dose.');},
    onSettled:()=>{running.current=false;refresh();},
  });
  const comparable=row.source_revisions!=null && !!row.unit;
  const dose=parseSpikeAddedConcentration(raw);
  const canWrite=comparable && sample.status!=='released' && sample.status!=='cancelled' && dose!=null && dose>=1e-100 && !!reason.trim();
  return <div className="border rounded p-3 space-y-2">
    <p className="text-sm font-medium">{row.parameter_name}</p>
    {!comparable?<p className="text-xs">{row.assessment}</p>:<>
      <p className="text-xs">Native: {row.native_value} {row.unit}; spike: {row.spike_value} {row.unit}; batch: {row.batch_id}</p>
      <p className="text-xs">{row.limit_min==null||row.limit_max==null?'No approved recovery range configured.':`Approved range: ${row.limit_min}–${row.limit_max}% (${row.limit_reference})`}</p>
      {row.recorded_id?<div className="text-xs space-y-1"><p>Recorded dose: {row.added_concentration} {row.unit}; recovery: {row.recovery_percent}% — {row.recorded_status}</p><p>Evidence: {row.recorded_reason}</p><p>Recorded: {row.recorded_at} · QA actor {row.recorded_by}</p></div>:<p className="text-xs">No recorded assessment for these exact approval revisions.</p>}
      {sample.status!=='released'&&sample.status!=='cancelled'&&<>
        <label className="text-xs block">Final added concentration ({row.unit})<Input value={raw} maxLength={40} inputMode="decimal" placeholder="Enter documented concentration" onChange={e=>setRaw(e.target.value)} disabled={record.isPending}/></label>
        <label className="text-xs block">Preparation / dose evidence and reason<Input value={reason} maxLength={1000} placeholder="Record preparation evidence" onChange={e=>setReason(e.target.value)} disabled={record.isPending}/></label>
        {raw.trim() && (dose==null||dose<1e-100)&&<p role="alert" className="text-xs">Enter a supported positive numerical concentration in the displayed unit.</p>}
        <Button type="button" size="sm" disabled={!canWrite||record.isPending} onClick={()=>{if(active.current&&!running.current){running.current=true;record.mutate();}}}>Record QA assessment</Button>
      </>}
    </>}
  </div>;
}
