import { providerErrorMessage } from '@/lib/errorMessage';
import { MetricStrip } from '@/components/workspace/Workspace';
import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';

import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Switch } from '@/components/ui/switch';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Separator } from '@/components/ui/separator';
import { 
  FlaskConical, 
  Droplets, 
  Zap, 
  Leaf, 
  Layers, 
  Gauge, 
  Scale,
  CircleDot,
  Settings,
  Save,
  Loader2
} from 'lucide-react';
import { useValidationRuleConfigs, useUpdateValidationRuleConfig, ValidationRuleConfig, useInitializeValidationRules, VALIDATION_RULE_IDS } from '@/hooks/useValidationRuleConfigs';
import { Skeleton } from '@/components/ui/skeleton';

const categoryIcons: Record<string, React.ElementType> = {
  hydrocarbons: FlaskConical,
  oxygen_demand: Droplets,
  conductivity: Zap,
  nitrogen: Leaf,
  solids: Layers,
  alkalinity: Gauge,
  hardness: Scale,
  ionic: CircleDot,
};

const categoryLabels: Record<string, string> = {
  hydrocarbons: 'Hydrocarbons',
  oxygen_demand: 'Oxygen Demand',
  conductivity: 'Conductivity',
  nitrogen: 'Nitrogen Species',
  solids: 'Solids',
  alkalinity: 'Alkalinity/pH',
  hardness: 'Hardness',
  ionic: 'Ionic Balance',
};

const thresholdLabels: Record<string, string> = {
  typical_ratio_min: 'Typical Ratio (Min)',
  typical_ratio_max: 'Typical Ratio (Max)',
  ratio_min: 'Ratio (Min)',
  ratio_max: 'Ratio (Max)',
  tolerance_percent: 'Tolerance (%)',
  low_ph_threshold: 'Low pH Threshold',
  high_alkalinity_threshold: 'High Alkalinity Threshold (mg/L)',
  warning_threshold_percent: 'Warning Threshold (%)',
  error_threshold_percent: 'Error Threshold (%)',
};

interface RuleCardProps {
  config: ValidationRuleConfig;
  onUpdate: (config: ValidationRuleConfig, enabled?: boolean, thresholds?: Record<string, number>) => Promise<boolean>;
  isUpdating: boolean;
}

function RuleCard({ config, onUpdate, isUpdating }: RuleCardProps) {
  const [localThresholds, setLocalThresholds] = useState<Record<string, string>>(() => Object.fromEntries(Object.entries(config.thresholds ?? {}).map(([key, value]) => [key, String(value)])));
  const [configurationError, setConfigurationError] = useState('');
  const [hasChanges, setHasChanges] = useState(false);

  const Icon = categoryIcons[config.category] || Settings;
  // Contextual EC checks use the configured matrix-specific calculation
  // profile, not the legacy generic validation ratio fields.
  const ecRule = config.rule_id === 'tds_conductivity';
  const thresholdKeys = ecRule ? [] : Object.keys(config.thresholds || {});

  const handleThresholdChange = (key: string, value: string) => {
    setLocalThresholds(prev => ({ ...prev, [key]: value }));
    setHasChanges(true);
    setConfigurationError('');
  };

  const handleSaveThresholds = async () => {
    const values = Object.fromEntries(Object.entries(localThresholds).map(([key, value]) => [key, Number(value)]));
    if (Object.values(localThresholds).some(value => !value.trim()) ||
        Object.values(values).some(value => !Number.isFinite(value) || value < 0) ||
        (values.typical_ratio_min !== undefined && values.typical_ratio_max !== undefined && values.typical_ratio_min > values.typical_ratio_max) ||
        (values.ratio_min !== undefined && values.ratio_max !== undefined && values.ratio_min > values.ratio_max) ||
        (values.warning_threshold_percent !== undefined && values.error_threshold_percent !== undefined && values.warning_threshold_percent > values.error_threshold_percent)) {
      setConfigurationError('Enter finite, non-negative thresholds with minimum and warning values no greater than their corresponding maximum and error values.');
      return;
    }
    setConfigurationError('');
    if (await onUpdate(config, undefined, values)) setHasChanges(false);
  };

  const handleToggle = (enabled: boolean) => {
    void onUpdate(config, enabled, undefined);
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
              <CardDescription className="text-sm mt-1">
                {config.description}
              </CardDescription>
            </div>
          </div>
          <div className="flex items-center gap-2">
            <Badge variant={config.enabled ? 'default' : 'secondary'}>
              {config.enabled ? 'Active' : 'Disabled'}
            </Badge>
            <Switch
              aria-label={"Enable "+config.rule_name}
              checked={config.enabled}
              onCheckedChange={handleToggle}
              disabled={isUpdating || hasChanges}
            />
          </div>
        </div>
      </CardHeader>
      
      {ecRule && <CardContent className="p-4 pt-0 text-sm text-muted-foreground">
        TDS/conductivity assessment uses the water-type factor and tolerance in <Link className="underline" to="/config/calculations">Calculation Rules</Link>.
        Without an applicable configured profile this advisory is not evaluated.
      </CardContent>}
      {thresholdKeys.length > 0 && (
        <CardContent className="p-4 pt-0">
          <Separator className="mb-4" />
          <div className="space-y-4">
            <p className="text-sm font-medium text-muted-foreground">Thresholds</p>
            {configurationError && <p role="alert" className="text-sm text-destructive">{configurationError}</p>}
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              {thresholdKeys.map((key) => (
                <div key={key} className="space-y-2">
                  <Label htmlFor={`${config.id}-${key}`} className="text-sm">
                    {thresholdLabels[key] || key}
                  </Label>
                  <Input
                    id={`${config.id}-${key}`}
                    type="number"
                    step="0.01"
                    value={localThresholds[key] ?? ''}
                    onChange={(e) => handleThresholdChange(key, e.target.value)}
                    disabled={!config.enabled || isUpdating}
                    className="h-9"
                  />
                </div>
              ))}
            </div>
            {hasChanges && <Button variant="outline" size="sm" disabled={isUpdating} onClick={() => { setLocalThresholds(Object.fromEntries(Object.entries(config.thresholds ?? {}).map(([key, value]) => [key, String(value)]))); setHasChanges(false); setConfigurationError(''); }}>Discard draft</Button>}
            {hasChanges && (
              <Button 
                size="sm" 
                onClick={handleSaveThresholds}
                disabled={isUpdating}
                className="mt-2"
              >
                {isUpdating ? (
                  <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                ) : (
                  <Save className="h-4 w-4 mr-2" />
                )}
                Save Thresholds
              </Button>
            )}
          </div>
        </CardContent>
      )}
    </Card>
  );
}

function ValidationConfigContent() {
  const { data: configs, isLoading, isFetching, isSuccess, error } = useValidationRuleConfigs();
  const initialize = useInitializeValidationRules();
  const missing = isSuccess ? VALIDATION_RULE_IDS.filter(id => !configs?.some(c => c.rule_id === id)) : [];
  const [ruleFilter, setRuleFilter] = useState('all');
  const [ruleSearch, setRuleSearch] = useState('');
  const matchesRule = (config: ValidationRuleConfig) => (ruleFilter === 'all' || (ruleFilter === 'active') === config.enabled) &&
    [config.rule_name, config.rule_id, config.category, categoryLabels[config.category] ?? ''].some(value => value.toLowerCase().includes(ruleSearch.toLowerCase()));
  const updateMutation = useUpdateValidationRuleConfig();

  const handleUpdate = async (config: ValidationRuleConfig, enabled?: boolean, thresholds?: Record<string, number>) => {
    try { await updateMutation.mutateAsync({ config, enabled, thresholds }); return true; }
    catch { return false; }
  };

  // Group configs by category
  const groupedConfigs = configs?.reduce((acc, config) => {
    if (!acc[config.category]) {
      acc[config.category] = [];
    }
    acc[config.category].push(config);
    return acc;
  }, {} as Record<string, ValidationRuleConfig[]>) ?? {};

  if (error) {
    return (
      <div className="p-6">
        <div className="text-destructive">{providerErrorMessage(error, 'Validation settings could not be loaded. Refresh and verify your laboratory access.')}</div>
      </div>
    );
  }

  return (
    <>
      <div className="lab-workspace">
        {/* Header */}
        <div>
          <h1 className="text-2xl font-bold text-foreground">Scientific Validation Rules</h1>
          <p className="text-muted-foreground mt-1">
            Configure which validation rules are active and adjust their thresholds
          </p>
        </div>

        {missing.length > 0 && <section className="lab-section-card p-4 space-y-2" aria-label="Initialize validation rules">
          <p className="font-medium">{missing.length} existing engine rules have no saved laboratory settings.</p>
          <p className="text-sm text-muted-foreground">The engine uses its advisory defaults for missing rules. Initialize their editable settings without replacing existing rules. These defaults are not approved laboratory acceptance limits.</p>
          <Button onClick={() => initialize.mutate()} disabled={initialize.isPending || isFetching || !isSuccess}>
            {initialize.isPending ? 'Initializing…' : 'Initialize missing rules'}
          </Button>
        </section>}

        {/* Stats */}
        {configs && <MetricStrip label="Rule status" metrics={[
          {label:'All rules', value:configs.length,active:ruleFilter==='all',onSelect:()=>setRuleFilter('all')},
          {label:'Active', value:configs.filter(c=>c.enabled).length,active:ruleFilter==='active',onSelect:()=>setRuleFilter('active')},
          {label:'Disabled', value:configs.filter(c=>!c.enabled).length,active:ruleFilter==='disabled',onSelect:()=>setRuleFilter('disabled')},
        ]}/>}
        <div className="lab-section-card workspace-register-header">
          <div className="workspace-register-title"><h3>Validation rules</h3></div>
          <Input aria-label="Search rules" placeholder="Search rule or category" className="max-w-sm" value={ruleSearch} onChange={e=>setRuleSearch(e.target.value)}/>
        </div>

        {/* Rules Grid */}
        {isLoading ? (
          <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
            {[1, 2, 3, 4].map((i) => (
              <Card key={i}>
                <CardHeader>
                  <Skeleton className="h-6 w-48" />
                  <Skeleton className="h-4 w-72 mt-2" />
                </CardHeader>
                <CardContent>
                  <Skeleton className="h-20 w-full" />
                </CardContent>
              </Card>
            ))}
          </div>
        ) : (
          <div className="space-y-4">
            {!configs?.some(matchesRule) && <p className="lab-section-card p-4 text-sm text-muted-foreground">No rules match these filters.</p>}
            {Object.entries(groupedConfigs).map(([category, categoryConfigs]) => (
              <div key={category} hidden={!categoryConfigs.some(matchesRule)} className="space-y-3">
                <h2 className="text-lg font-semibold text-foreground flex items-center gap-2">
                  {(() => {
                    const Icon = categoryIcons[category] || Settings;
                    return <Icon className="h-5 w-5 text-muted-foreground" />;
                  })()}
                  {categoryLabels[category] || category}
                </h2>
                <div className="workspace-rule-grid">
                  {categoryConfigs.map((config) => (
                    <div key={config.id} data-rule-id={config.rule_id} hidden={!matchesRule(config)}><RuleCard
                      key={JSON.stringify([config.id, config.updated_at, config.enabled, config.thresholds])}
                      config={config}
                      onUpdate={handleUpdate}
                      isUpdating={updateMutation.isPending || initialize.isPending || isFetching}
                    /></div>
                  ))}
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
    </>
  );
}

export default function ValidationConfig() {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  if (loading) return <p role="status">Verifying laboratory access…</p>;
  if (!scope.orgId || !roles.some(r => r.role === 'admin')) return <p role="alert">Laboratory administrator access is required.</p>;
  return <ValidationConfigContent key={JSON.stringify(scope.key)} />;
}
