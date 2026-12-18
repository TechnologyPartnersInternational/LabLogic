import { useEffect } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { isCurrentDashboardQuery, isCurrentReportQuery, isCurrentReportUpdate, reportReadScope } from '@/lib/reportRefreshScope';

let subscriptionSequence = 0;

/** Reports use a read-only subscription scoped to the reporting identity. */
export function ReportLiveRefresh() {
  return <ScopedLiveRefresh view="reports"/>;
}

/** Historical dashboard entry point. Never synchronize sample status in the browser. */
export function SampleStatusSyncManager() {
  return <ScopedLiveRefresh view="dashboard"/>;
}

function ScopedLiveRefresh({view}: {view: 'reports' | 'dashboard'}) {
  const queryClient = useQueryClient();
  const { user, profile, roles, loading } = useAuth();
  const analytical = analyticalReadScope(user?.id, profile, roles, loading);
  const reporting = reportReadScope(user?.id, profile, roles, loading);
  const {orgId, userId, roleKey, enabled} = view === 'reports'
    ? reporting
    : {orgId: analytical.orgId, userId: user?.id, roleKey: analytical.key[2], enabled: analytical.enabled};

  useEffect(() => {
    if (!enabled || !orgId || !userId) return;
    const scope = {orgId, userId, roleKey, enabled};
    const matches = (key: readonly unknown[]) => view === 'reports'
      ? isCurrentReportQuery(key, scope)
      : isCurrentDashboardQuery(key, scope) || isCurrentReportQuery(key, reporting);
    let active = true;
    let pending: ReturnType<typeof setTimeout> | undefined;
    const refresh = () => {
      if (!active || pending !== undefined) return;
      pending = setTimeout(() => {
        pending = undefined;
        if (active) void queryClient.invalidateQueries({predicate: query => matches(query.queryKey)});
      }, 150);
    };
    const channel = supabase.channel(`${view}-read-${orgId}-${userId}-${roleKey}-${++subscriptionSequence}`);
    // DELETE events cannot be reliably tenant-filtered. Reports already poll;
    // the dashboard gets a bounded, visible-tab fallback for missed events.
    // Reports need only an invalidation token, never raw analytical records.
    const tables = view === 'reports' ? ['report_refresh_signals'] : ['results', 'samples', 'projects', 'validation_errors'];
    for (const table of tables) {
      const filter = {schema:'public', table, filter:`organization_id=eq.${orgId}`};
      const onUpdate = (payload: {new: unknown}) => {
        if (active && isCurrentReportUpdate(payload.new, scope)) refresh();
      };
      channel.on('postgres_changes', {...filter, event:'INSERT'}, onUpdate);
      channel.on('postgres_changes', {...filter, event:'UPDATE'}, onUpdate);
    }
    channel.subscribe(status => { if (status === 'SUBSCRIBED') refresh(); });
    const fallback = view === 'dashboard' ? setInterval(() => {
      if (document.visibilityState !== 'hidden') refresh();
    }, 60_000) : undefined;
    return () => {
      active = false;
      if (pending !== undefined) clearTimeout(pending);
      if (fallback !== undefined) clearInterval(fallback);
      void supabase.removeChannel(channel);
    };
  }, [queryClient, orgId, userId, roleKey, enabled, view, reporting.orgId, reporting.userId, reporting.roleKey, reporting.enabled]);
  return null;
}
