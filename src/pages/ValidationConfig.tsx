import { useState } from 'react';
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
import { useValidationRuleConfigs, useUpdateValidationRuleConfig, ValidationRuleConfig } from '@/hooks/useValidationRuleConfigs';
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
  const thresholdKeys = Object.keys(config.thresholds || {});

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
    <Card className={!config.enabled ? 'opacity-60' : ''}>
      <CardHeader className="pb-3">
        <div className="flex items-start justify-between">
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
              checked={config.enabled}
              onCheckedChange={handleToggle}
              disabled={isUpdating || hasChanges}
            />
          </div>
        </div>
      </CardHeader>
      
      {thresholdKeys.length > 0 && (
        <CardContent className="pt-0">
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
  const { data: configs, isLoading, error } = useValidationRuleConfigs();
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
        <div className="text-destructive">Error loading validation configs: {error.message}</div>
      </div>
    );
  }

  return (
    <>
      <div className="p-6 space-y-6">
        {/* Header */}
        <div>
          <h1 className="text-2xl font-bold text-foreground">Scientific Validation Rules</h1>
          <p className="text-muted-foreground mt-1">
            Configure which validation rules are active and adjust their thresholds
          </p>
        </div>

        {/* Stats */}
        {configs && (
          <div className="flex gap-4">
            <Badge variant="outline" className="text-sm py-1 px-3">
              {configs.filter(c => c.enabled).length} Active Rules
            </Badge>
            <Badge variant="secondary" className="text-sm py-1 px-3">
              {configs.filter(c => !c.enabled).length} Disabled
            </Badge>
          </div>
        )}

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
          <div className="space-y-8">
            {Object.entries(groupedConfigs).map(([category, categoryConfigs]) => (
              <div key={category} className="space-y-4">
                <h2 className="text-lg font-semibold text-foreground flex items-center gap-2">
                  {(() => {
                    const Icon = categoryIcons[category] || Settings;
                    return <Icon className="h-5 w-5 text-muted-foreground" />;
                  })()}
                  {categoryLabels[category] || category}
                </h2>
                <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
                  {categoryConfigs.map((config) => (
                    <RuleCard
                      key={JSON.stringify([config.id, config.updated_at, config.enabled, config.thresholds])}
                      config={config}
                      onUpdate={handleUpdate}
                      isUpdating={updateMutation.isPending}
                    />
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
