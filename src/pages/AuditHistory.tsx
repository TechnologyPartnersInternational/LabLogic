import { WorkspaceHeading, RegisterHeader } from '@/components/workspace/Workspace';
import { ChevronRight } from 'lucide-react';
import { formatLabTimestamp } from '@/lib/labDates';
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { isAuditEntityId, prepareAuditPage, type AuditCursor, type AuditRow } from '@/lib/auditHistory';

const entities = [
  ['', 'All recorded entities'], ['results', 'Results'], ['samples', 'Samples'],
  ['projects', 'Projects'], ['parameters', 'Parameters'], ['parameter_configs', 'Parameter configurations'],
  ['methods', 'Methods'], ['calculation_rule_configs', 'Calculation rules'],
  ['validation_rule_configs', 'Validation rules'], ['validation_errors', 'Recorded validation flags'], ['user_roles', 'User roles'], ['staff_access', 'Staff access'],
] as const;

function AuditEntry({ row }: { row: AuditRow }) {
  return (
    <details className="workspace-audit-entry">
      <summary>
        <span><span className="font-semibold text-sm">{row.entity_type}</span><span className="workspace-secondary">{row.action}</span></span>
        <span className="workspace-audit-secondary text-xs text-muted-foreground break-all">Entity ID: {row.entity_id}</span>
        <time className="workspace-audit-secondary text-xs text-muted-foreground" dateTime={row.created_at} title={row.created_at}>{formatLabTimestamp(row.created_at)}</time>
        <ChevronRight aria-hidden className="workspace-disclosure w-4 h-4 text-muted-foreground"/>
      </summary>
      <div className="workspace-audit-body space-y-3 text-sm">
        <p>Recorded timestamp: {row.created_at}</p>
        <p>Event ID: <span className="break-all">{row.id}</span></p>
        <p>Actor source: {row.actor_source}</p>
        <p>Recorded actor ID: <span className="break-all">{row.user_id ?? 'No individual actor recorded'}</span></p>
        {row.actor_name && <p>Current staff name: {row.actor_name}</p>}
        <p className="whitespace-pre-wrap break-words">Reason: {row.reason ?? 'Not recorded'}</p>
        <div className="grid gap-3 md:grid-cols-2">
          <div className="min-w-0">
            <h3 className="font-medium mb-1">Previous value</h3>
            <pre className="max-h-80 overflow-auto whitespace-pre-wrap break-all rounded bg-muted p-3 text-xs">{row.previous_text ?? 'Not recorded'}</pre>
          </div>
          <div className="min-w-0">
            <h3 className="font-medium mb-1">New value</h3>
            <pre className="max-h-80 overflow-auto whitespace-pre-wrap break-all rounded bg-muted p-3 text-xs">{row.new_text ?? 'Not recorded'}</pre>
          </div>
        </div>
      </div>
    </details>
  );
}

function AuditHistory({ orgId, actorId, scopeKey }: { orgId: string; actorId: string; scopeKey: readonly unknown[] }) {
  const [draftType, setDraftType] = useState('');
  const [draftId, setDraftId] = useState('');
  const [filter, setFilter] = useState({ type: '', id: '' });
  const [cursors, setCursors] = useState<(AuditCursor | null)[]>([null]);
  const cursor = cursors[cursors.length - 1];
  const query = useQuery({
    queryKey: ['audit-history', ...scopeKey, filter.type, filter.id, cursor?.created_at ?? null, cursor?.id ?? null],
    queryFn: async () => {
      const { data, error } = await supabase.rpc('read_audit_page', {
        _expected_actor: actorId, _expected_lab: orgId,
        _entity_type: filter.type || null, _entity_id: filter.id || null,
        _before_created_at: cursor?.created_at ?? null, _before_id: cursor?.id ?? null,
      });
      if (error) throw new Error('Audit history is unavailable');
      return prepareAuditPage(data, orgId, filter, cursor);
    },
    retry: false, staleTime: 0, gcTime: 0,
  });
  const invalidId = !!draftId.trim() && !isAuditEntityId(draftId.trim());
  const rows = query.isError || query.isFetching ? undefined : query.data?.rows;
  const next = query.isError || query.isFetching ? null : query.data?.next ?? null;
  return (
    <div className="lab-workspace">
      <WorkspaceHeading title="Audit History" description="Inspect the retained laboratory audit trail and recorded evidence."/>
      <div className="lab-section-card p-4 space-y-2">
        <p className="text-sm text-muted-foreground">Read-only history of retained events. Timestamps are displayed in Nigerian local time (WAT). The exact stored timestamp is retained with each event. Staff names, when available, are current names; actor IDs and snapshots are the recorded evidence. Legacy gaps are not reconstructed.</p>
        <form className="flex flex-wrap items-end gap-3" onSubmit={event => {
          event.preventDefault();
          if (invalidId) return;
          setFilter({ type: draftType, id: draftId.trim() });
          setCursors([null]);
        }}>
          <div className="space-y-1">
            <label className="text-sm font-medium" htmlFor="audit-entity-type">Entity type</label>
            <select id="audit-entity-type" className="block h-10 rounded-md border bg-background px-3 text-sm" value={draftType} onChange={event => setDraftType(event.target.value)}>
              {entities.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
            </select>
          </div>
          <div className="space-y-1 flex-1 min-w-[210px]">
            <label className="text-sm font-medium" htmlFor="audit-entity-id">Entity ID (optional)</label>
            <Input id="audit-entity-id" value={draftId} onChange={event => setDraftId(event.target.value)} aria-invalid={invalidId} placeholder="Record UUID" />
          </div>
          <Button type="submit" disabled={invalidId}>Apply filters</Button>
          <Button type="button" variant="outline" onClick={() => {
            if (cursors.length === 1) void query.refetch();
            else setCursors([null]);
          }}>Newest events</Button>
        </form>
        {invalidId && <p className="text-sm text-destructive" role="alert">Enter a valid record UUID.</p>}
      </div>
      {query.isPending || query.isFetching ? <p role="status">Loading audit history…</p>
        : query.isError ? <div role="alert" className="lab-section-card p-4 space-y-2">
          <p className="text-destructive">Audit history could not be verified. No cached events are displayed.</p>
          <Button variant="outline" onClick={() => void query.refetch()}>Retry</Button>
        </div>
        : <div className="lab-section-card">
          <RegisterHeader title="Recorded events"/>
          <div className="flex flex-wrap items-center justify-between gap-3 px-4 pb-3 border-b">
            <p role="status" className="text-sm text-muted-foreground">Page {cursors.length} · {rows?.length ?? 0} events</p>
            <div className="flex gap-2">
              <Button variant="outline" disabled={cursors.length===1 || query.isFetching} onClick={() => setCursors(previous => previous.slice(0,-1))}>Previous page</Button>
              <Button variant="outline" disabled={!next || query.isFetching} onClick={() => { if (next) setCursors(previous => {
                const current = previous[previous.length - 1];
                return current?.id === next.id && current.created_at === next.created_at
                  ? previous : [...previous, next];
              }); }}>Next page</Button>
            </div>
          </div>
          {rows?.length ? rows.map(row => <AuditEntry key={row.id} row={row} />) : <p className="lab-section-card p-4 text-muted-foreground">No retained audit events match these filters.</p>}
        </div>}
    </div>
  );
}

export default function AuditHistoryPage() {
  const { user, profile, roles, loading, isAdmin, isQaOfficer } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  if (loading) return <p role="status">Verifying audit access…</p>;
  if (!user || !scope.orgId || (!isAdmin && !isQaOfficer)) {
    return <p role="alert">Laboratory administrator or QA access is required.</p>;
  }
  return <AuditHistory key={JSON.stringify(scope.key)} orgId={scope.orgId} actorId={user.id} scopeKey={scope.key} />;
}
