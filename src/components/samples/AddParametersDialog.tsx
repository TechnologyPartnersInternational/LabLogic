import { useState, useMemo, useRef } from 'react';
import { useCommercialScope } from '@/hooks/useCommercialScope';
import { Link } from 'react-router-dom';
import { matrixLabel } from '@/constants/matrices';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@/components/ui/dialog';
import { Button } from '@/components/ui/button';
import { Label } from '@/components/ui/label';
import { Checkbox } from '@/components/ui/checkbox';
import { Badge } from '@/components/ui/badge';
import { ScrollArea } from '@/components/ui/scroll-area';
import { Loader2, Package, AlertCircle } from 'lucide-react';
import { useParameterConfigs, ParameterConfigWithRelations } from '@/hooks/useParameterConfigs';
import { useResultsByProject } from '@/hooks/useResults';
import { useCreateResultsBatch } from '@/hooks/useResults';
import { toast } from 'sonner';

interface Sample {
  id: string;
  sample_id: string;
  field_id: string | null;
  matrix: string;
  status: string;
}

interface AddParametersDialogProps {
  projectId: string;
  samples: Sample[];
  children: React.ReactNode;
}

export function AddParametersDialog({ projectId, samples, children }: AddParametersDialogProps) {
  const {labels:matrixLabels}=useMatrixRegistry();
  const [open, setOpen] = useState(false);
  const scope = useCommercialScope();
  const currentScope = JSON.stringify([projectId, scope.key]);
  const [openedScope, setOpenedScope] = useState('');
  const current = scope.enabled && openedScope === currentScope;
  const [needsRefresh, setNeedsRefresh] = useState(false);
  const [refreshing, setRefreshing] = useState(false);
  const busy = useRef(false);
  const [selectedSamples, setSelectedSamples] = useState<string[]>([]);
  const [selectedParams, setSelectedParams] = useState<string[]>([]);
  const [step, setStep] = useState<'samples' | 'parameters'>('samples');

  const configsQuery = useParameterConfigs();
  const resultsQuery = useResultsByProject(projectId);
  const { data: parameterConfigs } = configsQuery;
  const { data: existingResults } = resultsQuery;
  const verifiedSelection = configsQuery.isSuccess && !configsQuery.isFetching && resultsQuery.isSuccess && !resultsQuery.isFetching;
  const createResults = useCreateResultsBatch();

  // Build a set of existing sample+paramConfig pairs to avoid duplicates
  const existingPairs = useMemo(() => {
    const set = new Set<string>();
    existingResults?.forEach((r) => {
      set.add(`${r.sample_id}::${r.parameter_config_id}`);
    });
    return set;
  }, [existingResults]);

  // Get unique matrices from selected samples
  const selectedMatrices = useMemo(() => {
    const matrices = new Set<string>();
    samples
      .filter((s) => selectedSamples.includes(s.id))
      .forEach((s) => matrices.add(s.matrix));
    return matrices;
  }, [selectedSamples, samples]);

  // Filter configs by selected matrices
  const availableConfigs = useMemo(() => {
    if (selectedMatrices.size === 0) return [];
    return (parameterConfigs || []).filter((c) => selectedMatrices.has(c.matrix) && c.parameter && c.method);
  }, [parameterConfigs, selectedMatrices]);

  // Group configs by analyte group
  const groupedConfigs = useMemo(() => {
    return availableConfigs.reduce((acc, config) => {
      const group = `${matrixLabels[config.matrix] ?? matrixLabel(config.matrix)} — ${config.parameter?.analyte_group || 'Other'}`;
      if (!acc[group]) acc[group] = [];
      acc[group].push(config);
      return acc;
    }, {} as Record<string, ParameterConfigWithRelations[]>);
  }, [availableConfigs, matrixLabels]);

  // Count how many new results would be created (excluding duplicates)
  const newResultsCount = useMemo(() => {
    let count = 0;
    selectedSamples.forEach((sampleId) => {
      const sample = samples.find((s) => s.id === sampleId);
      if (!sample) return;
      selectedParams.forEach((configId) => {
        const config = parameterConfigs?.find((c) => c.id === configId);
        if (!config) return;
        // Only count if the config matrix matches the sample matrix
        if (config.matrix !== sample.matrix) return;
        const key = `${sampleId}::${configId}`;
        if (!existingPairs.has(key)) count++;
      });
    });
    return count;
  }, [selectedSamples, selectedParams, existingPairs, samples, parameterConfigs]);

  const toggleSample = (id: string) => {
    setSelectedSamples((prev) =>
      prev.includes(id) ? prev.filter((s) => s !== id) : [...prev, id]
    );
  };

  const toggleAllSamples = () => {
    if (selectedSamples.length === samples.length) {
      setSelectedSamples([]);
    } else {
      setSelectedSamples(samples.map((s) => s.id));
    }
  };

  const toggleParameter = (id: string) => {
    setSelectedParams((prev) =>
      prev.includes(id) ? prev.filter((p) => p !== id) : [...prev, id]
    );
  };

  const toggleGroup = (configs: ParameterConfigWithRelations[]) => {
    const ids = configs.map((c) => c.id);
    const allSelected = ids.every((id) => selectedParams.includes(id));
    if (allSelected) {
      setSelectedParams((prev) => prev.filter((p) => !ids.includes(p)));
    } else {
      setSelectedParams((prev) => [...new Set([...prev, ...ids])]);
    }
  };

  const handleSubmit = async () => {
    if (busy.current || createResults.isPending || refreshing || needsRefresh || !current || !verifiedSelection) {
      toast.error('Verify the current test assignments and configurations before adding parameters.');
      return;
    }
    busy.current = true;
    try {
      const resultsData: Array<{
        sample_id: string;
        parameter_config_id: string;
        status: 'draft';
      }> = [];

      selectedSamples.forEach((sampleId) => {
        const sample = samples.find((s) => s.id === sampleId);
        if (!sample) return;

        selectedParams.forEach((configId) => {
          const config = parameterConfigs?.find((c) => c.id === configId);
          if (!config) return;
          if (config.matrix !== sample.matrix) return;
          
          const key = `${sampleId}::${configId}`;
          if (!existingPairs.has(key)) {
            resultsData.push({
              sample_id: sampleId,
              parameter_config_id: configId,
              status: 'draft',
            });
          }
        });
      });

      if (resultsData.length === 0) {
        toast.info('No new parameters to add. All selected parameters already exist for the chosen samples.');
        return;
      }

      const saved = await createResults.mutateAsync(resultsData);
      toast.success(`Added ${saved.length} new parameter assignment(s) across ${new Set(saved.map(row => row.sample_id)).size} sample(s)`);
      handleClose(true);
    } catch {
      setNeedsRefresh(true);
      toast.error('Assignment outcome not confirmed. Refresh assignments before retrying.');
    } finally {
      busy.current = false;
    }
  };

  const refreshAssignments = async () => {
    if (!current || busy.current || refreshing) return;
    setRefreshing(true);
    try {
      const [configs, results] = await Promise.all([configsQuery.refetch(), resultsQuery.refetch()]);
      if (configs.isSuccess && results.isSuccess && configs.data && results.data) {
        setNeedsRefresh(false);
      } else {
        toast.error('Assignments could not be refreshed. Try again.');
      }
    } catch {
      toast.error('Assignments could not be refreshed. Try again.');
    } finally {
      setRefreshing(false);
    }
  };

  const handleClose = (confirmed = false) => {
    if (!confirmed && (busy.current || refreshing)) return;
    setOpen(false);
    setOpenedScope('');
    setNeedsRefresh(false);
    setSelectedSamples([]);
    setSelectedParams([]);
    setStep('samples');
  };

  const skippedCount = useMemo(() => {
    let count = 0;
    selectedSamples.forEach((sampleId) => {
      const sample = samples.find((s) => s.id === sampleId);
      if (!sample) return;
      selectedParams.forEach((configId) => {
        const config = parameterConfigs?.find((c) => c.id === configId);
        if (!config || config.matrix !== sample.matrix) return;
        if (existingPairs.has(`${sampleId}::${configId}`)) count++;
      });
    });
    return count;
  }, [selectedSamples, selectedParams, existingPairs, samples, parameterConfigs]);

  return (
    <Dialog open={open} onOpenChange={(v) => {
      if (v) { setOpenedScope(currentScope); setOpen(true); }
      else handleClose();
    }}>
      <DialogTrigger asChild>{children}</DialogTrigger>
      <DialogContent className="max-w-2xl max-h-[85vh] overflow-hidden flex flex-col">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2">
            <Package className="h-5 w-5" />
            Add Parameters to Existing Samples
          </DialogTitle>
          <DialogDescription>
            {step === 'samples'
              ? 'Select the samples you want to add new parameters to.'
              : 'Select the parameters to assign to the chosen samples. Already-assigned parameters will be skipped automatically.'}
          </DialogDescription>
        </DialogHeader>
        {!current && <p role="alert" className="text-sm text-destructive">Laboratory session or project changed. Close and reopen this dialog.</p>}
        {needsRefresh && <div role="alert" className="space-y-2 text-sm text-destructive">
          <p>The assignment request may have completed. Refresh to check existing assignments before retrying. Your selection is retained.</p>
          <Button variant="outline" disabled={!current || refreshing || createResults.isPending} onClick={() => void refreshAssignments()}>
            {refreshing ? 'Refreshing assignments…' : 'Refresh assignments'}
          </Button>
        </div>}

        {step === 'samples' ? (
          <div className="flex-1 overflow-hidden flex flex-col gap-4">
            <div className="flex items-center justify-between">
              <Label className="text-sm font-medium">
                {selectedSamples.length} of {samples.length} samples selected
              </Label>
              <Button variant="ghost" size="sm" onClick={toggleAllSamples}>
                {selectedSamples.length === samples.length ? 'Deselect All' : 'Select All'}
              </Button>
            </div>
            <ScrollArea className="flex-1 max-h-[400px] border rounded-lg">
              <div className="p-3 space-y-1">
                {samples.map((sample) => (
                  <label
                    key={sample.id}
                    className="flex items-center gap-3 p-2 rounded-md hover:bg-muted/50 cursor-pointer"
                  >
                    <Checkbox
                      checked={selectedSamples.includes(sample.id)}
                      onCheckedChange={() => toggleSample(sample.id)}
                    />
                    <div className="flex-1 min-w-0">
                      <span className="font-medium text-sm">{sample.sample_id}</span>
                      {sample.field_id && (
                        <span className="text-muted-foreground text-xs ml-2">
                          ({sample.field_id})
                        </span>
                      )}
                    </div>
                    <Badge variant="outline" className="text-xs shrink-0">
                      {sample.matrix.replace('_', ' ')}
                    </Badge>
                    <Badge
                      variant="outline"
                      className="text-xs shrink-0 capitalize"
                    >
                      {sample.status.replace('_', ' ')}
                    </Badge>
                  </label>
                ))}
              </div>
            </ScrollArea>
          </div>
        ) : (
          <div className="flex-1 overflow-hidden flex flex-col gap-4">
            <div className="flex items-center justify-between">
              <Label className="text-sm font-medium">
                {selectedParams.length} parameter(s) selected
              </Label>
              {selectedMatrices.size > 1 && (
                <p className="text-xs text-muted-foreground">
                  Showing parameters for: {[...selectedMatrices].join(', ')}
                </p>
              )}
            </div>

            {configsQuery.isError ? <div role="alert" className="text-sm text-destructive space-y-2"><p>Unable to load laboratory test configurations.</p><Button variant="outline" onClick={() => configsQuery.refetch()}>Retry loading tests</Button></div> : !configsQuery.isSuccess || configsQuery.isFetching ? <p role="status" className="text-sm text-muted-foreground">Loading test configurations…</p> : Object.keys(groupedConfigs).length === 0 ? (
              <div className="flex items-center gap-2 p-4 text-sm text-muted-foreground border rounded-lg">
                <AlertCircle className="h-4 w-4" />
                No complete test configurations found for the selected matrices. <Link to="/config/parameters" target="_blank" rel="noopener" className="underline">Open Parameter Library</Link><Button variant="outline" size="sm" onClick={() => configsQuery.refetch()}>Refresh tests</Button>
              </div>
            ) : (
              <ScrollArea className="flex-1 max-h-[350px] border rounded-lg">
                <div className="p-4 grid grid-cols-2 gap-4">
                  {Object.entries(groupedConfigs).map(([group, configs]) => {
                    const groupIds = configs.map((c) => c.id);
                    const allSelected = groupIds.every((id) => selectedParams.includes(id));

                    return (
                      <div key={group} className="space-y-2">
                        <div className="flex items-center space-x-2">
                          <Checkbox
                            id={`add-group-${group}`}
                            checked={allSelected}
                            onCheckedChange={() => toggleGroup(configs)}
                          />
                          <Label
                            htmlFor={`add-group-${group}`}
                            className="text-sm font-medium cursor-pointer"
                          >
                            {group}
                          </Label>
                        </div>
                        <div className="ml-6 space-y-1">
                          {configs.map((config) => (
                            <div key={config.id} className="flex items-center space-x-2">
                              <Checkbox
                                id={`add-param-${config.id}`}
                                checked={selectedParams.includes(config.id)}
                                onCheckedChange={() => toggleParameter(config.id)}
                              />
                              <Label
                                htmlFor={`add-param-${config.id}`}
                                className="text-xs cursor-pointer text-muted-foreground"
                              >
                                {config.parameter?.name} ({config.parameter?.abbreviation}) · {config.method?.code} · {config.canonical_unit}
                              </Label>
                            </div>
                          ))}
                        </div>
                      </div>
                    );
                  })}
                </div>
              </ScrollArea>
            )}

            {skippedCount > 0 && (
              <div className="flex items-center gap-2 text-xs text-amber-600 dark:text-amber-400 bg-amber-50 dark:bg-amber-950/30 p-2 rounded-md">
                <AlertCircle className="h-3.5 w-3.5 shrink-0" />
                {skippedCount} duplicate assignment(s) will be skipped automatically.
              </div>
            )}
          </div>
        )}

        <DialogFooter className="gap-2">
          {step === 'parameters' && (
            <Button variant="outline" onClick={() => setStep('samples')}>
              Back
            </Button>
          )}
          <Button variant="outline" disabled={createResults.isPending || refreshing} onClick={() => handleClose()}>
            Cancel
          </Button>
          {step === 'samples' ? (
            <Button
              onClick={() => setStep('parameters')}
              disabled={!current || selectedSamples.length === 0}
            >
              Next: Select Parameters
            </Button>
          ) : (
            <Button
              onClick={handleSubmit}
              disabled={!current || needsRefresh || refreshing || !verifiedSelection || selectedParams.length === 0 || newResultsCount === 0 || createResults.isPending}
            >
              {createResults.isPending && <Loader2 className="w-4 h-4 mr-2 animate-spin" />}
              Add {newResultsCount} Parameter(s)
            </Button>
          )}
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
