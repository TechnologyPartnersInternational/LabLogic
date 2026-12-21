import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Database } from '@/integrations/supabase/types';
import { maxSampleSequence } from '@/lib/sampleRegistration';
import { useAuth } from '@/hooks/useAuth';
import { readReportPages } from '@/lib/reportIntegrity';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';

type SampleInsert = Database['public']['Tables']['samples']['Insert'];
type SampleUpdate = Database['public']['Tables']['samples']['Update'];

export interface Sample {
  id: string;
  sample_id: string;
  field_id: string | null;
  project_id: string;
  matrix: string;
  location: string | null;
  depth: string | null;
  collection_date: string;
  collection_time: string | null;
  status: string;
  sample_type: string;
  qc_parent_sample_id?: string | null;
  qc_pair_reason?: string | null;
  qc_paired_by?: string | null;
  qc_paired_at?: string | null;
  preservation_type: string | null;
  container_type: string[] | null;
  created_at: string;
  updated_at: string;
  project?: {
    id: string;
    code: string;
    title: string;
    client_id: string;
  };
}

export function useSamples(refreshStatus = false) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['samples', ...scope.key],
    refetchInterval: refreshStatus ? 60_000 : false,
    refetchIntervalInBackground: false,
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      const data = await readReportPages((from, to) => supabase.from('samples')
        .select('*, project:projects(id, code, title, client_id)', { count: 'exact' })
        .eq('organization_id', orgId).order('created_at', { ascending: false })
        .order('id').range(from, to));
      return data as Sample[];
    },
  });
}

export function useSample(id: string) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['sample', id, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const { data, error } = await supabase
        .from('samples')
        .select(`
          *,
          project:projects(id, code, title, client_id, location)
        `)
        .eq('organization_id', scope.orgId).eq('id', id)
        .single();

      if (error) throw error;
      return data as Sample;
    },
    enabled: !!id && scope.enabled,
  });
}

export function useSamplesByProject(projectId: string, refreshStatus = false) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['samples', 'project', projectId, ...scope.key],
    refetchInterval: refreshStatus ? 60_000 : false,
    refetchIntervalInBackground: false,
    queryFn: async () => {
      if (!scope.orgId || !projectId) throw new Error('Laboratory and project are required.');
      return readReportPages((from, to) => supabase
        .from('samples').select('*', { count: 'exact' })
        .eq('organization_id', scope.orgId!).eq('project_id', projectId)
        .order('sample_id').order('id').range(from, to));
    },
    enabled: !!projectId && scope.enabled,
  });
}

// This is a preview only. The registration RPC refuses IDs already used in the project.
export function useSampleCountByProject(projectId: string) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['samples', 'count', projectId, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId || !projectId) throw new Error('Laboratory and project required');
      const rows = await readReportPages((from, to) => supabase.from('samples')
        .select('id, sample_id', { count: 'exact' }).eq('organization_id', scope.orgId!)
        .eq('project_id', projectId).order('id').range(from, to));
      return maxSampleSequence(rows);
    },
    enabled: !!projectId && scope.enabled,
    staleTime: 0,
    refetchOnMount: 'always',
  });
}

/** Create sample metadata and matching draft tests in a single RLS-bound transaction. */
export function useRegisterSamples() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  return useMutation({
    // A lost response does not establish that the transaction rolled back.
    retry: false,
    mutationFn: async ({ samples, configIds }: { samples: SampleInsert[]; configIds: string[] }) => {
      const { userId, orgId } = await requireCommercialIdentity(scope);
      const projectId = samples[0]?.project_id;
      const ids = samples.map(sample => sample.sample_id.trim());
      if (!projectId || !samples.length || ids.some(id => !id) || new Set(ids).size !== ids.length ||
          samples.some(sample => sample.project_id !== projectId) ||
          !configIds.length || new Set(configIds).size !== configIds.length) {
        throw new Error('Choose a single project, distinct sample IDs and current tests.');
      }
      const { data, error } = await supabase.rpc('register_samples_with_tests', {
        _expected_actor: userId, _expected_lab: orgId,
        _project_id: projectId, _samples: samples, _config_ids: configIds,
      });
      if (error) throw error;
      if (data !== samples.length) throw new Error('Unexpected sample registration response');
      await requireCommercialIdentity(scope);
      return data;
    },
    onSettled: () => {
      for (const key of ['samples','results','sample-progress','project-samples-progress','lab-work-order','projects','dashboard-exact-counts','releasable-projects','project-report']) {
        void queryClient.invalidateQueries({ queryKey: [key] });
      }
    },
  });
}

export function useCreateSample() {
  const queryClient = useQueryClient();
  const { profile } = useAuth();

  return useMutation({
    mutationFn: async (sample: SampleInsert) => {
      const { data, error } = await supabase
        .from('samples')
        .insert({ ...sample, organization_id: profile?.organization_id })
        .select()
        .single();

      if (error) throw error;
      return data;
    },
    onSuccess: (data) => {
      queryClient.invalidateQueries({ queryKey: ['samples'] });
      queryClient.invalidateQueries({ queryKey: ['samples', 'project', data.project_id] });
    },
  });
}

export function useCreateSamplesBatch() {
  const queryClient = useQueryClient();
  const { profile } = useAuth();

  return useMutation({
    mutationFn: async (samples: SampleInsert[]) => {
      const samplesWithOrg = samples.map(sample => ({
        ...sample,
        organization_id: profile?.organization_id
      }));

      const { data, error } = await supabase
        .from('samples')
        .insert(samplesWithOrg)
        .select();

      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['samples'] });
    },
  });
}

export function useUpdateSample() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async ({ id, ...updates }: { id: string } & SampleUpdate) => {
      const { data, error } = await supabase
        .from('samples')
        .update(updates)
        .eq('id', id)
        .select()
        .single();

      if (error) throw error;
      return data;
    },
    onSuccess: (data) => {
      queryClient.invalidateQueries({ queryKey: ['samples'] });
      queryClient.invalidateQueries({ queryKey: ['sample', data.id] });
      queryClient.invalidateQueries({ queryKey: ['samples', 'project', data.project_id] });
    },
  });
}

export function useDeleteSample() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async (id: string) => {
      const { error } = await supabase
        .from('samples')
        .delete()
        .eq('id', id);

      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['samples'] });
    },
  });
}
