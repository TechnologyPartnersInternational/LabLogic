import { MetricStrip, RegisterHeader } from '@/components/workspace/Workspace';
import { useState } from 'react';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { Plus, Search, Filter, Settings2, Loader2, Pencil, Download } from 'lucide-react';
import { cn } from '@/lib/utils';
import { useParameters } from '@/hooks/useParameters';
import { useParameterConfigs, ParameterConfigWithRelations } from '@/hooks/useParameterConfigs';
import { AddParameterDialog } from './AddParameterDialog';
import { EditParameterDialog } from './EditParameterDialog';
import { ChemicalFormula } from '@/components/ui/chemical-formula';
import { AddParameterConfigDialog } from './AddParameterConfigDialog';
import { Database } from '@/integrations/supabase/types';
import { matrices, matrixLabels, type MatrixType } from '@/constants/matrices';
import { matrixCandidateNames } from '@/constants/matrixCatalogue';
import { useRestoreStarterCatalogue } from '@/hooks/useStarterCatalogue';
import { useAuth } from '@/hooks/useAuth';
import { toast } from 'sonner';
import { errorMessage } from '@/lib/errorMessage';
import { AlertDialog, AlertDialogContent, AlertDialogHeader, AlertDialogTitle, AlertDialogDescription, AlertDialogFooter, AlertDialogCancel, AlertDialogAction } from '@/components/ui/alert-dialog';

type Parameter = Database['public']['Tables']['parameters']['Row'];

const categoryLabels: Record<string, string> = {
  wet_chemistry: 'Wet Chemistry',
  instrumentation: 'Instrumentation',
  microbiology: 'Microbiology',
};

const categoryStyles: Record<string, string> = {
  wet_chemistry: 'bg-primary/10 text-primary border-primary/20',
  instrumentation: 'bg-accent/10 text-accent border-accent/20',
  microbiology: 'bg-warning/10 text-warning border-warning/20',
};

export function ParameterLibrary() {
  const [searchQuery, setSearchQuery] = useState('');
  const [categoryFilter, setCategoryFilter] = useState<string>('all');
  const [matrixFilter, setMatrixFilter] = useState<MatrixType | 'all'>('all');
  const [restoreOpen, setRestoreOpen] = useState(false);
  const {isAdmin} = useAuth();
  const restore = useRestoreStarterCatalogue();
  const selectedMatrix = matrixFilter === 'all' ? undefined : matrixFilter;
  const [addParamDialogOpen, setAddParamDialogOpen] = useState(false);
  const [editParamDialogOpen, setEditParamDialogOpen] = useState(false);
  const [addConfigDialogOpen, setAddConfigDialogOpen] = useState(false);
  const [selectedParameterId, setSelectedParameterId] = useState<string | undefined>();
  const [selectedParameter, setSelectedParameter] = useState<Parameter | null>(null);
  const [selectedConfig, setSelectedConfig] = useState<ParameterConfigWithRelations | null>(null);
  
  const { data: parameters = [], isLoading, isError: parametersError } = useParameters();
  const { data: configs = [], isLoading: configsLoading, isError: configsError } = useParameterConfigs();
  
  const filteredParams = parameters.filter(param => {
    const matchesSearch = 
      param.name.toLowerCase().includes(searchQuery.toLowerCase()) ||
      param.abbreviation.toLowerCase().includes(searchQuery.toLowerCase());
    const matchesCategory = categoryFilter === 'all' || param.lab_section === categoryFilter;
    return matchesSearch && matchesCategory;
  });

  const configsByParameter = new Map<string, ParameterConfigWithRelations[]>();
  for (const config of configs) {
    const group = configsByParameter.get(config.parameter_id) ?? [];
    group.push(config);
    configsByParameter.set(config.parameter_id, group);
  }

  const matrixCounts = matrices.map(m => ({ ...m, count: new Set(configs.filter(c => c.matrix === m.value && c.parameter && c.method).map(c => c.parameter_id)).size }));
  const candidateNames = selectedMatrix ? matrixCandidateNames[selectedMatrix] ?? [] : [];
  const missingCandidates = candidateNames.filter(name => !parameters.some(p => p.name.toLowerCase() === name.toLowerCase()));
  const restoreDefaults = async () => {
    try {
      const result = await restore.mutateAsync();
      toast.success(`Starter catalogue: ${result.parameters} parameters, ${result.methods} methods and ${result.configurations} configurations added.`);
      setRestoreOpen(false);
    } catch (error) { toast.error(errorMessage(error, 'Unable to restore starter catalogue.')); }
  };

  const handleConfigureParameter = (paramId: string) => {
    setSelectedConfig(null);
    setSelectedParameterId(paramId);
    setAddConfigDialogOpen(true);
  };

  const handleEditParameter = (param: Parameter) => {
    setSelectedParameter(param);
    setEditParamDialogOpen(true);
  };

  if (parametersError || configsError) return <p role="alert" className="text-destructive">Unable to load the parameter library. Refresh or check your laboratory access.</p>;
  if (isLoading || configsLoading) {
    return (
      <div className="flex items-center justify-center h-64">
        <Loader2 className="w-8 h-8 animate-spin text-primary" />
      </div>
    );
  }

  return (
    <div className="lab-workspace">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold text-foreground">Parameter Library</h1>
          <p className="text-sm text-muted-foreground mt-1">
            Configure detection limits, units, and validation rules for each parameter
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          {isAdmin && <Button variant="outline" onClick={() => setRestoreOpen(true)} disabled={restore.isPending}><Download className="w-4 h-4 mr-2" />Load Starter Catalogue</Button>}
          <Button variant="outline" onClick={() => { setSelectedConfig(null); setSelectedParameterId(undefined); setAddConfigDialogOpen(true); }}>
            <Settings2 className="w-4 h-4 mr-2" />
            Add Configuration
          </Button>
          <Button onClick={() => setAddParamDialogOpen(true)}>
            <Plus className="w-4 h-4 mr-2" />
            Add Parameter
          </Button>
        </div>
      </div>

      <MetricStrip label="Parameter categories" metrics={[
        {label:'All parameters', value:parameters.length, active:categoryFilter === 'all', onSelect:()=>setCategoryFilter('all')},
        ...Object.entries(categoryLabels).map(([key,label])=>({label,value:parameters.filter(p=>p.lab_section===key).length,active:categoryFilter===key,onSelect:()=>setCategoryFilter(key)})),
      ]}/>
      <section className="lab-section-card p-4 space-y-3" aria-label="Matrix catalogue coverage">
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-semibold">Matrix coverage</h2><span className="text-sm text-muted-foreground">{matrixCounts.filter(m => m.count > 0).length} of {matrices.length} matrices configured</span></div>
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-2">
          {matrixCounts.map(m => <button type="button" key={m.value} aria-pressed={matrixFilter===m.value} onClick={() => setMatrixFilter(matrixFilter===m.value?'all':m.value)} className={cn('border rounded-md text-left px-3 py-2 hover:bg-muted/50 transition-colors', matrixFilter===m.value && 'border-primary bg-muted')}><span className="text-xs font-medium block">{m.label}</span><span className="text-sm font-semibold">{m.count}</span> <span className="text-xs text-muted-foreground">configured</span></button>)}
        </div>
        {configs.length === 0 && <p role="status" className="text-sm text-muted-foreground">No analytical configurations yet. Load the starter catalogue to add the shipped Surface Water, Wastewater, Soil and Sediment tests. Review their methods and limits against your laboratory SOPs.</p>}
        {selectedMatrix && candidateNames.length > 0 && <div className="border-t pt-3 text-sm space-y-1"><p className="font-medium">Suggested analytes for {matrixLabels[selectedMatrix]}</p><p className="text-muted-foreground">{candidateNames.join(', ')}. These are setup suggestions, not approved tests; select a parameter below and configure its laboratory method and limits.</p>{missingCandidates.length>0 && <p className="text-muted-foreground">Not yet in your parameter library: {missingCandidates.join(', ')}. Use Add Parameter to create these with {matrixLabels[selectedMatrix]} selected.</p>}</div>}
      </section>
      <div className="lab-section-card">
        <RegisterHeader title="Parameter and matrix register" count={`${filteredParams.length} parameters`}>
        <div className="relative flex-1 max-w-md">
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-muted-foreground" />
          <Input
            aria-label="Search parameters" placeholder="Search parameters..."
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            className="pl-9"
          />
        </div>
        <Select value={categoryFilter} onValueChange={setCategoryFilter}>
          <SelectTrigger className="w-[200px]">
            <Filter className="w-4 h-4 mr-2" />
            <SelectValue placeholder="All Categories" />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="all">All Categories</SelectItem>
            <SelectItem value="wet_chemistry">Wet Chemistry</SelectItem>
            <SelectItem value="instrumentation">Instrumentation</SelectItem>
            <SelectItem value="microbiology">Microbiology</SelectItem>
          </SelectContent>
        </Select>

        <Select value={matrixFilter} onValueChange={value => setMatrixFilter(value as MatrixType | 'all')}>
          <SelectTrigger aria-label="Matrix filter" className="w-[190px]"><SelectValue/></SelectTrigger>
          <SelectContent><SelectItem value="all">All matrices</SelectItem>{matrices.map(m => <SelectItem key={m.value} value={m.value}>{m.label}</SelectItem>)}</SelectContent>
        </Select>
        </RegisterHeader>
        {selectedMatrix && <p className="px-4 py-2 text-xs text-muted-foreground">Showing all library parameters for {matrixLabels[selectedMatrix]}; unconfigured rows are not available for sample registration.</p>}
        <Table className="workspace-register-table">
          <TableHeader>
            <TableRow>
              <TableHead>Parameter</TableHead>
              <TableHead>Category</TableHead>
              <TableHead>Analyte Group</TableHead>
              <TableHead>Matrix</TableHead>
              <TableHead>Method</TableHead>
              <TableHead className="text-right">MDL</TableHead>
              <TableHead className="text-right">LOQ</TableHead>
              <TableHead>Unit</TableHead>
              <TableHead className="w-[50px]"></TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {filteredParams.length === 0 ? (
              <TableRow>
                <TableCell colSpan={9} className="text-center py-8 text-muted-foreground">
                  {parameters.length === 0 
                    ? 'No parameters configured. Add your first parameter to get started.'
                    : 'No parameters match your search criteria.'}
                </TableCell>
              </TableRow>
            ) : (
              filteredParams.flatMap((param) => {
                const group = configsByParameter.get(param.id) ?? [];
                const displayConfigs = selectedMatrix ? group.filter(c => c.matrix === selectedMatrix) : group;
                const rows: (ParameterConfigWithRelations | undefined)[] = displayConfigs.length ? displayConfigs : [undefined];
                return rows.map(config => {
                const method = config?.method;
                const ambiguous = !!config && group.filter(c => c.matrix === config.matrix).length > 1;
                
                return (
                  <TableRow key={config?.id ?? param.id}>
                    <TableCell>
                      <div>
                        <span className="font-medium">{param.name}</span>
                        <span className="text-muted-foreground ml-2">
                          (<ChemicalFormula formula={param.abbreviation} />)
                        </span>
                      </div>
                      {param.cas_number && (
                        <span className="text-xs text-muted-foreground">CAS: {param.cas_number}</span>
                      )}
                    </TableCell>
                    <TableCell>
                      <Badge 
                        variant="outline" 
                        className={cn('text-xs', categoryStyles[param.lab_section] || '')}
                      >
                        {categoryLabels[param.lab_section] || param.lab_section}
                      </Badge>
                    </TableCell>
                    <TableCell className="text-muted-foreground">
                      {param.analyte_group}
                    </TableCell>
                    <TableCell>
                      {config ? matrixLabels[config.matrix] ?? (config.matrix === 'water' ? 'Water (legacy)' : config.matrix) : selectedMatrix ? matrixLabels[selectedMatrix] : '—'}
                      {!config && <p className="text-xs text-muted-foreground">Not configured</p>}
                      {ambiguous && <p className="text-xs text-amber-700 dark:text-amber-400">Multiple methods — QA review required</p>}
                    </TableCell>
                    <TableCell>
                      {method ? (
                        <span className="text-sm font-mono">{method.code}</span>
                      ) : (
                        <span className="text-muted-foreground">—</span>
                      )}
                    </TableCell>
                    <TableCell className="text-right font-mono">
                      {config?.mdl ?? '—'}
                    </TableCell>
                    <TableCell className="text-right font-mono">
                      {config?.loq ?? '—'}
                    </TableCell>
                    <TableCell>
                      {config?.canonical_unit ?? '—'}
                    </TableCell>
                    <TableCell className="whitespace-nowrap">
                      {config ? <Button variant="outline" size="sm" onClick={() => { setSelectedConfig(config); setSelectedParameterId(undefined); setAddConfigDialogOpen(true); }}>Edit limits</Button> : null}
                      <Button variant={config ? "ghost" : "outline"} size="sm" title="Add matrix configuration" aria-label={`Configure matrices for ${param.name}`} onClick={() => handleConfigureParameter(param.id)}><Settings2 className="w-4 h-4" />{!config && "Configure matrix"}</Button>
                      <Button 
                        variant="ghost" 
                        size="icon"
                        onClick={() => handleEditParameter(param)}
                        title="Edit parameter"
                      >
                        <Pencil className="w-4 h-4" />
                      </Button>
                    </TableCell>
                  </TableRow>
                );
                });
              })
            )}
          </TableBody>
        </Table>
      </div>

      <AlertDialog open={restoreOpen} onOpenChange={open => { if (!restore.isPending) setRestoreOpen(open); }}>
        <AlertDialogContent><AlertDialogHeader><AlertDialogTitle>Load the environmental starter catalogue?</AlertDialogTitle>
        <AlertDialogDescription>Add missing starter parameters, methods and configurations for Surface Water, Wastewater, Soil and Sediment to this laboratory. Existing parameters, matrix configurations and methods will not be overwritten. Review the starter methods, units and limits against your laboratory SOPs before assigning tests. Other matrices require laboratory-specific configuration.</AlertDialogDescription></AlertDialogHeader>
        <AlertDialogFooter><AlertDialogCancel disabled={restore.isPending}>Cancel</AlertDialogCancel><AlertDialogAction disabled={restore.isPending} onClick={event => {event.preventDefault(); void restoreDefaults();}}>{restore.isPending ? 'Loading catalogue…' : 'Load missing starter tests'}</AlertDialogAction></AlertDialogFooter></AlertDialogContent>
      </AlertDialog>
      <AddParameterDialog open={addParamDialogOpen} onOpenChange={setAddParamDialogOpen} preselectedMatrix={selectedMatrix} />
      <EditParameterDialog 
        open={editParamDialogOpen} 
        onOpenChange={(open) => {
          setEditParamDialogOpen(open);
          if (!open) setSelectedParameter(null);
        }}
        parameter={selectedParameter}
      />
      <AddParameterConfigDialog 
        open={addConfigDialogOpen} 
        onOpenChange={(open) => {
          setAddConfigDialogOpen(open);
          if (!open) { setSelectedParameterId(undefined); setSelectedConfig(null); }
        }}
        preselectedParameterId={selectedParameterId}
        preselectedMatrix={selectedMatrix}
        configuration={selectedConfig}
      />
    </div>
  );
}
