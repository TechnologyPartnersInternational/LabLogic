import { useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useAuth } from '@/hooks/useAuth';
import { useResultsByProject, type Result } from '@/hooks/useResults';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from '@/components/ui/dialog';

interface SampleLabel { id: string; sample_id: string }
interface Selection { id: string; revision: string; actor: string; lab: string; project: string; label: string }

function unused(row: Result) {
  return row.status === 'draft' && !row.is_calculated && !row.is_below_mdl
    && row.canonical_value == null
    && ![row.entered_value,row.entered_unit,row.canonical_unit,row.entered_at,row.analyst_notes,
      row.qualifier,row.analysis_date,row.batch_id,row.instrument_id,row.rejection_reason,row.rejected_at,row.rejected_by]
      .some(value => value != null && String(value).trim() !== '');
}

export function RemoveUnusedTestsDialog({ projectId, samples }: { projectId: string; samples: SampleLabel[] }) {
  const { user, profile, roles, loading } = useAuth();
  const actor = user?.id;
  const lab = !loading && profile?.id === actor && !profile?.deactivated_at ? profile?.organization_id : null;
  const authorized = !!actor && !!lab && roles.some(role => role.role === 'admin');
  const [open,setOpen] = useState(false);
  const [selection,setSelection] = useState<Selection|null>(null);
  const [pending,setPending] = useState(false);
  const [message,setMessage] = useState('');
  const queryClient = useQueryClient();
  const query = useResultsByProject(open && authorized ? projectId : '');
  const ready = query.isSuccess && !query.isFetching && !query.isError;
  const rows = ready ? query.data ?? [] : [];
  const labels = new Map(samples.map(sample => [sample.id,sample.sample_id]));
  const count = new Map<string,number>();
  for (const row of rows) count.set(row.sample_id,(count.get(row.sample_id) ?? 0)+1);
  const candidates = rows.filter(row => labels.has(row.sample_id) && (count.get(row.sample_id) ?? 0)>1
    && !!row.parameter_config?.parameter && !!row.parameter_config?.method?.code && !!row.updated_at && unused(row));
  const selected = selection ? candidates.find(row => row.id === selection.id && row.updated_at === selection.revision) : undefined;
  const current = !!selected && !!selection && selection.actor === actor && selection.lab === lab && selection.project === projectId;
  function changeOpen(next: boolean) {
    if (pending) return;
    setSelection(null); setMessage(''); setOpen(next);
  }
  async function remove() {
    if (!authorized || !actor || !lab || !selection || !current || !ready || pending) return;
    setPending(true); setMessage('');
    try {
      const { data,error } = await supabase.rpc('remove_unused_sample_test',{
        _expected_actor: actor,_expected_lab: lab,_project_id: projectId,
        _result_id: selection.id,_expected_updated_at: selection.revision,
      });
      if (error || data !== selection.id) throw new Error('Removal not confirmed');
      setMessage('Unused test assignment removed. The change is recorded in the audit trail.');
    } catch {
      setMessage('Removal was refused or could not be confirmed. Refresh the assignments before retrying. Tests with recorded evidence and the last test on a sample cannot be removed.');
    } finally {
      setSelection(null);
      try {
        await Promise.all(['results','samples','sample','sample-progress','project-samples-progress',
          'project-samples','lab-work-order','projects','dashboard-exact-counts','all-validations',
          'releasable-projects','project-report','audit-logs'].map(key => queryClient.invalidateQueries({queryKey:[key]})));
      } finally { setPending(false); }
    }
  }
  if (!authorized) return null;
  return <Dialog open={open} onOpenChange={changeOpen}>
    <DialogTrigger asChild><Button size="sm" variant="outline">Remove Unused Tests</Button></DialogTrigger>
    <DialogContent className="max-w-lg">
      <DialogHeader>
        <DialogTitle>Remove unused test assignment</DialogTitle>
        <DialogDescription>Only unused draft assignments can be removed. A sample must retain at least one test. Entered results, previous analytical evidence and review records are protected by the database.</DialogDescription>
      </DialogHeader>
      {message && <p role="status" className="text-sm">{message}</p>}
      {query.isError ? <div role="alert">Unable to verify test assignments. <Button variant="outline" onClick={() => void query.refetch()}>Refresh</Button></div>
        : !ready ? <p role="status">Verifying current assignments…</p>
        : candidates.length === 0 ? <p>No unused removable assignments were found.</p>
        : <div className="max-h-64 overflow-auto space-y-2">
          {candidates.map(row => {
            const label = labels.get(row.sample_id)+' — '+row.parameter_config?.parameter?.name+' ('+(row.parameter_config?.method?.code ?? 'method unavailable')+')';
            return <Button key={row.id} className="w-full h-auto whitespace-normal justify-start" variant={selection?.id===row.id?'secondary':'outline'}
              disabled={pending} onClick={() => { if (actor && lab) setSelection({id:row.id,revision:row.updated_at,actor,lab,project:projectId,label}); }}>
              {label}
            </Button>;
          })}
        </div>}
      {selection && <p className="text-sm">{current ? 'Confirm removal of '+selection.label : 'The assignment or your access has changed. Select it again after refresh.'}</p>}
      <DialogFooter>
        <Button variant="outline" disabled={pending} onClick={() => changeOpen(false)}>Close</Button>
        <Button variant="destructive" disabled={!current || !ready || pending} onClick={() => void remove()}>Confirm removal</Button>
      </DialogFooter>
    </DialogContent>
  </Dialog>;
}
