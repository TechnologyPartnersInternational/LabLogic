import { useLayoutEffect, useRef, useState } from 'react';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import type { Result } from '@/hooks/useResults';
import { toast } from 'sonner';
import { CALCULATION_RULES } from '@/lib/labCalculations';

const rules = new Set(['CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN']);
const reservedRules = new Set(CALCULATION_RULES.map(rule => rule.id));
export function isReservedCalculationTarget(result: Result) {
  return reservedRules.has((result.parameter_config?.method?.code ?? '').trim().toUpperCase());
}
export function isHardnessTarget(result: Result) {
  return rules.has(result.parameter_config?.method?.code ?? '');
}
type PersistenceProps = {
  projectId: string; results: readonly Result[]; samples: readonly {id:string;sample_id:string}[]; disabled: boolean;
};

export function PersistHardnessPanel(props: PersistenceProps) {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  if(!user || !scope.orgId || !props.projectId) return null;
  return <SessionPersistence key={JSON.stringify([scope.key,props.projectId])} {...props} actor={user.id} lab={scope.orgId}/>;
}
function SessionPersistence({projectId,results,samples,disabled,actor,lab}:PersistenceProps & {actor:string;lab:string}) {
  const [selection, setSelection] = useState<{ id:string; updatedAt:string } | null>(null);
  const qc = useQueryClient();
  const active=useRef(false), running=useRef(false);
  useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
  const candidates = results.filter(r => isHardnessTarget(r) && r.status === 'draft' &&
    (r.is_calculated || (!r.entered_value?.trim() && r.canonical_value == null)));
  const current = candidates.find(r => r.id === selection?.id);
  const ready = !disabled && !!current && current.updated_at === selection?.updatedAt;
  const mutation = useMutation({
    mutationFn: async () => {
      if (!active.current || !ready || !selection) throw new Error('Refresh and select a calculation draft.');
      const {data,error}=await supabase.rpc('persist_calculation_for_actor',{
        _expected_actor:actor,_expected_lab:lab,_project_id:projectId,_result_id:selection.id,_expected_updated_at:selection.updatedAt,
      });
      if(error) throw error;
      return data;
    },
    onSuccess: () => { if(active.current){setSelection(null); toast.success('Calculated result stored. Submit it for independent review and QA approval.');} },
    onError: () => {if(active.current)toast.error('Calculation withheld. Verify approved inputs, method, limits, authorization and current draft version; refresh before retrying.');},
    onSettled: () => { running.current=false; for(const key of ['results','review-queue','samples','sample','dashboard-exact-counts','sample-progress','project-samples-progress','project-report','releasable-projects','all-validations','duplicate-qc']) qc.invalidateQueries({queryKey:[key]}); },
  });
  if (!candidates.length) return null;
  return <section className="rounded-lg border p-4 space-y-3">
    <h3 className="font-semibold">Store authorized laboratory calculation</h3>
    <p className="text-sm text-muted-foreground">Uses independently approved, quantified measurements belonging to the same assigned analyst: hardness, solids checks and nitrogen balances. Nitrogen must be explicitly reported as mg/L as N. The server calculates and records the formula and source approvals. Calculated values retain their unrounded result; the configured decimal places or significant figures control the report preview and certificate. They never overwrite measured values. Rule persistence must be explicitly authorized in configuration.</p>
    <label htmlFor="persist-hardness-target" className="text-sm font-medium">Calculation target</label>
    <select id="persist-hardness-target" className="block w-full rounded border bg-background p-2 text-sm" value={selection?.id??''}
      disabled={disabled||mutation.isPending} onChange={e=>{const row=candidates.find(r=>r.id===e.target.value);setSelection(row?{id:row.id,updatedAt:row.updated_at}:null);}}>
      <option value="">Select an existing calculation draft</option>
      {candidates.map(r=><option key={r.id} value={r.id}>{samples.find(s=>s.id===r.sample_id)?.sample_id} — {r.parameter_config?.parameter?.name} ({r.parameter_config?.method?.code})</option>)}
    </select>
    {selection&&!ready&&!disabled&&<p role="alert" className="text-sm text-destructive">Selection changed. Refresh and select it again.</p>}
    <Button disabled={!ready||mutation.isPending} onClick={()=>{if(!active.current||running.current||!ready||mutation.isPending)return;running.current=true;mutation.mutate();}}>Calculate and store draft</Button>
  </section>;
}
