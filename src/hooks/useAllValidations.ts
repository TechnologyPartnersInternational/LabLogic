import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { fetchIdPages } from '@/lib/fetchIdPages';
import { ValidationResult } from '@/lib/scientificValidation';
import { readAnalyticalValue } from '@/lib/calculationContext';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { validateContextualResults, ContextValidationRow } from '@/lib/contextualScientificValidation';
import { useCalculationRuleConfigs } from '@/hooks/useCalculationRuleConfigs';
import { useValidationRuleConfigs } from '@/hooks/useValidationRuleConfigs';

export interface SampleValidationData {
  sampleId: string;
  sampleName: string;
  projectId: string;
  projectCode: string;
  projectTitle: string;
  matrix: string;
  validations: ValidationResult[];
}

export function useAllValidations() {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const orgId = scope.orgId;
  const rules = useValidationRuleConfigs();
  const calculations = useCalculationRuleConfigs(false);
  const configsMap = Object.fromEntries((rules.data ?? []).map(rule => [rule.rule_id, rule]));
  const calculationConfigs = Object.fromEntries((calculations.data ?? []).map(rule => [rule.rule_id, rule]));
  const configError = rules.isError || calculations.isError;
  const configLoading = rules.isPending || calculations.isPending;

  const query = useQuery({
    queryKey: ['all-validations', ...scope.key, configsMap, calculationConfigs],
    queryFn: async ({ signal }) => {
      if (!orgId) throw new Error('Select a laboratory first.');
      // Fetch all results with sample and project info
      const results = await fetchIdPages(async (after, limit) => {
        const request = supabase
        .from('results')
        .select(`
          id,
          sample_id,
          entered_value,
          entered_unit,
          canonical_value,
          canonical_unit,
          is_calculated,
          is_below_mdl,
          qualifier,
          parameter_config:parameter_configs(
            id,
            parameter_id,
            matrix,
            mdl,
            loq,
            canonical_unit,
            parameter:parameters(id, name, abbreviation, lab_section, analyte_group)
          )
        `)
        .eq('organization_id', orgId)
        .not('entered_value', 'is', null)
        .order('id').limit(limit).abortSignal(signal);
        const { data, error } = await (after ? request.gt('id', after) : request);
        if (error) throw error;
        return data ?? [];
      }, signal);

      // Fetch samples with project info
      const samples = await fetchIdPages(async (after, limit) => {
        const request = supabase
        .from('samples')
        .select(`
          id,
          sample_id,
          matrix,
          project_id,
          project:projects(id, code, title)
        `).eq('organization_id', orgId).order('id').limit(limit).abortSignal(signal);
        const { data, error } = await (after ? request.gt('id', after) : request);
        if (error) throw error;
        return data ?? [];
      }, signal);

      // Create sample lookup map
      const sampleMap = new Map(samples?.map(s => [s.id, s]) || []);

      // Group results by sample
      const resultsBySample = new Map<string, typeof results>();
      for (const result of results || []) {
        const existing = resultsBySample.get(result.sample_id) || [];
        existing.push(result);
        resultsBySample.set(result.sample_id, existing);
      }

      // Run validations for each sample
      const allSampleValidations: SampleValidationData[] = [];

      for (const [sampleId, sampleResults] of resultsBySample) {
        const sample = sampleMap.get(sampleId);
        if (!sample || !sample.project) continue;

        // Convert to SampleResult format for validation engine
        const sampleResultsForValidation: ContextValidationRow[] = sampleResults
          .filter(r => r.parameter_config?.parameter && r.parameter_config.matrix === sample.matrix)
          .map(r => ({
            parameterId: r.parameter_config!.parameter_id,
            parameterName: r.parameter_config!.parameter!.name,
            abbreviation: r.parameter_config!.parameter!.abbreviation,
            ...readAnalyticalValue({entered:r.entered_value, enteredUnit:r.entered_unit, canonical:r.canonical_value,
              canonicalUnit:r.canonical_unit, belowMdl:r.is_below_mdl, mdl:r.parameter_config?.mdl,
              loq:r.parameter_config?.loq, qualifier:r.qualifier,
              configUnit:r.parameter_config?.canonical_unit}),
            source: r.is_calculated ? 'calculated' : 'measured',
            analyteGroup: r.parameter_config!.parameter!.analyte_group,
          }));

        // Run the same normalized water QA checks used at results entry.
        const validations = validateContextualResults(sampleResultsForValidation, configsMap, {matrix:sample.matrix}, calculationConfigs);

        if (validations.length > 0) {
          allSampleValidations.push({
            sampleId,
            sampleName: sample.sample_id,
            projectId: sample.project_id,
            projectCode: sample.project.code,
            projectTitle: sample.project.title,
            matrix: sample.matrix,
            validations,
          });
        }
      }

      return allSampleValidations;
    },
    enabled: scope.enabled && rules.isSuccess && calculations.isSuccess,
    refetchOnMount: 'always',
  });
  return { ...query, isLoading: !!orgId && !configError && (configLoading || query.isPending),
    isError: configError || query.isError || !orgId,
    refetch: async () => { await Promise.all([rules.refetch(), calculations.refetch()]); if (rules.isSuccess && calculations.isSuccess) await query.refetch(); },
  };
}

// Get summary statistics
export function useValidationSummary() {
  const { data: validations = [], isLoading } = useAllValidations();

  const summary = {
    totalWarnings: 0,
    totalInfo: 0,
    projectsAffected: new Set<string>(),
    samplesAffected: validations.length,
    byCategory: {} as Record<string, number>,
  };

  for (const sample of validations) {
    for (const v of sample.validations) {
      if (v.severity === 'warning') {
        summary.totalWarnings++;
      } else {
        summary.totalInfo++;
      }
      summary.projectsAffected.add(sample.projectId);
      summary.byCategory[v.category] = (summary.byCategory[v.category] || 0) + 1;
    }
  }

  return {
    summary: {
      ...summary,
      projectsAffected: summary.projectsAffected.size,
    },
    isLoading,
  };
}
