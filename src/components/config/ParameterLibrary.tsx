import { MetricStrip, RegisterHeader } from '@/components/workspace/Workspace';
import { useState } from 'react';
import { useSearchParams } from 'react-router-dom';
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
import { useAllDepartments } from '@/hooks/useDepartments';
import { useParameterConfigs, ParameterConfigWithRelations } from '@/hooks/useParameterConfigs';
import { AddParameterDialog } from './AddParameterDialog';
import { EditParameterDialog } from './EditParameterDialog';
import { ChemicalFormula } from '@/components/ui/chemical-formula';
import { AddParameterConfigDialog } from './AddParameterConfigDialog';
import { ConfigureParameterMatricesDialog } from './ConfigureParameterMatricesDialog';
import { ConfigureStarterTestsDialog } from './ConfigureStarterTestsDialog';
import { Database } from '@/integrations/supabase/types';
import { matrixLabel, type MatrixType } from '@/constants/matrices';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import { StarterPacksDialog } from './StarterPacksDialog';
import { useRestoreStarterCatalogue } from '@/hooks/useStarterCatalogue';
import { useAuth } from '@/hooks/useAuth';
import { toast } from 'sonner';
import { providerErrorMessage } from '@/lib/errorMessage';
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
  const registry=useMatrixRegistry();
  const {matrices,labels:matrixLabels,starterForMatrix,starterForParameter:findStarterProfile}=registry;
  const [packsOpen,setPacksOpen]=useState(false);
  const [searchQuery, setSearchQuery] = useState('');
  const [categoryFilter, setCategoryFilter] = useState<string>('all');
  const [searchParams] = useSearchParams();
  const initialMatrix = searchParams.get('matrix') ?? 'all';
  const [matrixFilter, setMatrixFilter] = useState<MatrixType | 'all'>(initialMatrix);
  const [restoreOpen, setRestoreOpen] = useState(false);
  const [batchOpen, setBatchOpen] = useState(false);
  const {isAdmin} = useAuth();
  const restore = useRestoreStarterCatalogue();
  const selectedMatrix = matrices.some(m=>m.value===matrixFilter) ? matrixFilter : undefined;
  const [addParamDialogOpen, setAddParamDialogOpen] = useState(false);
  const [editParamDialogOpen, setEditParamDialogOpen] = useState(false);
  const [addConfigDialogOpen, setAddConfigDialogOpen] = useState(false);
  const [selectedParameterId, setSelectedParameterId] = useState<string | undefined>();
  const [selectedParameter, setSelectedParameter] = useState<Parameter | null>(null);
  const [matrixParameter, setMatrixParameter] = useState<Parameter | null>(null);
  const [selectedConfig, setSelectedConfig] = useState<ParameterConfigWithRelations | null>(null);
  
  const { data: parameters = [], isLoading, isError: parametersError } = useParameters();
  const { data: departments = [], isError: departmentsError, isLoading: departmentsLoading } = useAllDepartments();
  const starterForParameter = (matrix: string, p: Parameter) =>
    (!p.department_id || departments.some(d => d.id === p.department_id && d.slug === p.lab_section.replace(/_/g, '-')))
      ? findStarterProfile(matrix, p) : undefined;
  const departmentKey = (p: Parameter) => p.department_id ?? departments.find(d => d.slug.replace(/-/g, '_') === p.lab_section)?.id ?? `legacy:${p.lab_section}`;
  const departmentCategories = new Map(departments.map(d => [d.id, d.name + (d.is_active ? '' : ' (inactive)')]));
  for (const p of parameters) {
    const key = departmentKey(p);
    if (!departmentCategories.has(key)) departmentCategories.set(key, p.department_id ? 'Department unavailable' : `Legacy: ${categoryLabels[p.lab_section] ?? p.lab_section}`);
  }
  const { data: configs = [], isLoading: configsLoading, isError: configsError } = useParameterConfigs();
  
  const configsByParameter = new Map<string, ParameterConfigWithRelations[]>();
  for (const config of configs) {
    const group = configsByParameter.get(config.parameter_id) ?? [];
    group.push(config);
    configsByParameter.set(config.parameter_id, group);
  }

  const filteredParams = parameters.filter(param => {
    const matchesSearch = 
      param.name.toLowerCase().includes(searchQuery.toLowerCase()) ||
      param.abbreviation.toLowerCase().includes(searchQuery.toLowerCase());
    const matchesCategory = categoryFilter === 'all' || departmentKey(param) === categoryFilter;
    const matchesMatrix = !selectedMatrix || configsByParameter.get(param.id)?.some(c => c.matrix === selectedMatrix)
      || !!starterForParameter(selectedMatrix, param);
    return matchesSearch && matchesCategory && matchesMatrix;
  });


  const matrixCounts = matrices.map(m => ({
    ...m,
    count: new Set(configs.filter(c => c.matrix === m.value && c.parameter && c.method).map(c => c.parameter_id)).size,
    referenceCount: starterForMatrix(m.value).length,
  }));
  const starterProfiles = selectedMatrix ? starterForMatrix(selectedMatrix) : [];
  const missingProfiles = starterProfiles.filter(profile => !parameters.some(p =>
    starterForParameter(profile.matrix, p) === profile));
  const configurableStarterTests = selectedMatrix ? parameters.flatMap(p => {
    const profile = starterForParameter(selectedMatrix, p);
    return profile && !configsByParameter.get(p.id)?.some(c => c.matrix === selectedMatrix)
      ? [{...profile,parameterId:p.id}] : [];
  }) : [];
  const selectedStarter = selectedMatrix && selectedParameterId && !selectedConfig && !configsByParameter.get(selectedParameterId)?.some(c => c.matrix === selectedMatrix)
    ? parameters.find(p => p.id === selectedParameterId)
    : undefined;
  const starter = selectedStarter && selectedMatrix ? starterForParameter(selectedMatrix, selectedStarter) : undefined;
  const restoreDefaults = async () => {
    try {
      const result = await restore.mutateAsync();
      toast.success(`Starter catalogue: ${result.parameters} parameters, ${result.methods} methods and ${result.configurations} configurations added.`);
      setRestoreOpen(false);
    } catch (error) { toast.error(providerErrorMessage(error, 'Unable to confirm catalogue restoration. Refresh the register before retrying.')); }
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

  if (registry.error) return <p role="alert" className="text-destructive">Matrix registry unavailable. <Button variant="link" onClick={()=>registry.refresh()}>Retry</Button></p>;
  if (parametersError || configsError || departmentsError) return <p role="alert" className="text-destructive">Unable to load the parameter library. Refresh or check your laboratory access.</p>;
  if (!registry.ready || isLoading || configsLoading || departmentsLoading) {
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
            Configure detection limits, units, and validation rules for each parameter. Configured parameters cannot be deleted.
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          {isAdmin && registry.hasProvider && <Button variant="outline" onClick={()=>setPacksOpen(true)}><Download className="w-4 h-4 mr-2"/>Starter Packs</Button>}
          {isAdmin && (!registry.hasProvider || matrices.some(m=>m.value==='surface_water')) && <Button variant="outline" onClick={() => setRestoreOpen(true)} disabled={restore.isPending}><Download className="w-4 h-4 mr-2" />Load Starter Catalogue</Button>}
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
        ...Array.from(departmentCategories, ([key,label])=>({label,value:parameters.filter(p=>departmentKey(p)===key).length,active:categoryFilter===key,onSelect:()=>setCategoryFilter(key)})),
      ]}/>
      <section className="lab-section-card p-4 space-y-3" aria-label="Matrix catalogue coverage">
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-semibold">Matrix coverage</h2><span className="text-sm text-muted-foreground">{matrixCounts.filter(m => m.count > 0).length} of {matrices.length} matrices configured</span></div>
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-2 max-h-56 overflow-y-auto pr-1">
          {matrixCounts.map(m => <button type="button" key={m.value} aria-pressed={matrixFilter===m.value} onClick={() => setMatrixFilter(matrixFilter===m.value?'all':m.value)} className={cn('border rounded-md text-left px-3 py-2 hover:bg-muted/50 transition-colors', matrixFilter===m.value && 'border-primary bg-muted')}><span className="text-xs font-medium block">{m.label}</span><span className="text-sm font-semibold">{m.count}</span> <span className="text-xs text-muted-foreground">configured</span><span className="text-xs text-muted-foreground block">{m.referenceCount} reference profiles</span></button>)}
        </div>
        {configs.length === 0 && <p role="status" className="text-sm text-muted-foreground">Install relevant starter packs and configure tests for your laboratory matrices. Review analytical methods, units and limits against your SOPs.</p>}
        {selectedMatrix && <div className="border-t pt-3 text-sm space-y-2">
          <div className="flex flex-wrap justify-between items-center gap-2"><p className="font-medium">{matrixLabels[selectedMatrix]} reference profiles</p>{isAdmin && configurableStarterTests.length > 0 && <Button size="sm" variant="outline" onClick={() => setBatchOpen(true)}>Configure starter tests ({configurableStarterTests.length})</Button>}</div>
          <p className="text-muted-foreground">Configured tests are assignable to samples. Reference profiles include suggested methods and reporting units, but require laboratory-approved configuration and limits before use.</p>
          {missingProfiles.length > 0 && <details className="text-muted-foreground">
            <summary className="cursor-pointer">{missingProfiles.length} reference parameters not yet loaded into this laboratory</summary>
            <p className="mt-2">{missingProfiles.map(p => p.parameterName).join(', ')}. {isAdmin ? 'Load or repair the relevant starter pack to import missing definitions and methods.' : 'Ask your laboratory administrator to load the catalogue.'}</p>
          </details>}
        </div>}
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
            {Array.from(departmentCategories, ([key,label]) => <SelectItem key={key} value={key}>{label}</SelectItem>)}
          </SelectContent>
        </Select>

        <Select value={selectedMatrix ?? 'all'} onValueChange={value => setMatrixFilter(value as MatrixType | 'all')}>
          <SelectTrigger aria-label="Matrix filter" className="w-[190px]"><SelectValue/></SelectTrigger>
          <SelectContent><SelectItem value="all">All matrices</SelectItem>{matrices.map(m => <SelectItem key={m.value} value={m.value}>{m.label}</SelectItem>)}</SelectContent>
        </Select>
        </RegisterHeader>
        {selectedMatrix && <p className="px-4 py-2 text-xs text-muted-foreground">Showing configured tests and relevant starter profiles for {matrixLabels[selectedMatrix]}. Use All matrices to configure other custom parameters.</p>}
        <Table className="workspace-register-table">
          <TableHeader>
            <TableRow>
              <TableHead>Parameter</TableHead>
              <TableHead>Department</TableHead>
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
                const reference = !config && selectedMatrix ? starterForParameter(selectedMatrix, param) : undefined;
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
                        className={cn('text-xs', !param.department_id ? categoryStyles[param.lab_section] || '' : '')}
                      >
                        {departmentCategories.get(departmentKey(param)) ?? 'Department unavailable'}
                      </Badge>
                    </TableCell>
                    <TableCell className="text-muted-foreground">
                      {param.analyte_group}
                    </TableCell>
                    <TableCell>
                      {config ? matrixLabels[config.matrix] ?? matrixLabel(config.matrix) : selectedMatrix ? matrixLabels[selectedMatrix] : '—'}
                      {!config && <p className="text-xs text-muted-foreground">{reference ? "Reference · not configured" : "Not configured"}</p>}
                      {ambiguous && <p className="text-xs text-amber-700 dark:text-amber-400">Multiple methods — QA review required</p>}
                    </TableCell>
                    <TableCell>
                      {method ? (
                        <span className="text-sm font-mono">{method.code}</span>
                      ) : (
                        <span className="text-muted-foreground" title={reference?.basis}>{reference?.methodCode ?? "—"}</span>
                      )}
                    </TableCell>
                    <TableCell className="text-right font-mono">
                      {config?.mdl ?? '—'}
                    </TableCell>
                    <TableCell className="text-right font-mono">
                      {config?.loq ?? '—'}
                    </TableCell>
                    <TableCell>
                      {config?.canonical_unit ?? reference?.unit ?? '—'}
                    </TableCell>
                    <TableCell className="whitespace-nowrap">
                      {config ? <Button variant="outline" size="sm" onClick={() => { setSelectedConfig(config); setSelectedParameterId(undefined); setAddConfigDialogOpen(true); }}>Edit limits</Button> : null}
                      <Button variant={config ? "ghost" : "outline"} size="sm" title="Add matrix configuration" aria-label={`Configure matrices for ${param.name}`} onClick={() => handleConfigureParameter(param.id)}><Settings2 className="w-4 h-4" />{!config && "Configure matrix"}</Button>
                      {isAdmin && <Button variant="ghost" size="sm" onClick={() => setMatrixParameter(param)} aria-label={`Configure multiple matrices for ${param.name}`}>Multiple matrices</Button>}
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
        <AlertDialogDescription>Import missing environmental parameters and reference methods for all twelve matrices, plus the existing shipped test configurations for Surface Water, Wastewater, Soil and Sediment. Existing laboratory settings will not be overwritten. Review methods, units and limits against your laboratory SOPs. Reference profiles require laboratory-approved limits before they can be assigned.</AlertDialogDescription></AlertDialogHeader>
        <AlertDialogFooter><AlertDialogCancel disabled={restore.isPending}>Cancel</AlertDialogCancel><AlertDialogAction disabled={restore.isPending} onClick={event => {event.preventDefault(); void restoreDefaults();}}>{restore.isPending ? 'Loading catalogue…' : 'Load missing starter tests'}</AlertDialogAction></AlertDialogFooter></AlertDialogContent>
      </AlertDialog>
      {packsOpen && <StarterPacksDialog onClose={()=>setPacksOpen(false)}/>}
      {batchOpen && selectedMatrix && <ConfigureStarterTestsDialog key={selectedMatrix} matrix={selectedMatrix} tests={configurableStarterTests} onClose={() => setBatchOpen(false)}/>}
      <AddParameterDialog open={addParamDialogOpen} onOpenChange={setAddParamDialogOpen} preselectedMatrix={selectedMatrix} />
      <EditParameterDialog 
        open={editParamDialogOpen} 
        onOpenChange={(open) => {
          setEditParamDialogOpen(open);
          if (!open) setSelectedParameter(null);
        }}
        parameter={selectedParameter}
      />
      {matrixParameter && <ConfigureParameterMatricesDialog key={matrixParameter.id} parameter={matrixParameter} onClose={() => setMatrixParameter(null)} />}
      <AddParameterConfigDialog 
        open={addConfigDialogOpen} 
        onOpenChange={(open) => {
          setAddConfigDialogOpen(open);
          if (!open) { setSelectedParameterId(undefined); setSelectedConfig(null); }
        }}
        preselectedParameterId={selectedParameterId}
        preselectedMatrix={selectedMatrix}
        configuration={selectedConfig}
        starter={starter}
      />
    </div>
  );
}
