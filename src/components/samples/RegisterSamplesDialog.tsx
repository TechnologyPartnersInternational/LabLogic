import { labToday } from '@/lib/labDates';
import { useState, useEffect, useRef } from 'react';
import { Link } from 'react-router-dom';
import { useForm, useFieldArray } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import * as z from 'zod';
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
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  Form,
  FormControl,
  FormField,
  FormItem,
  FormLabel,
  FormMessage,
} from '@/components/ui/form';
import { Trash2, Loader2, Package, Copy } from 'lucide-react';
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from '@/components/ui/tooltip';
import { useProjects } from '@/hooks/useProjects';
import { useRegisterSamples, useSampleCountByProject } from '@/hooks/useSamples';
import { useAuth } from '@/hooks/useAuth';
import { useCommercialScope } from '@/hooks/useCommercialScope';
import { validateRegistrationSelection, planSampleIds } from '@/lib/sampleRegistration';
import { useParameterConfigs } from '@/hooks/useParameterConfigs';
import { useMatrixDepths } from '@/hooks/useMatrixDepths';
import { toast } from 'sonner';
import { Database } from '@/integrations/supabase/types';
import { Checkbox } from '@/components/ui/checkbox';
import { SampleIdGenerator } from './SampleIdGenerator';
import { ControlSampleButton } from './ControlSampleButton';
import { isQcSampleType, registrationSampleType } from '@/lib/qcSampleTypes';
import { matrices as environmentalMatrices, matrixCodePattern, type MatrixType } from '@/constants/matrices';
import { ApplyTestPackage } from '@/components/config/TestPackages';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';

const preservationTypes = [
  { value: 'none', label: 'None' },
  { value: 'ice', label: 'Ice (4°C)' },
  { value: 'hno3', label: 'HNO₃' },
  { value: 'h2so4', label: 'H₂SO₄' },
  { value: 'hcl', label: 'HCl' },
  { value: 'naoh', label: 'NaOH' },
  { value: 'na2s2o3', label: 'Na₂S₂O₃' },
  { value: 'zn_acetate', label: 'Zinc Acetate' },
];

const containerTypes = [
  { value: 'plastic', label: 'Plastic' },
  { value: 'glass', label: 'Glass' },
  { value: 'amber', label: 'Amber' },
  { value: 'hdpe', label: 'HDPE' },
  { value: 'sterile', label: 'Sterile' },
];

const sampleConditions = [
  { value: 'intact', label: 'Intact' },
  { value: 'damaged', label: 'Damaged' },
  { value: 'leaking', label: 'Leaking' },
  { value: 'seal_broken', label: 'Seal Broken' },
  { value: 'frozen', label: 'Frozen' },
  { value: 'warm', label: 'Warm (>6°C)' },
];

const sampleSchema = z.object({
  lab_id: z.string().optional(), // Auto-generated
  field_id: z.string().min(1, 'Field ID is required'),
  sample_type: z.enum(['normal', 'qc']).default('normal'),
  qc_type: z.string().optional(),
  matrix: z.string().regex(matrixCodePattern).refine(m=>m!=='water','Select a specific matrix'),
  location: z.string().optional(),
  depths: z.array(z.string()).default([]),
  custom_depth: z.string().optional(),
  collection_date: z.string().min(1, 'Collection date is required'),
  collection_time: z.string().optional(),
  preservation_types: z.array(z.string()).optional(),
  container_types: z.array(z.string()).optional(),
  container_conditions: z.record(z.string(), z.string()).optional(),
  container_count: z.number().min(1).optional(),
});

const formSchema = z.object({
  project_id: z.string().min(1, 'Project is required'),
  samples: z.array(sampleSchema).min(1, 'At least one sample is required'),
  selected_parameters: z.array(z.string()).min(1, 'Select at least one parameter'),
});

type FormValues = z.infer<typeof formSchema>;
type RegistrationAttempt = { scope: string; samples: Database['public']['Tables']['samples']['Insert'][]; configIds: string[] };

interface RegisterSamplesDialogProps {
  children: React.ReactNode;
}

export function RegisterSamplesDialog({ children }: RegisterSamplesDialogProps) {
  const [open, setOpen] = useState(false);
  const scope = useCommercialScope();
  const scopeKey = JSON.stringify(scope.key);
  const [openedScope, setOpenedScope] = useState('');
  const [recovery, setRecovery] = useState<RegistrationAttempt | null>(null);
  const busy = useRef(false);
  const current = scope.enabled && openedScope === scopeKey;
  const registry=useMatrixRegistry();
  const {matrices,defaultMatrix,labels:matrixLabels}=registry;
  const { data: projects } = useProjects();
  const configsQuery = useParameterConfigs();
  const { data: parameterConfigs } = configsQuery;
  const configsVerified = configsQuery.isSuccess && !configsQuery.isFetching;
  const { data: matrixDepths } = useMatrixDepths();
  const registerSamples = useRegisterSamples();
  const { isAdmin, isLabSupervisor } = useAuth();

  const form = useForm<FormValues>({
    resolver: zodResolver(formSchema),
    defaultValues: {
      project_id: '',
      samples: [],
      selected_parameters: [],
    },
  });

  const { fields, append, remove } = useFieldArray({
    control: form.control,
    name: 'samples',
  });

  // Reset form completely when dialog opens to give a clean slate
  useEffect(() => {
    if (open && !recovery) {
      form.reset({
        project_id: '',
        samples: [],
        selected_parameters: [],
      });
    }
  }, [open, form, recovery]);

  // Watch project_id to get project code for Lab ID generation
  const watchedProjectId = form.watch('project_id');
  const selectedProject = projects?.find((p) => p.id === watchedProjectId);
  const projectCode = selectedProject?.code || 'LAB';

  // Fetch existing sample count for this project to avoid duplicate Lab IDs
  const sampleCount = useSampleCountByProject(watchedProjectId);
  const existingSampleCount = sampleCount.data ?? 0;

  // Calculate the starting counter based on existing samples
  const labIdCounter = existingSampleCount + 1;

  const plannedIds = planSampleIds(projectCode, labIdCounter, form.watch('samples'));

  const selectedMatrix = form.watch('samples.0.matrix');
  const selectedMatrices = new Set(form.watch('samples').map(sample => sample.matrix));
  const availableConfigs = parameterConfigs?.filter(config => selectedMatrices.has(config.matrix) && config.parameter && config.method) || [];
  const missingMatrices = [...selectedMatrices].filter(matrix => !availableConfigs.some(c => c.matrix === matrix));
  // Keep each matrix's methods separate. Changes to the batch must not silently
  // apply a test configuration belonging to a different sample matrix.
  const groupedConfigs = availableConfigs.reduce((acc, config) => {
    const group = `${matrixLabels[config.matrix] ?? config.matrix} — ${config.parameter?.analyte_group || 'Other'}`;
    if (!acc[group]) acc[group] = [];
    acc[group].push(config);
    return acc;
  }, {} as Record<string, typeof availableConfigs>);

  const runRegistration = async (attempt: RegistrationAttempt) => {
    if (!current || attempt.scope !== scopeKey || busy.current || registerSamples.isPending) return;
    busy.current = true;
    try {
      const createdCount = await registerSamples.mutateAsync({ samples: attempt.samples, configIds: attempt.configIds });
      toast.success(`${createdCount} sample(s) registered with their matrix-specific tests`);
      setRecovery(null);
      setOpen(false);
      form.reset();
    } catch {
      // Retain the exact physical IDs and configuration, not a regenerated
      // sequence after a refetch. The database rejects duplicate IDs atomically.
      setRecovery(attempt);
      toast.error('Registration outcome not confirmed. Check the sample register before retrying.');
    } finally {
      busy.current = false;
    }
  };

  const onSubmit = async (values: FormValues) => {
    if (!current || recovery || busy.current || registerSamples.isPending) return;
    if (!registry.ready || values.samples.some(s=>!matrices.some(m=>m.value===s.matrix))) {toast.error('Verify the current laboratory matrix registry before registering.');return;}
    if (values.samples.some(sample => sample.sample_type === 'qc' && !isQcSampleType(sample.qc_type))) {
      toast.error('Choose a valid QC sample type before registering.');
      return;
    }
    if (!sampleCount.isSuccess || sampleCount.isFetching || !configsVerified || !parameterConfigs) {
      toast.error('Verify the current sample IDs and configurations before registering.');
      return;
    }
    const selectionError = validateRegistrationSelection(values.samples, values.selected_parameters, availableConfigs);
    if (selectionError) {
      toast.error(selectionError);
      return;
    }
    {
      // Create samples - split rows with multiple depths into multiple records
      const samplesData: Database['public']['Tables']['samples']['Insert'][] = [];
      const ids = planSampleIds(projectCode, labIdCounter, values.samples);
      values.samples.forEach((sample, index) => {
        for (const specimen of ids[index]) {
          samplesData.push({
            sample_id: specimen.sample_id,
            field_id: sample.field_id || null,
            project_id: values.project_id,
            matrix: sample.matrix as MatrixType,
            location: sample.location || null,
            depth: specimen.depth,
            collection_date: sample.collection_date,
            collection_time: sample.collection_time || null,
            sample_type: registrationSampleType(sample.sample_type, sample.qc_type),
            preservation_type: sample.preservation_types?.length ? sample.preservation_types.join(',') : null,
            container_type: sample.container_types?.length ? sample.container_types : null,
            sample_condition: (sample.container_conditions || {}),
            container_count: sample.container_count || 1,
          });
        }
      });

      await runRegistration({ scope: scopeKey, samples: samplesData, configIds: [...values.selected_parameters] });
    }
  };

  const addSample = (fieldId?: string, isQc: boolean = false, qcType?: string) => {
    const lastSample = fields[fields.length - 1];
    const currentMatrix = lastSample?.matrix || defaultMatrix;
    const newIndex = fields.length;
    
    append({
      lab_id: '', // Lab id will be dynamically calculated
      field_id: fieldId || '',
      sample_type: isQc ? 'qc' : 'normal',
      qc_type: qcType,
      matrix: currentMatrix,
      location: lastSample?.location || '',
      depths: [],
      custom_depth: '',
      collection_date: lastSample?.collection_date || labToday(),
      collection_time: '',
      preservation_types: lastSample?.preservation_types || [],
      container_types: lastSample?.container_types || [],
      container_conditions: {},
      container_count: 1,
    });
  };

  // Copy characteristics from previous sample
  const copyFromPrevious = (index: number) => {
    if (index === 0) return;
    const previousSample = form.getValues(`samples.${index - 1}`);
    const currentSample = form.getValues(`samples.${index}`);
    
    // Preserve current field_id and lab_id, copy everything else
    form.setValue(`samples.${index}`, {
      ...currentSample,
      matrix: previousSample.matrix,
      location: previousSample.location,
      depths: previousSample.depths || [],
      custom_depth: previousSample.custom_depth || '',
      collection_date: previousSample.collection_date,
      collection_time: previousSample.collection_time,
      preservation_types: previousSample.preservation_types || [],
      container_types: previousSample.container_types || [],
      container_conditions: previousSample.container_conditions || {},
      container_count: previousSample.container_count,
    });
  };

  // Handle serial ID generation
  const handleGenerateSeries = (fieldIds: string[]) => {
    const currentMatrix = fields[0]?.matrix || defaultMatrix;
    const currentDate = fields[0]?.collection_date || labToday();
    const currentLocation = fields[0]?.location || '';
    const currentPreservations = fields[0]?.preservation_types || [];
    const currentContainers = fields[0]?.container_types || [];
    const currentConditions = fields[0]?.container_conditions || {};
    const currentCount = fields[0]?.container_count || 1;
    
    // Build all samples at once and append them together
    const newSamples = fieldIds.map((fieldId, i) => ({
      lab_id: '',
      field_id: fieldId,
      sample_type: 'normal' as const,
      qc_type: undefined,
      matrix: currentMatrix as MatrixType,
      location: currentLocation,
      depths: [],
      custom_depth: '',
      collection_date: currentDate,
      collection_time: '',
      preservation_types: currentPreservations,
      container_types: currentContainers,
      container_conditions: currentConditions,
      container_count: currentCount,
    }));
    
    // Append all samples at once to avoid stale index issues
    newSamples.forEach(sample => append(sample));
  };

  // Handle control sample addition
  const handleAddControl = (controlType: string, fieldId: string) => {
    addSample(fieldId, true, controlType);
  };

  const toggleParameter = (configId: string) => {
    const current = form.getValues('selected_parameters');
    if (current.includes(configId)) {
      form.setValue('selected_parameters', current.filter(id => id !== configId));
    } else {
      form.setValue('selected_parameters', [...current, configId]);
    }
  };

  const toggleGroup = (configs: typeof availableConfigs) => {
    const current = form.getValues('selected_parameters');
    const groupIds = configs.map(c => c.id);
    const allSelected = groupIds.every(id => current.includes(id));
    
    if (allSelected) {
      form.setValue('selected_parameters', current.filter(id => !groupIds.includes(id)));
    } else {
      const newSelection = [...new Set([...current, ...groupIds])];
      form.setValue('selected_parameters', newSelection);
    }
  };

  const selectedParams = form.watch('selected_parameters');
  const staleParams = selectedParams.filter(id => !availableConfigs.some(config => config.id === id));
  if (!isAdmin && !isLabSupervisor) return null;

  return (
    <Dialog open={open} onOpenChange={(next) => {
      if (busy.current || registerSamples.isPending) return;
      if (next && !recovery) setOpenedScope(scopeKey);
      setOpen(next);
    }}>
      <DialogTrigger asChild>{children}</DialogTrigger>
      <DialogContent className="max-w-4xl max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Register Samples</DialogTitle>
          <DialogDescription>
            Register new samples upon receipt and assign parameters for analysis.
          </DialogDescription>
        </DialogHeader>

        {!current ? <div role="alert" className="space-y-3 text-sm text-destructive">
          <p>Laboratory session changed. A previous registration may have completed. Reopen the dialog for the current laboratory.</p>
          <Button type="button" variant="outline" disabled={registerSamples.isPending} onClick={() => { setRecovery(null); setOpen(false); }}>Discard previous dialog and reopen</Button>
        </div> : recovery ? <div className="space-y-4">
          <div role="alert" className="space-y-2 text-sm text-destructive">
            <p>The registration request may have completed. Check these exact laboratory IDs in the sample register before retrying.</p>
            <ul className="max-h-40 overflow-y-auto list-disc pl-5">
              {recovery.samples.map(sample => <li key={sample.sample_id}>{sample.sample_id} — {sample.field_id}</li>)}
            </ul>
            <p>If none exists, retry the same registration. It will use the original IDs and tests, not new ones. If any exists, reconcile the register before starting a new batch.</p>
          </div>
          <DialogFooter className="flex-wrap gap-2">
            <Button type="button" variant="outline" disabled={registerSamples.isPending} onClick={() => setOpen(false)}>Close and check register</Button>
            <Button type="button" disabled={registerSamples.isPending} onClick={() => void runRegistration(recovery)}>Retry exact registration</Button>
            <Button type="button" variant="outline" disabled={registerSamples.isPending} onClick={() => {setRecovery(null); form.reset({project_id:'',samples:[],selected_parameters:[]});}}>I checked the sample register; start a new registration</Button>
          </DialogFooter>
        </div> : <Form {...form}>
          <form onSubmit={form.handleSubmit(onSubmit)} className="space-y-6">
            {/* Project Selection */}
            <FormField
              control={form.control}
              name="project_id"
              render={({ field }) => (
                <FormItem>
                  <FormLabel>Project</FormLabel>
                  <Select onValueChange={field.onChange} value={field.value}>
                    <FormControl>
                      <SelectTrigger aria-label="Registration project">
                        <SelectValue placeholder="Select a project" />
                      </SelectTrigger>
                    </FormControl>
                    <SelectContent>
                      {!projects || projects.length === 0 ? (
                        <div className="py-6 text-center text-sm text-muted-foreground">
                          No projects yet. Create a project first.
                        </div>
                      ) : (
                        projects.filter(project => project.status === 'active').map((project) => (
                          <SelectItem key={project.id} value={project.id}>
                            {project.code} - {project.title}
                          </SelectItem>
                        ))
                      )}
                    </SelectContent>
                  </Select>
                  <FormMessage />
                </FormItem>
              )}
            />

            {/* Sample Entries */}
            <div className="space-y-4">
              <div className="flex items-center justify-between flex-wrap gap-2">
                <Label className="text-base font-semibold">
                  Samples {fields.length > 0 && `(${fields.length})`}
                </Label>
                <div className="flex gap-2">
                  <SampleIdGenerator onGenerate={handleGenerateSeries} />
                  <ControlSampleButton 
                    matrix={selectedMatrix} 
                    onAddControl={handleAddControl} 
                  />
                </div>
              </div>

              {fields.length === 0 ? (
                <div className="text-center py-8 border rounded-lg border-dashed">
                  <p className="text-muted-foreground text-sm mb-2">
                    No samples added yet
                  </p>
                  <p className="text-xs text-muted-foreground">
                    Use "Generate Series" to quickly add samples with sequential Field IDs, or "Add QC Sample" for control samples
                  </p>
                </div>
              ) : (
                <div className="space-y-3 max-h-80 overflow-y-auto">
                  {fields.map((field, index) => (
                    <div
                      key={field.id}
                      className={`p-3 border rounded-lg space-y-3 ${
                        field.sample_type === 'qc' ? 'bg-amber-50 border-amber-200 dark:bg-amber-950/20 dark:border-amber-800' : 'bg-muted/30'
                      }`}
                    >
                      {/* Row 1: Core sample info */}
                      <div className="grid grid-cols-7 gap-2">
                        {/* Lab ID (Auto-generated, read-only) */}
                        <FormField
                          control={form.control}
                          name={`samples.${index}.lab_id`}
                          render={() => {
                            const labIdDisplay = (plannedIds[index] ?? []).map(id => id.sample_id).join(', ');
                            return (
                              <FormItem className="col-span-1">
                                <FormLabel className="text-xs">Lab ID</FormLabel>
                                <FormControl>
                                  <Input 
                                    value={labIdDisplay}
                                    title={labIdDisplay}
                                    readOnly 
                                    className="bg-muted text-muted-foreground"
                                  />
                                </FormControl>
                              </FormItem>
                            );
                          }}
                        />

                        {/* Field ID (Client's ID) */}
                        <FormField
                          control={form.control}
                          name={`samples.${index}.field_id`}
                          render={({ field: formField }) => (
                            <FormItem className="col-span-1">
                              <FormLabel className="text-xs">
                                Field ID *
                                {fields[index]?.sample_type === 'qc' && (
                                  <span className="ml-1 text-amber-600">(QC)</span>
                                )}
                              </FormLabel>
                              <FormControl>
                                <Input placeholder="e.g., SW-001" {...formField} />
                              </FormControl>
                              <FormMessage />
                            </FormItem>
                          )}
                        />

                        <FormField
                          control={form.control}
                          name={`samples.${index}.matrix`}
                          render={({ field }) => (
                            <FormItem className="col-span-1">
                              <FormLabel className="text-xs">Matrix *</FormLabel>
                              <Select onValueChange={(val) => {
                                field.onChange(val);
                                // Clear selections when matrix changes
                                form.setValue(`samples.${index}.depths`, []);
                                form.setValue(`samples.${index}.custom_depth`, '');
                                form.setValue(`samples.${index}.preservation_types`, []);
                                form.setValue(`samples.${index}.container_types`, []);
                                form.setValue(`samples.${index}.container_conditions`, {});
                              }} value={field.value}>
                                <FormControl>
                                  <SelectTrigger aria-label={`Sample ${index + 1} matrix`}>
                                    <SelectValue />
                                  </SelectTrigger>
                                </FormControl>
                                <SelectContent>
                                  {matrices.map((m) => (
                                    <SelectItem key={m.value} value={m.value}>
                                      {m.label}
                                    </SelectItem>
                                  ))}
                                </SelectContent>
                              </Select>
                            </FormItem>
                          )}
                        />

                        <FormField
                          control={form.control}
                          name={`samples.${index}.location`}
                          render={({ field }) => (
                            <FormItem className="col-span-1">
                              <FormLabel className="text-xs">Location</FormLabel>
                              <FormControl>
                                <Input placeholder="e.g., Station 1" {...field} />
                              </FormControl>
                            </FormItem>
                          )}
                        />

                        <FormField
                          control={form.control}
                          name={`samples.${index}.collection_date`}
                          render={({ field }) => (
                            <FormItem className="col-span-1">
                              <FormLabel className="text-xs">Date *</FormLabel>
                              <FormControl>
                                <Input type="date" {...field} />
                              </FormControl>
                              <FormMessage />
                            </FormItem>
                          )}
                        />

                        <div className="col-span-2 flex items-start gap-4 flex-wrap">
                          <FormField
                            control={form.control}
                            name={`samples.${index}.depths`}
                            render={({ field }) => {
                              const rowMatrix = form.watch(`samples.${index}.matrix`);
                              const depthOptions = matrixDepths?.[rowMatrix] || [];
                              
                              if (depthOptions.length === 0) return <></>;

                              return (
                                <FormItem>
                                  <FormLabel className="text-xs">Depths</FormLabel>
                                  <div className="flex flex-wrap gap-2 pt-1">
                                    {depthOptions.map((depth) => {
                                      const isChecked = field.value?.includes(depth) || false;
                                      return (
                                        <div key={depth} className="flex items-center space-x-1">
                                          <Checkbox
                                            id={`depth-${index}-${depth}`}
                                            checked={isChecked}
                                            onCheckedChange={(checked) => {
                                              const current = field.value || [];
                                              if (checked) {
                                                field.onChange([...current, depth]);
                                              } else {
                                                field.onChange(current.filter((v: string) => v !== depth));
                                              }
                                            }}
                                          />
                                          <Label
                                            htmlFor={`depth-${index}-${depth}`}
                                            className="text-xs cursor-pointer"
                                          >
                                            {depth}
                                          </Label>
                                        </div>
                                      );
                                    })}
                                  </div>
                                </FormItem>
                              );
                            }}
                          />

                          <FormField
                            control={form.control}
                            name={`samples.${index}.custom_depth`}
                            render={({ field }) => (
                              <FormItem className="flex-1">
                                <FormLabel className="text-xs">Custom Depth</FormLabel>
                                <FormControl>
                                  <Input placeholder="e.g., 0-10cm" {...field} value={field.value || ''} />
                                </FormControl>
                              </FormItem>
                            )}
                          />
                        </div>

                        <div className="col-span-7 flex justify-end gap-1 mb-2">
                          {index > 0 && (
                            <TooltipProvider>
                              <Tooltip>
                                <TooltipTrigger asChild>
                                  <Button
                                    type="button"
                                    variant="ghost"
                                    size="icon"
                                    onClick={() => copyFromPrevious(index)}
                                    className="text-muted-foreground hover:text-foreground"
                                  >
                                    <Copy className="w-4 h-4" />
                                  </Button>
                                </TooltipTrigger>
                                <TooltipContent>
                                  <p>Copy from previous sample</p>
                                </TooltipContent>
                              </Tooltip>
                            </TooltipProvider>
                          )}
                          <Button
                            type="button"
                            variant="ghost"
                            size="icon"
                            onClick={() => remove(index)}
                            className="text-destructive hover:text-destructive"
                          >
                            <Trash2 className="w-4 h-4" />
                          </Button>
                        </div>
                      </div>

                      {/* Row 2: Preservation & Containers */}
                      <div className="grid grid-cols-2 gap-3 pt-2 border-t border-border/50">
                        <FormField
                          control={form.control}
                          name={`samples.${index}.preservation_types`}
                          render={({ field }) => (
                            <FormItem>
                              <FormLabel className="text-xs">Preservation / handling</FormLabel>
                              {!environmentalMatrices.some(m=>m.value===form.watch(`samples.${index}.matrix`)) ? <Input value={field.value?.[0] ?? ''} onChange={e=>field.onChange(e.target.value ? [e.target.value] : [])} placeholder="Actual handling per laboratory SOP" /> : <div className="flex flex-wrap gap-2 pt-1">
                                {preservationTypes.map((preservation) => {
                                  const isChecked = field.value?.includes(preservation.value) || false;
                                  return (
                                    <div key={preservation.value} className="flex items-center space-x-1">
                                      <Checkbox
                                        id={`preservation-${index}-${preservation.value}`}
                                        checked={isChecked}
                                        onCheckedChange={(checked) => {
                                          const current = field.value || [];
                                          if (checked) {
                                            field.onChange([...current, preservation.value]);
                                          } else {
                                            field.onChange(current.filter((v: string) => v !== preservation.value));
                                          }
                                        }}
                                      />
                                      <Label
                                        htmlFor={`preservation-${index}-${preservation.value}`}
                                        className="text-xs cursor-pointer"
                                      >
                                        {preservation.label}
                                      </Label>
                                    </div>
                                  );
                                })}
                              </div>}
                            </FormItem>
                          )}
                        />

                        <FormField
                          control={form.control}
                          name={`samples.${index}.container_types`}
                          render={({ field }) => (
                            <FormItem>
                              <FormLabel className="text-xs">Container Types</FormLabel>
                              {!environmentalMatrices.some(m=>m.value===form.watch(`samples.${index}.matrix`)) ? <Input value={field.value?.[0] ?? ''} onChange={e=>field.onChange(e.target.value ? [e.target.value] : [])} placeholder="Actual container or specimen packaging" /> : <div className="flex flex-wrap gap-2 pt-1">
                                {containerTypes.map((container) => {
                                  const isChecked = field.value?.includes(container.value) || false;
                                  return (
                                    <div key={container.value} className="flex items-center space-x-1">
                                      <Checkbox
                                        id={`container-${index}-${container.value}`}
                                        checked={isChecked}
                                        onCheckedChange={(checked) => {
                                          const current = field.value || [];
                                          if (checked) {
                                            field.onChange([...current, container.value]);
                                          } else {
                                            field.onChange(current.filter((v: string) => v !== container.value));
                                          }
                                        }}
                                      />
                                      <Label
                                        htmlFor={`container-${index}-${container.value}`}
                                        className="text-xs cursor-pointer"
                                      >
                                        {container.label}
                                      </Label>
                                    </div>
                                  );
                                })}
                              </div>}
                            </FormItem>
                          )}
                        />
                      </div>

                      {/* Row 3: Per-Container Condition & Container Count */}
                      <div className="grid grid-cols-1 gap-3 pt-2 border-t border-border/50">
                        {/* Per-container condition */}
                        {(() => {
                          const selectedContainers = form.watch(`samples.${index}.container_types`) || [];
                          const conditions = form.watch(`samples.${index}.container_conditions`) || {};
                          
                          if (selectedContainers.length === 0) return (
                            <p className="text-xs text-muted-foreground italic">Select container types above to set conditions per container.</p>
                          );
                          
                          return (
                            <div className="space-y-2">
                              <Label className="text-xs font-medium">Container Conditions</Label>
                              <div className="grid grid-cols-2 md:grid-cols-3 gap-2">
                                {selectedContainers.map((ct: string) => {
                                  const containerLabel = containerTypes.find(c => c.value === ct)?.label || ct;
                                  const currentCondition = conditions[ct] || 'intact';
                                  return (
                                    <div key={ct} className="flex items-center gap-2 rounded-md border border-border/60 px-2 py-1.5 bg-background">
                                      <span className="text-xs font-medium min-w-[50px]">{containerLabel}</span>
                                      <Select
                                        value={currentCondition}
                                        onValueChange={(val) => {
                                          const updated = { ...conditions, [ct]: val };
                                          form.setValue(`samples.${index}.container_conditions`, updated);
                                        }}
                                      >
                                        <SelectTrigger className="h-7 text-xs flex-1">
                                          <SelectValue />
                                        </SelectTrigger>
                                        <SelectContent>
                                          {sampleConditions.map((c) => (
                                            <SelectItem key={c.value} value={c.value}>
                                              {c.label}
                                            </SelectItem>
                                          ))}
                                        </SelectContent>
                                      </Select>
                                    </div>
                                  );
                                })}
                              </div>
                            </div>
                          );
                        })()}

                        <FormField
                          control={form.control}
                          name={`samples.${index}.container_count`}
                          render={({ field }) => (
                            <FormItem className="max-w-[150px]">
                              <FormLabel className="text-xs"># Containers</FormLabel>
                              <FormControl>
                                <Input 
                                  type="number" 
                                  min={1}
                                  placeholder="1"
                                  {...field}
                                  value={field.value || 1}
                                  onChange={(e) => field.onChange(parseInt(e.target.value) || 1)}
                                />
                              </FormControl>
                            </FormItem>
                          )}
                        />
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>

            {configsVerified && registry.ready && <ApplyTestPackage matrices={[...selectedMatrices]} configs={availableConfigs} selected={selectedParams} onApply={ids=>form.setValue('selected_parameters',ids,{shouldValidate:true,shouldDirty:true})} />}
            {/* Parameter Selection */}
            <div className="space-y-4">
              <div className="flex items-center gap-2">
                <Package className="w-4 h-4" />
                <Label className="text-base font-semibold">
                  Assign Parameters ({selectedParams.length} selected)
                </Label>
              </div>

              {configsQuery.isError ? (
                <div role="alert" className="border rounded-lg p-3 text-sm text-destructive space-y-2"><p>Unable to load laboratory test configurations. Your sample details have not been lost.</p><Button type="button" variant="outline" onClick={() => configsQuery.refetch()}>Retry loading tests</Button></div>
              ) : !configsVerified ? (
                <p role="status" className="text-sm text-muted-foreground">Loading laboratory test configurations…</p>
              ) : selectedMatrices.size === 0 ? (
                <p className="text-sm text-muted-foreground">Add a sample first to see available parameters for its matrix.</p>
              ) : null}
              {configsVerified && missingMatrices.length > 0 && (
                <div role="alert" className="border rounded-lg p-3 text-sm space-y-2">
                  <p className="font-medium">No complete test configurations for {missingMatrices.map(m => matrixLabels[m] ?? m).join(', ')}.</p>
                  <p className="text-muted-foreground">An administrator can install a starter pack and configure the missing matrices in the Parameter Library. Reference profiles require approved methods and reporting limits before assignment. Open it in a new tab to keep these samples.</p>
                  <div className="flex flex-wrap gap-2"><Button asChild type="button" variant="outline"><Link to={missingMatrices.length === 1 ? `/config/parameters?matrix=${missingMatrices[0]}` : "/config/parameters"} target="_blank" rel="noopener">Open Parameter Library</Link></Button><Button type="button" variant="outline" onClick={() => configsQuery.refetch()}>Refresh tests</Button></div>
                </div>
              )}
              {configsVerified && Object.keys(groupedConfigs).length > 0 && (
                <div className="grid grid-cols-2 gap-4 max-h-64 overflow-y-auto border rounded-lg p-4">
                  {Object.entries(groupedConfigs).map(([group, configs]) => {
                    const groupIds = configs.map(c => c.id);
                    const allSelected = groupIds.every(id => selectedParams.includes(id));
                    const someSelected = groupIds.some(id => selectedParams.includes(id)) && !allSelected;

                    return (
                      <div key={group} className="space-y-2">
                        <div className="flex items-center space-x-2">
                          <Checkbox
                            id={`group-${group}`}
                            checked={allSelected}
                            ref={(ref) => {
                              if (ref) {
                                (ref as HTMLButtonElement).dataset.state = someSelected ? 'indeterminate' : allSelected ? 'checked' : 'unchecked';
                              }
                            }}
                            onCheckedChange={() => toggleGroup(configs)}
                          />
                          <Label
                            htmlFor={`group-${group}`}
                            className="text-sm font-medium cursor-pointer"
                          >
                            {group}
                          </Label>
                        </div>
                        <div className="ml-6 space-y-1">
                          {configs.map((config) => (
                            <div key={config.id} className="flex items-center space-x-2">
                              <Checkbox
                                id={config.id}
                                checked={selectedParams.includes(config.id)}
                                onCheckedChange={() => toggleParameter(config.id)}
                              />
                              <Label
                                htmlFor={config.id}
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
              )}
              {parameterConfigs && staleParams.length > 0 && (
                <div role="alert" className="space-y-2 text-sm text-destructive">
                  <p>Some selected tests no longer match the sample matrices.</p>
                  <Button type="button" variant="outline" onClick={() => form.setValue('selected_parameters', selectedParams.filter(id => !staleParams.includes(id)))}>Remove unavailable selections</Button>
                </div>
              )}
              <FormField
                control={form.control}
                name="selected_parameters"
                render={() => <FormMessage />}
              />
            </div>

            <DialogFooter>
              <Button type="button" variant="outline" disabled={registerSamples.isPending} onClick={() => { if (!busy.current) setOpen(false); }}>
                Cancel
              </Button>
              <Button
                type="submit"
                disabled={!current || !registry.ready || registerSamples.isPending || !sampleCount.isSuccess || sampleCount.isFetching || !configsVerified || missingMatrices.length > 0 || selectedParams.length === 0 || staleParams.length > 0}
              >
                {(registerSamples.isPending) && (
                  <Loader2 className="w-4 h-4 mr-2 animate-spin" />
                )}
                Register {fields.length} Sample(s)
              </Button>
            </DialogFooter>
          </form>
        </Form>}
      </DialogContent>
    </Dialog>
  );
}
