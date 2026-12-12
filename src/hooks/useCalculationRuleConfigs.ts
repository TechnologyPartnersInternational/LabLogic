import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { indexRuleConfigs } from '@/lib/ruleConfigReadiness';
import { CALCULATION_RULES } from '@/lib/labCalculations';
import { toast } from 'sonner';

export interface CalculationRuleConfig {
  id: string;
  organization_id: string;
  rule_id: string;
  rule_name: string;
  category: string;
  enabled: boolean;
  overrides: Record<string, number>;
  created_at: string;
  updated_at: string;
}

export function useCalculationRuleConfigs(seedMissing = true) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const orgId = scope.orgId;

  return useQuery({
    queryKey: ['calculation-rule-configs', ...scope.key, seedMissing],
    queryFn: async () => {
      if (!orgId) throw new Error('Select a laboratory first.');

      const data = await readReportPages((from, to) => supabase
        .from('calculation_rule_configs').select('*', { count: 'exact' })
        .eq('organization_id', orgId).order('category').order('id').range(from, to));
      indexRuleConfigs(data);

      // Auto-seed: if no configs exist yet, create them from the CALCULATION_RULES registry
      if (seedMissing && data.length === 0) {
        const seeds = CALCULATION_RULES.map(rule => ({
          organization_id: orgId,
          rule_id: rule.id,
          rule_name: rule.name,
          category: rule.category,
          enabled: true,
          overrides: {} as Record<string, number>,
        }));

        const { data: seeded, error: seedError } = await supabase
          .from('calculation_rule_configs')
          .insert(seeds)
          .select();

        if (seedError) throw seedError;
        if (!seeded || seeded.length !== seeds.length) throw new Error('Incomplete calculation rule initialization.');
        indexRuleConfigs(seeded);
        return seeded as CalculationRuleConfig[];
      }

      return (data ?? []) as CalculationRuleConfig[];
    },
    enabled: scope.enabled,
  });
}

export function useUpdateCalculationRuleConfig() {
  const queryClient = useQueryClient();
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const orgId = scope.orgId;

  return useMutation({
    mutationFn: async ({
      id,
      enabled,
      overrides,
    }: {
      id: string;
      enabled?: boolean;
      overrides?: Record<string, number>;
    }) => {
      if (!orgId) throw new Error('Select a laboratory first.');
      const updates: Record<string, unknown> = {};
      if (enabled !== undefined) updates.enabled = enabled;
      if (overrides !== undefined) updates.overrides = overrides;

      const { data, error } = await supabase
        .from('calculation_rule_configs')
        .update(updates)
        .eq('id', id)
        .eq('organization_id', orgId)
        .select()
        .single();

      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['calculation-rule-configs'] });
      queryClient.invalidateQueries({ queryKey: ['all-validations'] });
      toast.success('Calculation rule updated');
    },
    onError: (error) => {
      toast.error('Failed to update: ' + error.message);
    },
  });
}

/** Map of rule_id → config for engine integration */
export function useCalculationRuleConfigsMap() {
  const { data: configs, isSuccess } = useCalculationRuleConfigs(false);

  return isSuccess && configs ? indexRuleConfigs(configs) : {};
}
