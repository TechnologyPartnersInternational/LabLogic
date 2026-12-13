import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useAuth } from '@/hooks/useAuth';
import type { Sample } from '@/hooks/useSamples';
import { supabase } from '@/integrations/supabase/client';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription, DialogTrigger } from '@/components/ui/dialog';
import { Label } from '@/components/ui/label';
import { Select, SelectTrigger, SelectValue, SelectContent, SelectItem } from '@/components/ui/select';
import { Textarea } from '@/components/ui/textarea';
import { toast } from 'sonner';

const NONE = 'unpaired';
export function QcPairDialog({ sample, allSamples }: { sample: Sample; allSamples: readonly Sample[] }) {
  const { user, profile, roles, loading, isAdmin, isLabSupervisor, isQaOfficer } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const canEdit = scope.enabled && (isAdmin || isLabSupervisor) && sample.status !== 'released';
  const canCompare = scope.enabled && (isAdmin || isLabSupervisor || isQaOfficer);
  const [open, setOpen] = useState(false);
  const [original, setOriginal] = useState<string | null>(null);
  const [selected, setSelected] = useState(NONE);
  const [reason, setReason] = useState('');
  const queryClient = useQueryClient();
  const parent = allSamples.find(s => s.id === sample.qc_parent_sample_id);
  const candidates = allSamples.filter(s => s.id !== sample.id && s.project_id === sample.project_id &&
    s.matrix === sample.matrix && ['grab','composite'].includes(s.sample_type) && s.status !== 'released');
  const compare = useQuery({
    queryKey: ['duplicate-qc', sample.id, sample.qc_parent_sample_id, ...scope.key],
    enabled: open && canCompare && sample.sample_type === 'DUP' && !!sample.qc_parent_sample_id,
    staleTime: 0,
    refetchOnMount: 'always',
    queryFn: async () => {
      if (!user || !scope.orgId || !canCompare) throw new Error('Laboratory QC reviewer required');
      const { data, error } = await supabase.rpc('get_duplicate_qc_comparison', {
        _expected_actor: user.id, _expected_lab: scope.orgId, _sample_id: sample.id,
      });
      if (error) throw error;
      return data;
    },
  });
  const change = useMutation({
    mutationFn: async () => {
      if (!user || !scope.orgId || !canEdit) throw new Error('Laboratory registration role required');
      const { error } = await supabase.rpc('set_qc_parent_sample', {
        _expected_actor: user.id, _expected_lab: scope.orgId, _sample_id: sample.id,
        _expected_parent: original, _parent_id: selected === NONE ? null : selected, _reason: reason,
      });
      if (error) throw error;
    },
    onSuccess: () => { setOpen(false); toast.success('QC relationship recorded'); },
    onError: () => toast.error('QC relationship could not be recorded. Refresh and check project, matrix and permissions.'),
    onSettled: () => {
      for (const key of ['samples','sample','duplicate-qc','audit-history','project-report']) {
        void queryClient.invalidateQueries({ queryKey: [key] });
      }
    },
  });
  if (!scope.enabled || (!canEdit && !canCompare)) return null;
  return <Dialog open={open} onOpenChange={value => {
    if (change.isPending) return;
    if (value) { setOriginal(sample.qc_parent_sample_id ?? null); setSelected(sample.qc_parent_sample_id ?? NONE); setReason(''); }
    setOpen(value);
  }}>
    <DialogTrigger asChild><Button type="button" size="sm" variant="ghost" className="block px-1">
      {sample.qc_parent_sample_id ? 'QC pair details' : 'Unpaired QC sample'}
    </Button></DialogTrigger>
    <DialogContent className="max-w-3xl max-h-[85vh] overflow-y-auto">
      <DialogHeader><DialogTitle>QC relationship — {sample.sample_id}</DialogTitle>
        <DialogDescription>Record the actual native sample. A matching field identifier alone is not evidence of a pair.</DialogDescription></DialogHeader>
      <p className="text-sm">Current native sample: {parent?.sample_id ?? (sample.qc_parent_sample_id ? 'Unavailable' : 'Not linked')}</p>
      {sample.qc_pair_reason && <p className="text-sm text-muted-foreground">Recorded reason: {sample.qc_pair_reason}</p>}
      {canEdit && <div className="space-y-2 border rounded p-3">
        <Label>Native sample</Label>
        <Select value={selected} onValueChange={setSelected} disabled={change.isPending}>
          <SelectTrigger aria-label="Native sample"><SelectValue /></SelectTrigger>
          <SelectContent><SelectItem value={NONE}>No relationship</SelectItem>
            {candidates.map(s => <SelectItem value={s.id} key={s.id}>{s.sample_id} — {s.field_id ?? 'No field ID'}</SelectItem>)}
          </SelectContent>
        </Select>
        <Label htmlFor={`qc-reason-${sample.id}`}>Reason / pairing evidence</Label>
        <Textarea id={`qc-reason-${sample.id}`} value={reason} maxLength={1000} onChange={e => setReason(e.target.value)} disabled={change.isPending} />
        <Button type="button" onClick={() => change.mutate()} disabled={change.isPending || !reason.trim() || selected === (original ?? NONE) || (selected !== NONE && !candidates.some(s => s.id === selected))}>Record relationship</Button>
      </div>}
      {sample.sample_type === 'MS' ? <p className="text-sm text-muted-foreground">Spike recovery is not assessed until the added analyte concentration, reporting basis and approved SOP are recorded.</p> :
        sample.qc_parent_sample_id && canCompare ? <div className="space-y-2">
          <p className="text-sm font-medium">Duplicate RPD — independently approved results at the last check</p>
          <p className="text-xs text-muted-foreground">Advisory calculation. No QC acceptance limit is assumed. It does not authorize release.</p>
          {compare.isSuccess && !compare.isFetching && <p className="text-xs text-muted-foreground">Checked: {new Date(compare.dataUpdatedAt).toLocaleString()}. Refresh after any corrections.</p>}
          <Button size="sm" variant="outline" disabled={compare.isFetching} onClick={() => void compare.refetch()}>Refresh comparison</Button>
          {compare.isFetching ? <p>Checking evidence…</p> : compare.isError ? <p role="alert">Comparison unavailable. Confirm the saved relationship and permissions.</p> :
            !compare.data?.length ? <p>No comparable recorded analytical results.</p> :
            <div className="overflow-x-auto"><table className="w-full text-xs text-left">
              <thead><tr><th>Parameter</th><th>Native</th><th>Duplicate</th><th>Unit</th><th>RPD (%)</th><th>Assessment</th></tr></thead>
              <tbody>{compare.data.map(row => <tr key={row.parameter_config_id} className="border-t"><td>{row.parameter_name}</td><td>{row.native_value ?? '—'}</td><td>{row.duplicate_value ?? '—'}</td><td>{row.unit ?? '—'}</td><td>{row.rpd_percent ?? '—'}</td><td>{row.assessment}</td></tr>)}</tbody>
            </table></div>}
        </div> : <p className="text-sm text-muted-foreground">Record the native sample before requesting a duplicate comparison.</p>}
    </DialogContent>
  </Dialog>;
}
