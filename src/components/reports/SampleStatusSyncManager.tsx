import { useEffect } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { isCurrentReportQuery, isCurrentReportUpdate, reportReadScope } from '@/lib/reportRefreshScope';

let subscriptionSequence = 0;

/** #8/#36: refresh reporting reads only. Database transactions derive sample
 * completion; never attempt to write statuses from a visible subset of rows.
 */
export function ReportLiveRefresh() {
  const queryClient = useQueryClient();
  const { user, profile, roles, loading } = useAuth();
  const {orgId, userId, roleKey, enabled} = reportReadScope(user?.id, profile, roles, loading);

  useEffect(() => {
    if (!enabled || !orgId || !userId) return;
    const scope = {orgId, userId, roleKey, enabled};
    let active = true;
    let pending: ReturnType<typeof setTimeout> | undefined;
    const refresh = () => {
      if (!active || pending !== undefined) return;
      pending = setTimeout(() => {
        pending = undefined;
        if (active) void queryClient.invalidateQueries({predicate: query => isCurrentReportQuery(query.queryKey, scope)});
      }, 150);
    };
    const channel = supabase.channel(`report-read-${orgId}-${userId}-${roleKey}-${++subscriptionSequence}`);
    // Only INSERT/UPDATE are subscribed: delete events cannot be reliably
    // tenant-filtered. Active report queries also poll to cover deletes,
    // missed events, and environments without the relevant publication.
    for (const table of ['results', 'samples', 'projects'] as const) {
      const filter = {schema:'public', table, filter:`organization_id=eq.${orgId}`};
      const onUpdate = (payload: {new: unknown}) => {
        if (active && isCurrentReportUpdate(payload.new, scope)) refresh();
      };
      channel.on('postgres_changes', {...filter, event:'INSERT'}, onUpdate);
      channel.on('postgres_changes', {...filter, event:'UPDATE'}, onUpdate);
    }
    channel.subscribe(status => { if (status === 'SUBSCRIBED') refresh(); });
    return () => {
      active = false;
      if (pending !== undefined) clearTimeout(pending);
      void supabase.removeChannel(channel);
    };
  }, [queryClient, orgId, userId, roleKey, enabled]);
  return null;
}
