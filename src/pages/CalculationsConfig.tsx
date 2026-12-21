import { MetricStrip } from '@/components/workspace/Workspace';
import { useState } from 'react';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { parseCalculationDraft } from '@/lib/calculationSettings';
import { providerErrorMessage } from '@/lib/errorMessage';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Switch } from '@/components/ui/switch';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Separator } from '@/components/ui/separator';
import { Skeleton } from '@/components/ui/skeleton';
import {
  Calculator, Droplets, Leaf, Layers, CircleDot, Gauge,
  Settings, Save, Loader2, Info,
} from 'lucide-react';
import { Tooltip, TooltipContent, TooltipTrigger } from '@/components/ui/tooltip';
import {
  useCalculationRuleConfigs,
  useUpdateCalculationRuleConfig,
  CalculationRuleConfig,
} from '@/hooks/useCalculationRuleConfigs';
import { CALCULATION_RULES, CATEGORY_LABELS } from '@/lib/labCalculations';

const categoryIcons: Record<string, React.ElementType> = {
  water_quality: Droplets,
  nitrogen: Leaf,
  solids: Layers,
  ionic_balance: CircleDot,
  alkalinity: Gauge,
};

/** Editable parameters per rule — defines which overrides are exposed in the UI */
const RULE_OVERRIDES: Record<string, { key: string; label: string; defaultValue: number; step: string; description: string }[]> = {
  CALC_TDS_EC: ['freshwater', 'brackish', 'seawater'].flatMap(kind => [
    { key: `ec_factor_${kind}`, label: `${kind}: approved EC25 factor`, defaultValue: 0, step: '0.001', description: 'mg/L per µS/cm; 0 disables estimate. Establish from paired laboratory data.' },
    { key: `ec_min_${kind}`, label: `${kind}: minimum EC25`, defaultValue: 0, step: '1', description: 'Lower validated limit in µS/cm.' },
    { key: `ec_max_${kind}`, label: `${kind}: maximum EC25`, defaultValue: 0, step: '1', description: 'Upper validated limit in µS/cm; 0 disables estimate.' },
    { key: `ec_tolerance_${kind}`, label: `${kind}: relative QA tolerance`, defaultValue: 0, step: '0.01', description: 'Set a validated fractional tolerance, e.g. 0.10 for ±10%; 0 disables the ratio warning.' },
    { key: `ec25_confirmed_${kind}`, label: `${kind}: EC25 SOP confirmed (1/0)`, defaultValue: 0, step: '1', description: 'Set 1 only if all conductivity readings for this class are referenced to 25°C.' },
  ]),
  CALC_TH: [
    { key: 'ca_factor', label: 'Ca Factor', defaultValue: 2.497, step: '0.001', description: 'Calcium to CaCO₃ conversion factor.' },
    { key: 'mg_factor', label: 'Mg Factor', defaultValue: 4.118, step: '0.001', description: 'Magnesium to CaCO₃ conversion factor.' },
  ],
  CALC_CA_H: [
    { key: 'ca_factor', label: 'Ca Factor', defaultValue: 2.497, step: '0.001', description: 'Calcium to CaCO₃ conversion factor.' },
  ],
  CALC_MG_H: [
    { key: 'mg_factor', label: 'Mg Factor', defaultValue: 4.118, step: '0.001', description: 'Magnesium to CaCO₃ conversion factor.' },
  ],
  CALC_FREE_CO2: [
    { key: 'hco3_conversion', label: 'HCO₃ Conversion', defaultValue: 1.22, step: '0.01', description: 'Factor to convert CaCO₃ alkalinity to mg/L HCO₃.' },
    { key: 'pka1', label: 'pKa₁ (CO₂/HCO₃)', defaultValue: 6.35, step: '0.01', description: 'First dissociation constant of carbonic acid at 25°C.' },
  ],
};

interface RuleCardProps {
  config: CalculationRuleConfig;
  onUpdate: (config: CalculationRuleConfig, enabled?: boolean, overrides?: Record<string, number>) => Promise<boolean>;
  isUpdating: boolean;
}

function RuleCard({ config, onUpdate, isUpdating }: RuleCardProps) {
  const [draft, setDraft] = useState<Record<string, string>>(() => Object.fromEntries(Object.entries(config.overrides ?? {}).map(([key, value]) => [key, String(value)])));
  const [hasChanges, setHasChanges] = useState(false);
  const [waterClass, setWaterClass] = useState('freshwater');
  const [configurationError, setConfigurationError] = useState('');

  const ruleDefinition = CALCULATION_RULES.find(r => r.id === config.rule_id);
  const overrideFields = [
    ...(['CALC_TH','CALC_CA_H','CALC_MG_H','CALC_FREE_CO2'].includes(config.rule_id) ? [] : RULE_OVERRIDES[config.rule_id] || []),
    ...(['CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN'].includes(config.rule_id) ? [{key:'persist_authorized',label:'Authorize persistence after SOP approval (1/0)',defaultValue:0,step:'1',description:'Requires a matching CALC_* analytical method, quantified independently approved inputs, same analyst and the verified reporting basis.'}] : []),
    ...(['CALC_LSI','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2'].includes(config.rule_id) ? [{key:'freshwater_method_approved',label:'Freshwater SOP approved (1/0)',defaultValue:0,step:'1',description:'Set 1 only after method scope and limitations are verified.'}] : []),
    ...(['CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2'].includes(config.rule_id) ? [{key:'carbonate_max_ph',label:'Validated maximum pH (8.3–10)',defaultValue:8.3,step:'0.1',description:'Preview only. Increase above 8.3 only after validation for the laboratory’s freshwater SOP at 25 °C; 10 is an engineering ceiling, not a validated method limit.'}] : []),
  ];
  const Icon = categoryIcons[config.category] || Calculator;

  const handleOverrideChange = (key: string, value: string) => {
    setDraft(prev => ({ ...prev, [key]: value }));
    setHasChanges(true);
    setConfigurationError('');
  };

  const handleSave = async () => {
    const localOverrides = parseCalculationDraft(draft);
    if (!localOverrides) { setConfigurationError('Enter a finite number for every edited parameter. Use 0 only where specified.'); return; }
    if (config.rule_id === 'CALC_TDS_EC') {
      for (const kind of ['freshwater','brackish','seawater']) {
        const factor = localOverrides[`ec_factor_${kind}`] ?? 0;
        const min = localOverrides[`ec_min_${kind}`] ?? 0;
        const max = localOverrides[`ec_max_${kind}`] ?? 0;
        const tolerance = localOverrides[`ec_tolerance_${kind}`] ?? 0;
        const confirmed = localOverrides[`ec25_confirmed_${kind}`] ?? 0;
        if (![factor,min,max,tolerance,confirmed].every(Number.isFinite) || factor < 0 || min < 0 || max < 0 || (factor > 0 && max <= min) || tolerance < 0 || tolerance >= 1 || ![0,1].includes(confirmed)) {
          setConfigurationError(`${kind}: enter a valid positive factor and increasing EC range, a tolerance below 1, and 0 or 1 for SOP confirmation. Use factor 0 to disable.`);
          return;
        }
      }
    }
    if (localOverrides.freshwater_method_approved !== undefined && ![0,1].includes(localOverrides.freshwater_method_approved)) { setConfigurationError('SOP approval must be 0 or 1.'); return; }
    if (localOverrides.persist_authorized !== undefined && ![0,1].includes(localOverrides.persist_authorized)) { setConfigurationError('Persistence authorization must be 0 or 1.'); return; }
    if (localOverrides.carbonate_max_ph !== undefined && (!Number.isFinite(localOverrides.carbonate_max_ph) || localOverrides.carbonate_max_ph < 8.3 || localOverrides.carbonate_max_ph > 10)) { setConfigurationError('Validated maximum pH must be between 8.3 and 10.'); return; }
    setConfigurationError('');
    if (await onUpdate(config, undefined, localOverrides)) setHasChanges(false);
  };

  return (
    <Card className="shadow-none">
      <CardHeader className="p-4 pb-3">
        <div className="flex items-start justify-between gap-3 flex-wrap">
          <div className="flex items-center gap-3">
            <div className="p-2 rounded-lg bg-primary/10">
              <Icon className="h-5 w-5 text-primary" />
            </div>
            <div>
              <CardTitle className="text-base">{config.rule_name}</CardTitle>
              {ruleDefinition && (
                <CardDescription className="text-sm mt-1 font-mono">
                  {config.rule_id === 'CALC_TDS_EC' ? 'EC25 × laboratory-calibrated factor (by water class)' : ruleDefinition.formulaDescription}
                </CardDescription>
              )}
            </div>
          </div>
          <div className="flex items-center gap-2">
            <Badge variant={config.enabled ? 'default' : 'secondary'}>
              {config.enabled ? 'Active' : 'Disabled'}
            </Badge>
            <Switch
              aria-label={`Enable ${config.rule_name}`}
              checked={config.enabled}
              onCheckedChange={(enabled) => { void onUpdate(config, enabled, undefined); }}
              disabled={isUpdating || hasChanges}
            />
          </div>
        </div>
        {ruleDefinition && (
          <div className="flex flex-wrap items-center gap-2 mt-2 text-xs text-muted-foreground">
            <span>Output: <strong>{ruleDefinition.outputParam}</strong></span>
            <span>Unit: {ruleDefinition.outputUnit}</span>
            <span>Required: {ruleDefinition.inputParams.join(', ')}</span>
            {!!ruleDefinition.optionalParams?.length && <span>Optional: {ruleDefinition.optionalParams.join(', ')}</span>}
            {['CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2'].includes(config.rule_id) && <span>Context required: verified freshwater and temperature at 25 °C. Estimate only.</span>}
          </div>
        )}
      </CardHeader>

      {overrideFields.length > 0 && (
        <CardContent className="p-4 pt-0">
          <Separator className="mb-4" />
          <div className="space-y-4">
            <p className="text-sm font-medium text-muted-foreground">Adjustable Parameters</p>
            {config.rule_id === 'CALC_TDS_EC' && <div className="space-y-2">
              <div role="group" aria-label="Water classification" className="flex flex-wrap gap-2">
                {['freshwater','brackish','seawater'].map(kind => <Button key={kind} type="button" size="sm" variant={waterClass === kind ? 'default' : 'outline'} onClick={() => setWaterClass(kind)} className="capitalize" aria-pressed={waterClass === kind}>{kind}</Button>)}
              </div>
              <p className="text-xs text-muted-foreground">No universal factor. Zero disables estimation; only use laboratory-validated EC at 25°C ranges. Record supporting SOP and approval evidence separately.</p>
            </div>}
            {configurationError && <p role="alert" className="text-sm text-destructive">{configurationError}</p>}
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              {overrideFields.filter(field => config.rule_id !== 'CALC_TDS_EC' || field.key.endsWith(`_${waterClass}`)).map((field) => (
                <div key={field.key} className="space-y-2">
                  <div className="flex items-center gap-1">
                    <Label htmlFor={`${config.id}-${field.key}`} className="text-sm">
                      {field.label}
                    </Label>
                    <Tooltip>
                      <TooltipTrigger asChild>
                        <Info className="h-3.5 w-3.5 text-muted-foreground cursor-help" />
                      </TooltipTrigger>
                      <TooltipContent className="max-w-xs text-xs">
                        {field.description}
                      </TooltipContent>
                    </Tooltip>
                  </div>
                  <Input
                    id={`${config.id}-${field.key}`}
                    type="number"
                    step={field.step}
                    value={draft[field.key] ?? String(field.defaultValue)}
                    onChange={(e) => handleOverrideChange(field.key, e.target.value)}
                    disabled={!config.enabled || isUpdating}
                    className="h-9"
                  />
                </div>
              ))}
            </div>
            {hasChanges && <Button size="sm" variant="outline" disabled={isUpdating} onClick={() => { setDraft(Object.fromEntries(Object.entries(config.overrides ?? {}).map(([key, value]) => [key, String(value)]))); setHasChanges(false); setConfigurationError(''); }}>Discard draft</Button>}
            {hasChanges && (
              <Button size="sm" onClick={handleSave} disabled={isUpdating} className="mt-2">
                {isUpdating ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <Save className="h-4 w-4 mr-2" />}
                Save Parameters
              </Button>
            )}
          </div>
        </CardContent>
      )}
    </Card>
  );
}

function CalculationsConfigContent() {
  const { data: configs, isLoading, error, refetch } = useCalculationRuleConfigs();
  const [ruleFilter, setRuleFilter] = useState('all');
  const [ruleSearch, setRuleSearch] = useState('');
  const matchesRule = (config: CalculationRuleConfig) => (ruleFilter === 'all' || (ruleFilter === 'active') === config.enabled) &&
    [config.rule_name, config.rule_id, config.category, CATEGORY_LABELS[config.category] ?? ''].some(value => value.toLowerCase().includes(ruleSearch.toLowerCase()));
  const updateMutation = useUpdateCalculationRuleConfig();

  const handleUpdate = async (config: CalculationRuleConfig, enabled?: boolean, overrides?: Record<string, number>) => {
    try {
      await updateMutation.mutateAsync({ config, enabled, overrides });
      return true;
    } catch {
      return false;
    }
  };

  const groupedConfigs = configs?.reduce((acc, config) => {
    if (!acc[config.category]) acc[config.category] = [];
    acc[config.category].push(config);
    return acc;
  }, {} as Record<string, CalculationRuleConfig[]>) ?? {};

  if (error) {
    return (
      <div className="p-6">
        <div role="alert" className="text-destructive">{providerErrorMessage(error, 'Calculation settings could not be loaded. Check your connection and laboratory access, then retry.')}</div>
        <Button variant="outline" className="mt-3" onClick={() => void refetch()}>Retry loading calculation settings</Button>
      </div>
    );
  }

  return (
    <div className="lab-workspace">
      <div>
        <h1 className="text-2xl font-bold text-foreground flex items-center gap-2">
          <Calculator className="h-6 w-6 text-primary" />
          Automated Calculations
        </h1>
        <p className="text-muted-foreground mt-1">
          Enable or disable calculation rules and fine-tune conversion factors used by the calculation engine.
        </p>
      </div>

        {configs && <MetricStrip label="Rule status" metrics={[
          {label:'All rules', value:configs.length,active:ruleFilter==='all',onSelect:()=>setRuleFilter('all')},
          {label:'Active', value:configs.filter(c=>c.enabled).length,active:ruleFilter==='active',onSelect:()=>setRuleFilter('active')},
          {label:'Disabled', value:configs.filter(c=>!c.enabled).length,active:ruleFilter==='disabled',onSelect:()=>setRuleFilter('disabled')},
        ]}/>}
        <div className="lab-section-card workspace-register-header">
          <div className="workspace-register-title"><h3>Calculation rules</h3></div>
          <Input aria-label="Search rules" placeholder="Search rule or category" className="max-w-sm" value={ruleSearch} onChange={e=>setRuleSearch(e.target.value)}/>
        </div>

      {isLoading ? (
        <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
          {[1, 2, 3, 4].map((i) => (
            <Card key={i}>
              <CardHeader><Skeleton className="h-6 w-48" /><Skeleton className="h-4 w-72 mt-2" /></CardHeader>
              <CardContent><Skeleton className="h-20 w-full" /></CardContent>
            </Card>
          ))}
        </div>
      ) : (
        <div className="space-y-4">
          {!configs?.some(matchesRule) && <p className="lab-section-card p-4 text-sm text-muted-foreground">No rules match these filters.</p>}
          {Object.entries(groupedConfigs).map(([category, categoryConfigs]) => {
            const Icon = categoryIcons[category] || Calculator;
            return (
              <div key={category} hidden={!categoryConfigs.some(matchesRule)} className="space-y-3">
                <h2 className="text-lg font-semibold text-foreground flex items-center gap-2">
                  <Icon className="h-5 w-5 text-muted-foreground" />
                  {CATEGORY_LABELS[category] || category}
                </h2>
                <div className="workspace-rule-grid">
                  {categoryConfigs.map((config) => (
                    <div key={config.id} data-rule-id={config.rule_id} hidden={!matchesRule(config)}><RuleCard
                      key={JSON.stringify([config.id, config.updated_at, config.enabled, config.overrides])}
                      config={config}
                      onUpdate={handleUpdate}
                      isUpdating={updateMutation.isPending}
                    /></div>
                  ))}
                </div>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}

export default function CalculationsConfig() {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  if (loading) return <p role="status">Verifying laboratory access…</p>;
  if (!scope.orgId || !roles.some(r => r.role === 'admin')) return <p role="alert">Laboratory administrator access is required.</p>;
  return <CalculationsConfigContent key={JSON.stringify(scope.key)} />;
}
