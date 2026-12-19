import { Calculator, ChevronDown, ChevronRight } from 'lucide-react';
import { useState } from 'react';
import { CATEGORY_LABELS } from '@/lib/labCalculations';
import { ContextualValue } from '@/lib/contextualLabCalculations';
import { Badge } from '@/components/ui/badge';
import { cn } from '@/lib/utils';

interface CalculatedResultsPanelProps {
  calculatedValues: ContextualValue[];
  skippedBySample?: Map<string, {ruleId:string;reason:string}[]>;
  samples?: readonly {id:string;sample_id?:string}[];
}

export function CalculatedResultsPanel({ calculatedValues, skippedBySample, samples }: CalculatedResultsPanelProps) {
  const [isExpanded, setIsExpanded] = useState(true);

  const withheld = Array.from(skippedBySample ?? []).filter(([, rules]) => rules.length > 0);
  if (calculatedValues.length === 0 && withheld.length === 0) return null;

  const grouped = calculatedValues.reduce((acc, value) => {
    (acc[value.category] ??= []).push(value);
    return acc;
  }, {} as Record<string, ContextualValue[]>);

  return (
    <div className="rounded-lg border bg-card overflow-hidden">
      <button
        className="w-full flex items-center justify-between p-4 hover:bg-muted/50 transition-colors"
        onClick={() => setIsExpanded(!isExpanded)}
      >
        <div className="flex items-center gap-2">
          <Calculator className="w-5 h-5 text-primary" />
          <h3 className="font-semibold text-sm">Automated Calculations</h3>
          <Badge variant="secondary" className="text-xs">
            {calculatedValues.length} computed
          </Badge>
        </div>
        {isExpanded ? (
          <ChevronDown className="w-4 h-4 text-muted-foreground" />
        ) : (
          <ChevronRight className="w-4 h-4 text-muted-foreground" />
        )}
      </button>

      {isExpanded && (
        <div className="px-4 pb-4 space-y-4">
          <p className="text-xs text-muted-foreground">Read-only calculation previews and estimates. These do not replace measured results. Use the separate authorized persistence action for eligible hardness, solids and nitrogen results. Other calculation previews cannot be saved or manually entered as authoritative results.</p>
          {Object.entries(grouped).map(([category, values]) => (
            <div key={category}>
              <p className="text-xs font-medium text-muted-foreground uppercase tracking-wider mb-2">
                {CATEGORY_LABELS[category] || category}
              </p>
              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2">
                {values.map((calc) => (
                  <div
                    key={`${calc.sampleId}:${calc.ruleId}`}
                    data-calculation-rule={calc.ruleId}
                    data-calculation-sample={calc.sampleId}
                    className={cn(
                      'p-3 rounded-md border bg-primary/5 border-primary/20',
                      'flex flex-col gap-1'
                    )}
                  >
                    <div className="flex items-center justify-between">
                      <span className="text-sm font-medium">{calc.ruleName}</span>
                      <Badge variant="outline" className="text-xs font-mono">
                        {calc.value} {calc.outputUnit}
                      </Badge>
                    </div>
                    <p className="text-xs">Sample {samples?.find(s => s.id === calc.sampleId)?.sample_id ?? calc.sampleId} · {calc.waterClass} · {calc.source}</p>
                    {calc.measured && <p className="text-xs">Measured: {calc.measured.value} {calc.measured.unit}</p>}
                    <p className="text-xs text-muted-foreground font-mono">
                      {calc.formulaDescription}
                    </p>
                    <div className="flex flex-wrap gap-1 mt-1">
                      {Object.entries(calc.inputValues).map(([key, val]) => (
                        <span key={key} className="text-[10px] px-1.5 py-0.5 rounded bg-muted text-muted-foreground">
                          {key}={val} {calc.inputUnits[key]}
                        </span>
                      ))}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          ))}
          {withheld.length > 0 && <details className="rounded-md border p-3">
            <summary className="cursor-pointer text-sm font-medium">Why calculations were withheld ({withheld.reduce((sum, [, rules]) => sum + rules.length, 0)})</summary>
            <p className="text-xs text-muted-foreground mt-2">Not calculated is not the same as a failed QA check. Missing or inapplicable inputs are not reported as passing.</p>
            {withheld.map(([id, rules]) => <div key={id} className="mt-3 text-xs">
              <p className="font-medium">Sample {samples?.find(s => s.id === id)?.sample_id ?? id}</p>
              <ul className="list-disc pl-5 text-muted-foreground">{rules.map(rule => <li key={rule.ruleId}>{rule.ruleId}: {rule.reason}</li>)}</ul>
            </div>)}
          </details>}
        </div>
      )}
    </div>
  );
}
