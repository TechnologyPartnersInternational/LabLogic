import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import type { Sample } from '@/hooks/useSamples';
import { supabase } from '@/integrations/supabase/client';
import type { Database } from '@/integrations/supabase/types';
import { assessMatrixSpike, parseSpikeAddedConcentration } from '@/lib/qcCalculations';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';

type Evidence = Database['public']['Functions']['get_matrix_spike_qc_evidence']['Returns'][number];

export function SpikeQcEvidence({ sample, actor, lab, scopeKey, open }: {
  sample: Sample; actor: string; lab: string; scopeKey: readonly (string|null)[]; open: boolean;
}) {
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
