import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Database } from '@/integrations/supabase/types';
import { readReportPages } from '@/lib/reportIntegrity';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';

type Client = Database['public']['Tables']['clients']['Row'];
type ClientInsert = Database['public']['Tables']['clients']['Insert'];
type ClientUpdate = Database['public']['Tables']['clients']['Update'];

export function useClients() {
  const scope = useCommercialScope();
  return useQuery({
    queryKey: ['clients', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      return readReportPages((from, to) => supabase.from('clients').select('*', { count: 'exact' }).eq('organization_id', orgId).order('name').order('id').range(from, to));
    },
  });
}

export function useClient(id: string | null) {
  const scope = useCommercialScope();
  return useQuery({
    queryKey: ['clients', id, ...scope.key],
    queryFn: async () => {
      if (!id || !scope.orgId) throw new Error('Laboratory client access required');
      
      const { data, error } = await supabase
        .from('clients')
        .select('*')
        .eq('organization_id', scope.orgId).eq('id', id)
        .single();
      
      if (error) throw error;
      return data as Client;
    },
    enabled: !!id && scope.enabled,
  });
}

export function useCreateClient() {
  const scope = useCommercialScope();
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: async (client: Omit<ClientInsert, 'organization_id' | 'created_by'>) => {
      const { orgId, userId } = await requireCommercialIdentity(scope);
      
      const { data, error } = await supabase
        .from('clients')
        .insert({ name: client.name, contact_name: client.contact_name, email: client.email, phone: client.phone, address: client.address, organization_id: orgId, created_by: userId })
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['clients'] });
    },
  });
}

export function useUpdateClient() {
  const scope = useCommercialScope();
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: async ({ id, ...updates }: { id: string } & ClientUpdate) => {
      const { orgId } = await requireCommercialIdentity(scope);
      const { name, contact_name, email, phone, address } = updates;
      const { data, error } = await supabase
        .from('clients')
        .update({ name, contact_name, email, phone, address })
        .eq('organization_id', orgId).eq('id', id)
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['clients'] });
    },
  });
}
