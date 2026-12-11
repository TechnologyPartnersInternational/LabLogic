import { useMemo } from 'react';
import { 
  ValidationResult,
  ValidationRuleConfig
} from '@/lib/scientificValidation';
import { validateContextualResults, ContextValidationRow } from '@/lib/contextualScientificValidation';
import { resultToContextRow } from '@/hooks/useLabCalculations';
import { useCalculationRuleConfigsMap } from '@/hooks/useCalculationRuleConfigs';
import { Result } from '@/hooks/useResults';
import { useValidationRuleConfigs } from '@/hooks/useValidationRuleConfigs';

/**
 * Hook to run scientific validations on sample results
 * Groups results by sample and validates each sample independently
 */
export function useScientificValidation(
  results: Result[],
  sampleId?: string,
  samples?: readonly {id:string;matrix:string}[],
  localEdits?: Record<string, Record<string, string>>,
): {
  validations: ValidationResult[];
  validationsBySample: Map<string, ValidationResult[]>;
  hasWarnings: boolean;
  warningCount: number;
  infoCount: number;
} {
  const { data: dbConfigs } = useValidationRuleConfigs();
  const calculationConfigs = useCalculationRuleConfigsMap();

  // Convert DB configs to the format expected by validation engine
  const configs = useMemo(() => {
    if (!dbConfigs) return undefined;
    return dbConfigs.reduce((acc, config) => {
      acc[config.rule_id] = {
        rule_id: config.rule_id,
        enabled: config.enabled,
        thresholds: config.thresholds || {},
      };
      return acc;
    }, {} as Record<string, ValidationRuleConfig>);
  }, [dbConfigs]);

  return useMemo(() => {
    if (!results || results.length === 0) {
      return {
        validations: [],
        validationsBySample: new Map(),
        hasWarnings: false,
        warningCount: 0,
        infoCount: 0,
      };
    }

    // Group results by sample
    const resultsBySample = results.reduce((acc, result) => {
      if (!acc.has(result.sample_id)) {
        acc.set(result.sample_id, []);
      }
      acc.get(result.sample_id)!.push(result);
      return acc;
    }, new Map<string, Result[]>());

    const validationsBySample = new Map<string, ValidationResult[]>();
    let allValidations: ValidationResult[] = [];

    // Run validations for each sample
    for (const [sid, sampleResults] of resultsBySample) {
      // Skip if we're filtering by sample and this isn't the one
      if (sampleId && sid !== sampleId) continue;

      // Convert to validation format
      const matrix = samples?.find(s => s.id === sid)?.matrix ?? 'unknown';
      const formattedResults: ContextValidationRow[] = sampleResults
        .filter(r => r.parameter_config?.parameter && (matrix === 'unknown' || r.parameter_config.matrix === matrix))
        .map(r => ({ ...resultToContextRow(r, localEdits?.[sid]?.[r.parameter_config_id]), parameterId: r.parameter_config!.parameter_id,
          analyteGroup: r.parameter_config!.parameter!.analyte_group }));

      const sampleValidations = validateContextualResults(formattedResults, configs, {matrix}, calculationConfigs);
      
      if (sampleValidations.length > 0) {
        validationsBySample.set(sid, sampleValidations);
        allValidations = [...allValidations, ...sampleValidations];
      }
    }

    const warningCount = allValidations.filter(v => v.severity === 'warning').length;
    const infoCount = allValidations.filter(v => v.severity === 'info').length;

    return {
      validations: allValidations,
      validationsBySample,
      hasWarnings: warningCount > 0,
      warningCount,
      infoCount,
    };
  }, [results, sampleId, configs, samples, calculationConfigs, localEdits]);
}

/**
 * Hook to validate a single sample's results
 */
export function useSampleScientificValidation(
  results: Result[],
  sampleId: string
): ValidationResult[] {
  const { validationsBySample } = useScientificValidation(results, sampleId);
  return validationsBySample.get(sampleId) ?? [];
}
