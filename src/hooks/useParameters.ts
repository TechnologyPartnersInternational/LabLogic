import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Database } from '@/integrations/supabase/types';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { readReportPages } from '@/lib/reportIntegrity';

type Parameter = Database['public']['Tables']['parameters']['Row'];
type ParameterInsert = Database['public']['Tables']['parameters']['Insert'];
type ParameterUpdate = Database['public']['Tables']['parameters']['Update'];

export function useParameters() {
  const scope = useCommercialScope();
  return useQuery({
    queryKey: ['parameters', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      return readReportPages((from, to) => supabase.from('parameters')
        .select('*', { count: 'exact' }).eq('organization_id', orgId)
        .order('name').order('id').range(from, to));
    },
  });
}

export function useCreateParameter() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  
  return useMutation({
    mutationFn: async (parameter: ParameterInsert) => {
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase
        .from('parameters')
        .insert({ ...parameter, organization_id: orgId })
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['parameters'] });
    },
  });
}

export function useUpdateParameter() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  
  return useMutation({
    mutationFn: async ({ id, ...updates }: { id: string } & ParameterUpdate) => {
      const { orgId } = await requireCommercialIdentity(scope);
      delete updates.organization_id;
      const { data, error } = await supabase
        .from('parameters')
        .update(updates)
        .eq('organization_id', orgId).eq('id', id)
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['parameters'] });
    },
  });
}

export function useDeleteParameter() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  
  return useMutation({
    mutationFn: async (id: string) => {
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase
        .from('parameters')
        .delete()
        .eq('organization_id', orgId).eq('id', id).select('id');
      if (error) throw error;
      if (data?.length !== 1) throw new Error('Record was not deleted. Check laboratory access and dependencies.');
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['parameters'] });
    },
  });
}
