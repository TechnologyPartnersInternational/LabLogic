import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Database } from '@/integrations/supabase/types';
import { useAuth } from '@/hooks/useAuth';
import { readReportPages } from '@/lib/reportIntegrity';
import { analyticalReadScope } from '@/lib/analyticalReadScope';

type ParameterConfig = Database['public']['Tables']['parameter_configs']['Row'];
type ParameterConfigInsert = Database['public']['Tables']['parameter_configs']['Insert'];
type ParameterConfigUpdate = Database['public']['Tables']['parameter_configs']['Update'];

export interface ParameterConfigWithRelations extends ParameterConfig {
  parameter?: Database['public']['Tables']['parameters']['Row'];
  method?: Database['public']['Tables']['methods']['Row'];
}

export function useParameterConfigs() {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['parameter_configs', scope.orgId, ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory is required.');
      const data = await readReportPages((from, to) => supabase
        .from('parameter_configs')
        .select('*, parameter:parameters(*), method:methods(*)', { count: 'exact' })
        .eq('organization_id', scope.orgId!)
        .order('created_at').order('id').range(from, to));
      return data as ParameterConfigWithRelations[];
    },
  });
}

export function useParameterConfigsByParameter(parameterId: string | null) {
  const { profile } = useAuth();
  const orgId = profile?.organization_id;
  return useQuery({
    queryKey: ['parameter_configs', orgId, 'by_parameter', parameterId],
    queryFn: async () => {
      if (!parameterId) return [];
      
      const { data, error } = await supabase
        .from('parameter_configs')
        .select(`
          *,
          parameter:parameters(*),
          method:methods(*)
        `)
        .eq('organization_id', orgId!)
        .eq('parameter_id', parameterId);
      
      if (error) throw error;
      return data as ParameterConfigWithRelations[];
    },
    enabled: !!parameterId && !!orgId,
  });
}

export function useCreateParameterConfig() {
  const queryClient = useQueryClient();
  const { profile } = useAuth();
  
  return useMutation({
    mutationFn: async (config: ParameterConfigInsert) => {
      const orgId = profile?.organization_id;
      if (!orgId) throw new Error('Select a laboratory first.');
      const { data: existing, error: lookupError } = await supabase.from('parameter_configs')
        .select('id').eq('organization_id', orgId).eq('parameter_id', config.parameter_id).eq('matrix', config.matrix).limit(1);
      if (lookupError) throw lookupError;
      if (existing?.length) throw new Error('A configuration already exists for this parameter and matrix. Review the existing method before creating another.');
      const { data, error } = await supabase
        .from('parameter_configs')
        .insert({ ...config, organization_id: orgId })
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['parameter_configs'] });
    },
  });
}

export function useUpdateParameterConfig() {
  const queryClient = useQueryClient();
  const { profile } = useAuth();
  
  return useMutation({
    mutationFn: async ({ id, ...updates }: { id: string } & ParameterConfigUpdate) => {
      if (!profile?.organization_id) throw new Error('Select a laboratory first.');
      const { data, error } = await supabase
        .from('parameter_configs')
        .update(updates)
        .eq('organization_id', profile.organization_id)
        .eq('id', id)
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['parameter_configs'] });
    },
  });
}

export function useDeleteParameterConfig() {
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: async (id: string) => {
      const { error } = await supabase
        .from('parameter_configs')
        .delete()
        .eq('id', id);
      
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['parameter_configs'] });
    },
  });
}
