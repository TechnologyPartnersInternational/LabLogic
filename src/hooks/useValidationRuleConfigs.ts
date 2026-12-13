import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { indexRuleConfigs } from '@/lib/ruleConfigReadiness';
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
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const orgId = scope.orgId;
  return useQuery({
    queryKey: ['validation-rule-configs', ...scope.key],
    queryFn: async () => {
      if (!orgId) throw new Error('Select a laboratory first.');
      const data = await readReportPages((from, to) => supabase
        .from('validation_rule_configs').select('*', { count: 'exact' })
        .eq('organization_id', orgId).order('category').order('id').range(from, to));
      indexRuleConfigs(data);
      return data as ValidationRuleConfig[];
    },
    enabled: scope.enabled,
  });
}

export function useUpdateValidationRuleConfig() {
  const queryClient = useQueryClient();
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const orgId = scope.orgId;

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
