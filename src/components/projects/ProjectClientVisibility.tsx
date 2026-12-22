import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Building2 } from 'lucide-react';
import { useAuth } from '@/hooks/useAuth';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import type { Project } from '@/hooks/useProjects';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';

/** Deliberately restricted to the selected project, not the client register or global search. */
export function ProjectClientVisibility({ project }: { project: Project }) {
  const { isAdmin, isAnalyst, isLabSupervisor, isQaOfficer, user, profile } = useAuth();
  const scope = useCommercialScope();
  const queryClient = useQueryClient();
  const [reason, setReason] = useState('');
  const [notice, setNotice] = useState('');
  const visible = project.analyst_client_name_visible === true;
  const active = project.status === 'active';
  // Do not display a contact-bearing relation cached under a prior grant.
  // An analyst-only session must use the separately authorized name projection.
  const mayReadContact = scope.enabled && (isAdmin || isLabSupervisor || isQaOfficer);
  const fullName = mayReadContact ? project.client?.name : undefined;
  const nameQuery = useQuery({
    queryKey: ['operational-client-name', ...scope.key, project.id, project.client_id, project.updated_at],
    enabled: scope.enabled && isAnalyst && !fullName && visible && active,
    gcTime: 0,
    staleTime: 0,
    retry: false,
    refetchOnWindowFocus: 'always',
    refetchInterval: 15000,
    queryFn: async () => {
      if (!scope.userId || !scope.orgId) throw new Error('Laboratory session required');
      const { data, error } = await supabase.rpc('get_operational_client_name_for_actor', {
        _expected_actor: scope.userId, _expected_lab: scope.orgId, _project_id: project.id,
      });
      if (error) throw error;
      return data;
    },
  });
  const change = useMutation({
    mutationFn: async () => {
      const { orgId, userId } = await requireCommercialIdentity(scope);
      if (!isAdmin || user?.id !== profile?.id) throw new Error('Administrator required');
      const next = !visible;
      const { data, error } = await supabase.rpc('set_project_client_name_visibility_for_actor', {
        _expected_actor: userId, _expected_lab: orgId, _project_id: project.id,
        _expected_client: project.client_id, _expected_updated_at: project.updated_at,
        _expected_visible: visible, _visible: next, _reason: reason.trim(),
      });
      if (error || data !== next) throw new Error('Disclosure change not confirmed');
      return next;
    },
    onSuccess: async next => {
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ['project', project.id] }),
        queryClient.invalidateQueries({ queryKey: ['projects'] }),
        queryClient.invalidateQueries({ queryKey: ['operational-client-name'] }),
      ]);
      setReason('');
      setNotice(next ? 'Name-only disclosure authorized for assigned analysts.' : 'Name-only disclosure withdrawn.');
    },
    onError: () => setNotice('Disclosure change could not be confirmed. Refresh the project and try again.'),
  });
  const name = fullName || (scope.enabled && isAnalyst && visible && active &&
    !nameQuery.isFetching && !nameQuery.isError ? nameQuery.data : null);
  return (
    <div>
      <p className="text-sm text-muted-foreground">Client</p>
      <p className="font-medium flex items-center gap-2">
        <Building2 className="w-4 h-4 text-muted-foreground" />
        <span id="project-client-display-name">{name || 'Restricted or unavailable'}</span>
      </p>
      {scope.enabled && isAdmin && (active || visible) && (
        <div className="mt-3 space-y-2">
          <p className="text-xs text-muted-foreground">Analyst name-only disclosure: {visible && active ? 'authorized' : 'restricted'}. Contacts remain restricted. Only assigned analysts on active work can retrieve the name.</p>
          <Label htmlFor="client-disclosure-reason">Operational reason</Label>
          <Input id="client-disclosure-reason" value={reason} maxLength={500} disabled={change.isPending}
            onChange={event => { setReason(event.target.value); setNotice(''); }}
            placeholder="Why is the name needed, or why withdraw access?" />
          <Button type="button" size="sm" variant="outline"
            disabled={change.isPending || !reason.trim() || (!active && !visible)}
            onClick={() => change.mutate()}>
            {visible ? 'Withdraw analyst name access' : 'Authorize analyst name access'}
          </Button>
          {notice && <p role="status" className="text-sm">{notice}</p>}
        </div>
      )}
    </div>
  );
}
