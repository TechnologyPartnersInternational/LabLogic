import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { indexRuleConfigs } from '@/lib/ruleConfigReadiness';
import { toast } from 'sonner';
import { providerErrorMessage } from '@/lib/errorMessage';

export interface ValidationRuleConfig {
  id: string;
  organization_id?: string | null;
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

/** Existing engine categories; no new scientific limits are introduced. */
export const VALIDATION_RULE_IDS = [
  'hydrocarbon_hierarchy', 'cod_bod_ratio', 'tds_conductivity', 'nitrogen_species',
  'solids_balance', 'alkalinity_ph', 'hardness_balance', 'ionic_balance',
] as const;

export function useInitializeValidationRules() {
  const queryClient = useQueryClient();
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useMutation({
    mutationFn: async () => {
      if (!user?.id || !scope.orgId || !roles.some(r => r.role === 'admin')) throw new Error('Laboratory administrator access required.');
      const {data, error} = await supabase.rpc('initialize_validation_rules_for_actor', {
        _expected_actor: user.id, _expected_lab: scope.orgId,
      });
      if (error || typeof data !== 'number' || !Number.isInteger(data) || data < 0 || data > VALIDATION_RULE_IDS.length) {
        throw new Error('Initialization could not be confirmed. Refresh before retrying.');
      }
      return data;
    },
    onSuccess: (count) => {
      queryClient.invalidateQueries({queryKey:['validation-rule-configs']});
      queryClient.invalidateQueries({queryKey:['all-validations']});
      toast.success(count ? `Initialized ${count} missing validation rules.` : 'Existing validation rules retained.');
    },
    onError: () => {
      queryClient.invalidateQueries({queryKey:['validation-rule-configs']});
      toast.error('Initialization could not be confirmed. Refresh before retrying.');
    },
  });
}

export function useUpdateValidationRuleConfig() {
  const queryClient = useQueryClient();
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const orgId = scope.orgId;

  return useMutation({
    mutationFn: async ({
      config,
      enabled,
      thresholds,
    }: {
      config: ValidationRuleConfig;
      enabled?: boolean;
      thresholds?: Record<string, number>;
    }) => {
      if (!orgId || !user?.id || config.organization_id !== orgId || !roles.some(r => r.role === 'admin')) throw new Error('Laboratory administrator access required.');
      const { data, error } = await supabase.rpc('update_validation_rule_for_actor', {
        _expected_actor: user.id, _expected_lab: orgId, _id: config.id,
        _expected_updated_at: config.updated_at, _expected_enabled: config.enabled,
        _expected_thresholds: config.thresholds ?? {},
        _enabled: enabled ?? config.enabled, _thresholds: thresholds ?? config.thresholds ?? {},
      });
      if (error || data !== true) throw new Error('Validation settings were not saved. Refresh and verify the current rule before retrying.');
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['validation-rule-configs'] });
      queryClient.invalidateQueries({ queryKey: ['all-validations'] });
      toast.success('Validation rule updated');
    },
    onError: (error) => {
      queryClient.invalidateQueries({ queryKey: ['validation-rule-configs'] });
      toast.error(providerErrorMessage(error, 'Validation settings were not saved. Refresh and verify the current rule before retrying.'));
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
