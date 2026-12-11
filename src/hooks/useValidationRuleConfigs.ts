import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useOrganization } from '@/hooks/useOrganization';
import { toast } from 'sonner';

export interface ValidationRuleConfig {
  id: string;
  rule_id: string;
  rule_name: string;
  category: string;
  description: string | null;
  enabled: boolean;
  thresholds: Record<string, number>;
  created_at: string;
  updated_at: string;
}

export function useValidationRuleConfigs() {
  const { organization } = useOrganization();
  const orgId = organization?.id;
  return useQuery({
    queryKey: ['validation-rule-configs', orgId],
    queryFn: async () => {
      if (!orgId) throw new Error('Select a laboratory first.');
      const { data, error } = await supabase
        .from('validation_rule_configs')
        .select('*')
        .eq('organization_id', orgId)
        .order('category', { ascending: true });

      if (error) throw error;
      return data as ValidationRuleConfig[];
    },
    enabled: !!orgId,
  });
}

export function useUpdateValidationRuleConfig() {
  const queryClient = useQueryClient();
  const { organization } = useOrganization();
  const orgId = organization?.id;

  return useMutation({
    mutationFn: async ({
      id,
      enabled,
      thresholds,
    }: {
      id: string;
      enabled?: boolean;
      thresholds?: Record<string, number>;
    }) => {
      if (!orgId) throw new Error('Select a laboratory first.');
      const updates: Partial<ValidationRuleConfig> = {};
      if (enabled !== undefined) updates.enabled = enabled;
      if (thresholds !== undefined) updates.thresholds = thresholds;

      const { data, error } = await supabase
        .from('validation_rule_configs')
        .update(updates)
        .eq('id', id)
        .eq('organization_id', orgId)
        .select()
        .single();

      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['validation-rule-configs'] });
      queryClient.invalidateQueries({ queryKey: ['all-validations'] });
      toast.success('Validation rule updated');
    },
    onError: (error) => {
      toast.error('Failed to update validation rule: ' + error.message);
    },
  });
}

// Hook to get configs as a map for easy lookup in validation engine
export function useValidationRuleConfigsMap() {
  const { data: configs } = useValidationRuleConfigs();
  
  return configs?.reduce((acc, config) => {
    acc[config.rule_id] = config;
    return acc;
  }, {} as Record<string, ValidationRuleConfig>) ?? {};
}
