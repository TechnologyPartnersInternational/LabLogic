import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Database } from '@/integrations/supabase/types';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { readReportPages } from '@/lib/reportIntegrity';

type Method = Database['public']['Tables']['methods']['Row'];
type MethodInsert = Database['public']['Tables']['methods']['Insert'];
type MethodUpdate = Database['public']['Tables']['methods']['Update'];

export function useMethods() {
  const scope = useCommercialScope();
  return useQuery({
    queryKey: ['methods', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      return readReportPages((from, to) => supabase.from('methods')
        .select('*', { count: 'exact' }).eq('organization_id', orgId)
        .order('code').order('id').range(from, to));
    },
  });
}

export function useCreateMethod() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  
  return useMutation({
    mutationFn: async (method: MethodInsert) => {
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase
        .from('methods')
        .insert({ ...method, organization_id: orgId })
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['methods'] });
    },
  });
}

export function useUpdateMethod() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  
  return useMutation({
    mutationFn: async ({ id, ...updates }: { id: string } & MethodUpdate) => {
      const { orgId } = await requireCommercialIdentity(scope);
      delete updates.organization_id;
      const { data, error } = await supabase
        .from('methods')
        .update(updates)
        .eq('organization_id', orgId).eq('id', id)
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['methods'] });
    },
  });
}

export function useDeleteMethod() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  
  return useMutation({
    mutationFn: async (id: string) => {
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase
        .from('methods')
        .delete()
        .eq('organization_id', orgId).eq('id', id).select('id');
      if (error) throw error;
      if (data?.length !== 1) throw new Error('Record was not deleted. Check laboratory access and dependencies.');
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['methods'] });
    },
  });
}
