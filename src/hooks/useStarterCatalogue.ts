import { useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import type { Database, Json } from '@/integrations/supabase/types';

type Parameter = Database['public']['Tables']['parameters']['Insert'];
type Config = Omit<Database['public']['Tables']['parameter_configs']['Insert'], 'parameter_id'>;

export function useRestoreStarterCatalogue() {
  const scope = useCommercialScope();
  const client = useQueryClient();
  return useMutation({
    mutationFn: async () => {
      const { userId, orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase.rpc('restore_starter_catalogue', { _expected_actor: userId, _expected_lab: orgId });
      if (error) throw error;
      if (!data || Array.isArray(data) || typeof data !== 'object' || typeof data.configurations !== 'number' || typeof data.methods !== 'number' || typeof data.parameters !== 'number') throw new Error('Catalogue update could not be verified. Refresh the library before retrying.');
      return { configurations: data.configurations, methods: data.methods, parameters: data.parameters };
    },
    onSuccess: async () => {
      await Promise.all(['parameters', 'methods', 'parameter_configs', 'matrix-catalogue'].map(key => client.invalidateQueries({ queryKey: [key] })));
    },
  });
}

export function useCreateParameterWithMatrices() {
  const scope = useCommercialScope();
  const client = useQueryClient();
  return useMutation({
    mutationFn: async ({ parameter, configs }: { parameter: Parameter; configs: Config[] }) => {
      const {userId, orgId} = await requireCommercialIdentity(scope);
      const {data, error} = await supabase.rpc('create_parameter_with_matrices', {
        _expected_actor: userId, _expected_lab: orgId, _parameter: parameter as Json, _configs: configs as Json,
      });
      if (error) throw error;
      if (!data) throw new Error('Parameter creation could not be verified. Refresh the library before retrying.');
      return data;
    },
    onSuccess: async () => {
      await Promise.all(['parameters','parameter_configs'].map(key => client.invalidateQueries({queryKey:[key]})));
    },
  });
}

export function useConfigureStarterMatrixTests() {
  const scope = useCommercialScope();
  const client = useQueryClient();
  return useMutation({
    mutationFn: async ({matrix, configs}: {
      matrix: string;
      configs: Omit<Database['public']['Tables']['parameter_configs']['Insert'], 'matrix'>[];
    }) => {
      const { userId, orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase.rpc('configure_starter_matrix_tests', {
        _expected_actor: userId, _expected_lab: orgId, _matrix: matrix, _configs: configs as Json,
      });
      if (error) throw error;
      if (data !== configs.length) throw new Error('Unable to verify the configured test count. Refresh before retrying.');
      return data;
    },
    onSuccess: async () => { await client.invalidateQueries({ queryKey: ['parameter_configs'] }); },
  });
}

/** Add independently specified configurations for an existing parameter in one transaction. */
export function useConfigureParameterMatrices() {
  const scope = useCommercialScope();
  const client = useQueryClient();
  return useMutation({
    mutationFn: async ({parameterId, configs}: {parameterId: string; configs: Config[]}) => {
      const {userId, orgId} = await requireCommercialIdentity(scope);
      const {data, error} = await supabase.rpc('configure_parameter_matrices', {
        _expected_actor: userId, _expected_lab: orgId, _parameter_id: parameterId, _configs: configs as Json,
      });
      if (error) throw error;
      if (data !== configs.length) throw new Error('Unable to verify the configured matrix count. Refresh before retrying.');
      return data;
    },
    onSuccess: async () => { await client.invalidateQueries({queryKey: ['parameter_configs']}); },
  });
}
