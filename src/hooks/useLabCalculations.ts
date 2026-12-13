import { useMemo } from 'react';
import { runContextualCalculations, ContextualValue } from '@/lib/contextualLabCalculations';
import { ContextRow, readAnalyticalValue } from '@/lib/calculationContext';
import { Result } from '@/hooks/useResults';
import { useCalculationRuleConfigs } from '@/hooks/useCalculationRuleConfigs';
import { indexRuleConfigs, ruleConfigReadiness } from '@/lib/ruleConfigReadiness';

export function resultToContextRow(r: Result, localValue?: string): ContextRow {
  return { abbreviation: r.parameter_config!.parameter!.abbreviation,
    parameterName: r.parameter_config!.parameter!.name,
    ...readAnalyticalValue({ entered:r.entered_value, enteredUnit:r.entered_unit,
      canonical:r.canonical_value, canonicalUnit:r.canonical_unit, belowMdl:r.is_below_mdl,
      mdl:r.parameter_config?.mdl, loq:r.parameter_config?.loq, qualifier:r.qualifier,
      configUnit:r.parameter_config?.canonical_unit, local:localValue }),
    source: r.is_calculated ? 'calculated' : 'measured' };
}
export function useLabCalculations(
  results: Result[], sampleId?: string, localEdits?: Record<string, Record<string, string>>,
  samples?: readonly {id:string; matrix:string; sample_id?:string}[],
) {
  const query = useCalculationRuleConfigs(false);
  const readiness = ruleConfigReadiness(query);
  const ruleConfigs = useMemo(() => query.data ? indexRuleConfigs(query.data) : {}, [query.data]);
  return useMemo(() => {
    const calculatedBySample = new Map<string, ContextualValue[]>();
    const skippedBySample = new Map<string, {ruleId:string;reason:string}[]>();
    const calculatedValues: ContextualValue[] = [];
    if (readiness !== 'ready') return {calculatedValues, calculatedBySample, skippedBySample, readiness};
    const resultsBySample = new Map<string, Result[]>();
    for (const r of results) {
      if (sampleId && r.sample_id !== sampleId) continue;
      resultsBySample.set(r.sample_id, [...(resultsBySample.get(r.sample_id) ?? []), r]);
    }
    for (const [sid, sampleResults] of resultsBySample) {
      const sample = samples?.find(s => s.id === sid);
      const matrix = sample?.matrix ?? 'unknown';
      const inputs = sampleResults.filter(r => r.parameter_config?.parameter && r.parameter_config.matrix === matrix)
        .map(r => resultToContextRow(r, localEdits?.[sid]?.[r.parameter_config_id]));
      const {calculated, skipped} = runContextualCalculations(inputs, ruleConfigs, {matrix, sampleId: sample?.sample_id ?? sid});
      calculatedBySample.set(sid, calculated);
      skippedBySample.set(sid, skipped);
      calculatedValues.push(...calculated);
    }
    return {calculatedValues, calculatedBySample, skippedBySample, readiness};
  }, [results, sampleId, localEdits, ruleConfigs, samples, readiness]);
}
