import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { useAuth } from '@/hooks/useAuth';
import type { Sample } from '@/hooks/useSamples';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { isBlankQcSampleType } from '@/lib/qcSampleTypes';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription, DialogTrigger } from '@/components/ui/dialog';

export function BlankQcDialog({ sample }: { sample: Sample }) {
  const {user, profile, roles, loading, isAdmin, isLabSupervisor, isQaOfficer}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  if(!scope.enabled || !scope.orgId || !user || !(isAdmin||isLabSupervisor||isQaOfficer) || !isBlankQcSampleType(sample.sample_type))return null;
  return <BlankEvidence key={JSON.stringify([...scope.key,sample.id,sample.sample_type,sample.matrix])}
    sample={sample} actor={user.id} lab={scope.orgId} scopeKey={scope.key}/>;
}

function BlankEvidence({sample,actor,lab,scopeKey}:{sample:Sample;actor:string;lab:string;scopeKey:readonly (string|null)[]}) {
  const [open,setOpen]=useState(false);
  // Share the existing QC invalidation prefix: result edits, review and correction
  // invalidate both the pair comparison and blank evidence.
  const query=useQuery({
    queryKey:['duplicate-qc','blank',sample.id,sample.sample_type,...scopeKey],
    enabled:open,
    staleTime:0,
    refetchOnMount:'always',
    queryFn:async()=>{
      const {data,error}=await supabase.rpc('get_blank_qc_evidence',{
        _expected_actor:actor,_expected_lab:lab,_sample_id:sample.id,_expected_type:sample.sample_type,
      });
      if(error)throw error;
      return data;
    },
  });
  return <Dialog open={open} onOpenChange={value=>{setOpen(value);if(value)void query.refetch();}}>
    <DialogTrigger asChild><Button type="button" size="sm" variant="ghost" className="block px-1">Blank evidence</Button></DialogTrigger>
    <DialogContent className="max-w-3xl max-h-[85vh] overflow-y-auto">
      <DialogHeader><DialogTitle>Blank QC — {sample.sample_id}</DialogTitle>
        <DialogDescription>Current independently approved measured evidence, compared only with the limit captured for this blank classification at approval. Missing limits and censored results remain not assessed. This does not authorize release.</DialogDescription></DialogHeader>
      <Button type="button" size="sm" variant="outline" disabled={query.isFetching} onClick={()=>void query.refetch()}>Refresh evidence</Button>
      {query.isFetching ? <p>Checking evidence…</p> : query.isError ? <p role="alert">Evidence unavailable. Refresh and check sample classification and permissions.</p> :
        !query.data?.length ? <p>No recorded analytical evidence.</p> : <div className="space-y-2">
          <p className="text-xs text-muted-foreground">Checked: {new Date(query.dataUpdatedAt).toLocaleString()}. Refresh after any corrections.</p>
          <div className="overflow-x-auto"><table className="w-full text-xs text-left">
            <thead><tr><th>Parameter</th><th>Quantified value</th><th>Unit</th><th>MDL</th><th>LOQ</th><th>Batch</th><th>Assessment</th></tr></thead>
            <tbody>{query.data.map(row=><tr className="border-t" key={row.parameter_config_id}>
              <td>{row.parameter_name}</td><td>{row.quantified_value??'—'}</td><td>{row.unit??'—'}</td><td>{row.mdl??'—'}</td><td>{row.loq??'—'}</td><td>{row.batch_id??'—'}</td><td>{row.assessment}</td>
            </tr>)}</tbody>
          </table></div>
        </div>}
    </DialogContent>
  </Dialog>;
}
