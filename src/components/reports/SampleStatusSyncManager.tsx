import { useEffect } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { readReportPages } from '@/lib/reportIntegrity';

/**
 * Component that monitors all active projects and syncs sample statuses
 * when all results for a sample are approved.
 */
export function SampleStatusSyncManager() {
  const queryClient = useQueryClient();
  const { user, profile, loading, isAdmin, isLabSupervisor } = useAuth();
  const orgId = !loading && user && profile?.id === user.id && (isAdmin || isLabSupervisor) ? profile.organization_id : null;

  useEffect(() => {
    if (!orgId) return;
    let active = true;
    let syncing = false;
    let resync = false;
    const syncAllSampleStatuses = async () => {
      if (!active) return;
      if (syncing) { resync = true; return; }
      syncing = true;
      try {
        // Get all samples that are in_progress (not yet completed)
        const samples = await readReportPages((from, to) => supabase
          .from('samples').select('id, status, project_id', { count: 'exact' })
          .eq('organization_id', orgId).in('status', ['received', 'in_progress'])
          .order('id').range(from, to));
        if (!active || samples.length === 0) return;

        // For each sample, check if all results are approved
        for (const sample of samples) {
          if (!active) return;
          const results = await readReportPages((from, to) => supabase
            .from('results').select('id, status, entered_value', { count: 'exact' })
            .eq('organization_id', orgId).eq('sample_id', sample.id)
            .order('id').range(from, to));
          if (!active || !results.length) continue;
          const allApproved = results.every(r => r.status === 'approved' && !!r.entered_value?.trim());

          if (allApproved && sample.status !== 'completed') {
            // Update sample to completed
            const { error: updateError } = await supabase
              .from('samples')
              .update({ status: 'completed' })
              .eq('organization_id', orgId)
              .eq('id', sample.id).eq('status', sample.status);

            if (updateError) {
              console.error('Error updating sample status:', updateError);
            }
          }
        }

        // Invalidate queries to refresh data
        queryClient.invalidateQueries({ queryKey: ['samples'] });
        queryClient.invalidateQueries({ queryKey: ['releasable-projects'] });
        queryClient.invalidateQueries({ queryKey: ['project-samples-progress'] });
      } catch (error) {
        console.error('Error syncing sample status:', error);
      } finally {
        syncing = false;
        if (active && resync) { resync = false; void syncAllSampleStatuses(); }
      }
    };

    // Run sync on mount
    syncAllSampleStatuses();

    // Subscribe to result changes to trigger sync
    const channel = supabase
      .channel(`sample-status-sync-${orgId}-${user?.id}`)
      .on(
        'postgres_changes',
        {
          event: 'UPDATE',
          schema: 'public',
          table: 'results',
          filter: `organization_id=eq.${orgId}`,
        },
        (payload) => {
          // When any result is updated (especially to approved), sync all samples
          if (active && payload.new?.organization_id === orgId && payload.new.status === 'approved') {
            syncAllSampleStatuses();
          }
        }
      )
      .subscribe();

    return () => {
      active = false;
      supabase.removeChannel(channel);
    };
  }, [queryClient, orgId, user?.id]);

  // This is a manager component - renders nothing
  return null;
}
