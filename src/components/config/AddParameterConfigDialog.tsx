import { providerErrorMessage } from '@/lib/errorMessage';
import { useEffect } from 'react';
import { Link } from 'react-router-dom';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import { entryUnitExponent, isSpikeConcentrationUnit } from '../../../supabase/functions/_shared/entryUnits';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import {
  Form,
  FormControl,
  FormField,
  FormItem,
  FormLabel,
  FormMessage,
  FormDescription,
} from '@/components/ui/form';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { useParameters } from '@/hooks/useParameters';
import { useMethods } from '@/hooks/useMethods';
import { useCreateParameterConfig, useUpdateParameterConfig, ParameterConfigWithRelations } from '@/hooks/useParameterConfigs';
import { validateParameterConfig } from '@/lib/parameterConfigValidation';
import { toast } from 'sonner';
import { Loader2 } from 'lucide-react';
import { ChemicalFormula } from '@/components/ui/chemical-formula';
import { matrixCodePattern, type MatrixType } from '@/constants/matrices';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import type { StarterProfile } from '@/constants/matrixCatalogue';

const qcLimitFields = [
  ['qc_field_blank_max','Field blank maximum'],
  ['qc_trip_blank_max','Trip blank maximum'],
  ['qc_equipment_blank_max','Equipment blank maximum'],
  ['qc_duplicate_max_rpd','Duplicate maximum RPD (%)'],
  ['qc_spike_min_recovery','Spike minimum recovery (%)'],
  ['qc_spike_max_recovery','Spike maximum recovery (%)'],
] as const;
const optionalQcLimit = (maximum:number) => z.string().refine(raw => {
  if (raw === '') return true;
  return /^(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(raw)
    && Number.isFinite(Number(raw)) && Number(raw) >= 0 && Number(raw) <= maximum
    && !(Number(raw) === 0 && /[1-9]/.test(raw.split(/[eE]/)[0]));
}, 'Enter a non-negative numerical maximum within the supported range, or leave blank.');

const configSchema = z.object({
  parameter_id: z.string().uuid('Please select a parameter'),
  method_id: z.string().uuid('Please select a method'),
  matrix: z.string().regex(matrixCodePattern),
  canonical_unit: z.string(),
  allowed_units: z.string().max(2500),
  mdl: z.string(),
  loq: z.string(),
  min_value: z.string(),
  max_value: z.string(),
  decimal_places: z.string(),
  significant_figures: z.string().refine(value => value === '' || /^(?:[1-9]|1[0-5])$/.test(value), 'Enter 1–15 significant figures, or leave blank for decimal places.'),
  qc_field_blank_max: optionalQcLimit(999999.999999),
  qc_trip_blank_max: optionalQcLimit(999999.999999),
  qc_equipment_blank_max: optionalQcLimit(999999.999999),
  qc_duplicate_max_rpd: optionalQcLimit(200),
  qc_spike_min_recovery: optionalQcLimit(1000000),
  qc_spike_max_recovery: optionalQcLimit(1000000),
  qc_limit_reference: z.string().trim().max(500),
  qc_block_on_failure: z.boolean(),
  report_below_mdl_as: z.enum(['<MDL', 'ND', 'value']),
  report_below_loq_as: z.enum(['<LOQ','qualified_value']),
  loq_reporting_reference: z.string().trim().max(500),
}).superRefine((data, ctx) => {
  const documentedEstimate=data.report_below_loq_as==='qualified_value';
  if(documentedEstimate!==!!data.loq_reporting_reference || (documentedEstimate&&Number(data.loq)<=Number(data.mdl))){
    ctx.addIssue({code:z.ZodIssueCode.custom,path:['loq_reporting_reference'],message:'A qualified estimate requires a documented approved method/SOP and LOQ greater than MDL; otherwise use <LOQ with no reference.'});
  }
  const hasQcLimits = qcLimitFields.some(([key]) => data[key] !== '');
  if (data.qc_block_on_failure && !hasQcLimits) {
    ctx.addIssue({code:z.ZodIssueCode.custom,path:['qc_block_on_failure'],message:'Configure an approved QC limit before enabling blocking.'});
  }
  if (hasQcLimits !== !!data.qc_limit_reference) {
    ctx.addIssue({code:z.ZodIssueCode.custom,path:['qc_limit_reference'],message:'Supply the approved method/SOP reference when configuring QC limits; otherwise leave it blank.'});
  }
  if ((data.qc_spike_min_recovery === '') !== (data.qc_spike_max_recovery === '') || (data.qc_spike_min_recovery !== '' && Number(data.qc_spike_min_recovery) > Number(data.qc_spike_max_recovery))) {
    ctx.addIssue({code:z.ZodIssueCode.custom,path:['qc_spike_max_recovery'],message:'Enter both approved recovery limits, with maximum at least the minimum, or leave both blank.'});
  }
  if (data.qc_block_on_failure && data.qc_spike_min_recovery !== '' && !isSpikeConcentrationUnit(data.canonical_unit.trim())) {
    ctx.addIssue({code:z.ZodIssueCode.custom,path:['qc_block_on_failure'],message:'Blocking spike recovery requires an explicit mass concentration or mass fraction, such as mg/L or mg/kg. Use the approved reporting basis; ambiguous units such as ppm are not supported.'});
  }
  const units=Array.from(new Set(data.allowed_units.split('\n').map(u=>u.trim()).filter(Boolean)));
  if(units.length>20||units.some(u=>u.length>120||entryUnitExponent(u,data.canonical_unit.trim())===null)){
    ctx.addIssue({code:z.ZodIssueCode.custom,path:['allowed_units'],message:'Use only approved SI-prefix alternatives with the exact same denominator and reporting basis. Remove unsupported units.'});
  }
  const result = validateParameterConfig(data);
  if ('errors' in result) for (const [field, message] of Object.entries(result.errors)) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, path: [field], message });
  }
});

type ConfigFormData = z.infer<typeof configSchema>;

interface AddParameterConfigDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  preselectedParameterId?: string;
  preselectedMatrix?: MatrixType;
  configuration?: ParameterConfigWithRelations | null;
  starter?: StarterProfile;
}

export function AddParameterConfigDialog({ 
  open, 
  onOpenChange,
  preselectedParameterId,
  preselectedMatrix,
  configuration,
  starter,
}: AddParameterConfigDialogProps) {
  const registry=useMatrixRegistry();
  const {matrices,defaultMatrix}=registry;
  const initialMatrix=preselectedMatrix && matrices.some(m=>m.value===preselectedMatrix) ? preselectedMatrix : defaultMatrix;
  const { data: parameters = [] } = useParameters();
  const { data: methods = [] } = useMethods();
  const starterMethod = methods.find(m => m.code === starter?.methodCode && !m.description?.startsWith('Setup reference only.'));
  const suggestedMethodId = starterMethod?.id ?? '';
  const suggestedUnit = starter?.unit ?? '';
  const createConfig = useCreateParameterConfig();
  const updateConfig = useUpdateParameterConfig();
  
  const form = useForm<ConfigFormData>({
    resolver: zodResolver(configSchema),
    defaultValues: {
      parameter_id: '', method_id: '', matrix: defaultMatrix, canonical_unit: '', allowed_units: '',
      mdl: '', loq: '', min_value: '', max_value: '', decimal_places: '2', significant_figures: '', qc_field_blank_max: '', qc_trip_blank_max: '', qc_equipment_blank_max: '', qc_duplicate_max_rpd: '', qc_spike_min_recovery: '', qc_spike_max_recovery: '', qc_limit_reference: '', qc_block_on_failure: false, report_below_mdl_as: '<MDL',report_below_loq_as:'<LOQ',loq_reporting_reference:'',
    },
  });
  const { reset } = form;
  const parameterChosen = !!form.watch('parameter_id');
  useEffect(() => {
    if (!open) return;
    reset({
      parameter_id: configuration?.parameter_id ?? preselectedParameterId ?? '',
      method_id: configuration?.method_id ?? suggestedMethodId,
      matrix: configuration?.matrix ?? initialMatrix,
      canonical_unit: configuration?.canonical_unit ?? suggestedUnit,
      allowed_units: (configuration?.allowed_units??[]).filter(u=>u!==configuration?.canonical_unit).join('\n'),
      mdl: configuration ? String(configuration.mdl) : starter?.resultType === 'presence_absence' ? '0' : '',
      loq: configuration ? String(configuration.loq) : starter?.resultType === 'presence_absence' ? '0' : '',
      min_value: configuration?.min_value == null ? '' : String(configuration.min_value),
      max_value: configuration?.max_value == null ? '' : String(configuration.max_value),
      decimal_places: String(configuration?.decimal_places ?? (starter?.resultType === 'presence_absence' ? 0 : 2)),
      significant_figures: configuration?.significant_figures == null ? '' : String(configuration.significant_figures),
      qc_field_blank_max: configuration?.qc_field_blank_max == null ? '' : String(configuration.qc_field_blank_max),
      qc_trip_blank_max: configuration?.qc_trip_blank_max == null ? '' : String(configuration.qc_trip_blank_max),
      qc_equipment_blank_max: configuration?.qc_equipment_blank_max == null ? '' : String(configuration.qc_equipment_blank_max),
      qc_duplicate_max_rpd: configuration?.qc_duplicate_max_rpd == null ? '' : String(configuration.qc_duplicate_max_rpd),
      qc_spike_min_recovery: configuration?.qc_spike_min_recovery == null ? '' : String(configuration.qc_spike_min_recovery),
      qc_spike_max_recovery: configuration?.qc_spike_max_recovery == null ? '' : String(configuration.qc_spike_max_recovery),
      qc_limit_reference: configuration?.qc_limit_reference ?? '',
      qc_block_on_failure: configuration?.qc_block_on_failure ?? false,
      report_below_mdl_as: configuration?.report_below_mdl_as === 'ND' ? 'ND' : configuration?.report_below_mdl_as === 'value' ? 'value' : '<MDL',
      report_below_loq_as:configuration?.report_below_loq_as==='qualified_value'?'qualified_value':'<LOQ',
      loq_reporting_reference:configuration?.loq_reporting_reference??'',
    });
  }, [open, configuration, preselectedParameterId, initialMatrix, suggestedMethodId, suggestedUnit, starter?.resultType, reset]);

  const onSubmit = async (data: ConfigFormData) => {
    const parsed = validateParameterConfig(data);
    if (!parsed.ok) return;
    try {
      if (!registry.ready || (!configuration && !matrices.some(m=>m.value===data.matrix))) {toast.error('Verify the registered matrix before saving.'); return;}
      if (!configuration && (!parameters.some(p => p.id === data.parameter_id) || !methods.some(m => m.id === data.method_id && !m.description?.startsWith('Setup reference only.')) || data.matrix === 'water')) {
        toast.error('Choose an available parameter, method and specific matrix.');
        return;
      }
      const allowedUnits=Array.from(new Set(data.allowed_units.split('\n').map(u=>u.trim()).filter(u=>u&&u!==parsed.values.canonical_unit)));
      const values = { ...parsed.values, allowed_units:allowedUnits.length?allowedUnits:null, significant_figures: data.significant_figures === '' ? null : Number(data.significant_figures), report_below_mdl_as: data.report_below_mdl_as,
        report_below_loq_as:data.report_below_loq_as,loq_reporting_reference:data.loq_reporting_reference||null,
        qc_field_blank_max: data.qc_field_blank_max === '' ? null : Number(data.qc_field_blank_max),
        qc_trip_blank_max: data.qc_trip_blank_max === '' ? null : Number(data.qc_trip_blank_max),
        qc_equipment_blank_max: data.qc_equipment_blank_max === '' ? null : Number(data.qc_equipment_blank_max),
        qc_duplicate_max_rpd: data.qc_duplicate_max_rpd === '' ? null : Number(data.qc_duplicate_max_rpd),
        qc_spike_min_recovery: data.qc_spike_min_recovery === '' ? null : Number(data.qc_spike_min_recovery),
        qc_spike_max_recovery: data.qc_spike_max_recovery === '' ? null : Number(data.qc_spike_max_recovery),
        qc_limit_reference: data.qc_limit_reference || null, qc_block_on_failure:data.qc_block_on_failure };
      if (configuration) {
        await updateConfig.mutateAsync({ id: configuration.id, ...values });
      } else {
        await createConfig.mutateAsync({ parameter_id: data.parameter_id, method_id: data.method_id, matrix: data.matrix, ...values });
      }
      toast.success(configuration ? 'Configuration updated' : 'Configuration created');
      onOpenChange(false);
    } catch (error: unknown) {
      const code = typeof error === 'object' && error !== null && 'code' in error ? error.code : undefined;
      const message = code === '23514' ? 'Configuration is invalid or already assigned to results. Review the fields and use a controlled revision for assigned configurations.' : code === '23505' ? 'A configuration already exists for this parameter and matrix. Review the existing method before adding another.' : providerErrorMessage(error, 'Unable to save configuration. Check the fields, permissions and current assignments, then refresh before retrying.');
      toast.error(message);
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-2xl max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>{configuration ? 'Edit Parameter Configuration' : 'Add Parameter Configuration'}</DialogTitle>
          <DialogDescription>
            {configuration ? 'Only unassigned configurations can be edited. Assigned configurations require a controlled revision to preserve historical results.' : 'Enter your laboratory-approved method, reporting unit and limits. No detection limits are assumed; enter zero explicitly if applicable.'}
          </DialogDescription>
        </DialogHeader>
        
        {starter && <div className="rounded-md border bg-muted/40 p-3 text-sm space-y-1">
          <p className="font-medium">Starter reference: {starter.methodCode} · {starter.unit}</p>
          <p className="text-muted-foreground">{starter.basis}</p>
          {!starterMethod && <p className="text-muted-foreground">Select a validated laboratory method or add one in the Methods Library. Setup-only references cannot be used as active tests.</p>}
        </div>}
        <Form {...form}>
          <form onSubmit={form.handleSubmit(onSubmit)} className="space-y-4">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <FormField
                control={form.control}
                name="parameter_id"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Parameter</FormLabel>
                    <Select disabled={!!configuration || !!starter} onValueChange={field.onChange} value={field.value}>
                      <FormControl>
                        <SelectTrigger>
                          <SelectValue placeholder="Select parameter" />
                        </SelectTrigger>
                      </FormControl>
                      <SelectContent>
                        {parameters.length === 0 ? (
                          <div className="py-6 text-center text-sm text-muted-foreground">
                            No parameters yet. Add parameters first.
                          </div>
                        ) : (
                          parameters.map((param) => (
                            <SelectItem key={param.id} value={param.id}>
                              {param.name} (<ChemicalFormula formula={param.abbreviation} />)
                            </SelectItem>
                          ))
                        )}
                      </SelectContent>
                    </Select>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="method_id"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Method</FormLabel>
                    {!configuration && <Link to="/config/methods" onClick={() => onOpenChange(false)} className="text-xs text-primary underline">Manage methods</Link>}
                    <Select disabled={!!configuration} onValueChange={field.onChange} value={field.value}>
                      <FormControl>
                        <SelectTrigger>
                          <SelectValue placeholder="Select method" />
                        </SelectTrigger>
                      </FormControl>
                      <SelectContent>
                        {methods.length === 0 ? (
                          <div className="py-6 text-center text-sm text-muted-foreground">
                            No methods yet. Add methods first.
                          </div>
                        ) : (
                          methods.map((method) => (
                            <SelectItem key={method.id} value={method.id}>
                              {method.code} - {method.name}
                            </SelectItem>
                          ))
                        )}
                      </SelectContent>
                    </Select>
                    <FormMessage />
                  </FormItem>
                )}
              />
            </div>

            {!parameterChosen && <p role="status" className="text-sm text-muted-foreground">Select a parameter before entering its reporting unit and limits. No detection limits are assumed; the decimal-place suggestion is editable.</p>}
            {parameterChosen && <>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <FormField
                control={form.control}
                name="matrix"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Matrix</FormLabel>
                    <Select disabled={!!configuration || !!starter} onValueChange={field.onChange} value={field.value}>
                      <FormControl>
                        <SelectTrigger>
                          <SelectValue placeholder="Select matrix" />
                        </SelectTrigger>
                      </FormControl>
                      <SelectContent>
                        {configuration?.matrix === 'water' && <SelectItem value="water">Water (legacy; unspecified)</SelectItem>}
                        {matrices.map((m) => (
                          <SelectItem key={m.value} value={m.value}>{m.label}</SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="canonical_unit"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Canonical reporting unit</FormLabel>
                    <FormControl>
                      <Input placeholder="e.g., mg/L" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
            </div>

            <FormField control={form.control} name="allowed_units" render={({field}) => <FormItem>
              <FormLabel>Approved alternative entry units (optional)</FormLabel>
              <FormControl><Textarea rows={2} placeholder={'ug/L\n'} {...field}/></FormControl>
              <FormDescription>One per line, same denominator and explicit reporting basis as the canonical unit. SI-prefix conversions only; no ppm, density, moisture or species assumptions. Numeric values are converted before checking limits; enter ND and bounds in the canonical unit.</FormDescription>
              <FormMessage/>
            </FormItem>}/>
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
              <FormField
                control={form.control}
                name="mdl"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>MDL</FormLabel>
                    <FormControl>
                      <Input type="number" step="any" {...field} />
                    </FormControl>
                    <FormDescription className="text-xs">
                      Method Detection Limit
                    </FormDescription>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="loq"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>LOQ</FormLabel>
                    <FormControl>
                      <Input type="number" step="any" {...field} />
                    </FormControl>
                    <FormDescription className="text-xs">
                      Limit of Quantification
                    </FormDescription>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="decimal_places"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Decimal Places</FormLabel>
                    <FormControl>
                      <Input type="number" min="0" max="10" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
            </div>

            <FormField
              control={form.control}
              name="significant_figures"
              render={({field}) => <FormItem>
                <FormLabel>Significant Figures (Optional)</FormLabel>
                <FormControl><Input type="number" min="1" max="15" step="1" placeholder="Use decimal places" {...field}/></FormControl>
                <FormDescription>Leave blank to use decimal places. A configured significant-figure count takes precedence for reporting; saved measurements and limits remain unchanged.</FormDescription>
                <FormMessage/>
              </FormItem>}
            />
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
              <FormField
                control={form.control}
                name="min_value"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Min Value (Optional)</FormLabel>
                    <FormControl>
                      <Input type="number" step="any" {...field} />
                    </FormControl>
                    <FormDescription className="text-xs">
                      e.g., 0 for pH
                    </FormDescription>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="max_value"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Max Value (Optional)</FormLabel>
                    <FormControl>
                      <Input type="number" step="any" {...field} />
                    </FormControl>
                    <FormDescription className="text-xs">
                      e.g., 14 for pH
                    </FormDescription>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="report_below_mdl_as"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Below MDL Display</FormLabel>
                    <Select onValueChange={field.onChange} value={field.value}>
                      <FormControl>
                        <SelectTrigger>
                          <SelectValue />
                        </SelectTrigger>
                      </FormControl>
                      <SelectContent>
                        <SelectItem value="<MDL">&lt;MDL</SelectItem>
                        <SelectItem value="ND">ND (Not Detected)</SelectItem>
                        <SelectItem value="value">Show Value</SelectItem>
                      </SelectContent>
                    </Select>
                    <FormMessage />
                  </FormItem>
                )}
              />
            </div>

            <fieldset className="space-y-3 rounded-md border p-3">
              <legend className="px-1 text-sm font-medium">Below-LOQ reporting</legend>
              <FormField control={form.control} name="report_below_loq_as" render={({field})=><FormItem>
                <FormLabel>Results at or above MDL but below LOQ</FormLabel>
                <Select value={field.value} onValueChange={value=>{field.onChange(value);if(value==='<LOQ')form.setValue('loq_reporting_reference','',{shouldValidate:true});}}>
                  <FormControl><SelectTrigger><SelectValue/></SelectTrigger></FormControl>
                  <SelectContent><SelectItem value="<LOQ">&lt;LOQ (default)</SelectItem><SelectItem value="qualified_value">Qualified measured estimate</SelectItem></SelectContent>
                </Select>
                <FormDescription>Use a qualified estimate only when the approved method permits it. Original measurements and limits are always retained.</FormDescription><FormMessage/>
              </FormItem>}/>
              <FormField control={form.control} name="loq_reporting_reference" render={({field})=><FormItem>
                <FormLabel>Approved method / SOP reference for qualified estimates</FormLabel>
                <FormControl><Input maxLength={500} disabled={form.watch('report_below_loq_as')!=='qualified_value'} {...field}/></FormControl><FormMessage/>
              </FormItem>}/>
            </fieldset>
            <fieldset className="space-y-3 rounded-md border p-3">
              <legend className="px-1 text-sm font-medium">QC acceptance limits (optional)</legend>
              <p className="text-xs text-muted-foreground">Enter only laboratory-approved limits. Blank limits use the canonical reporting unit; RPD and spike recovery are percentages. Empty fields are not assessed. By default these comparisons are advisory. The optional blocking policy applies only to the configured limits and registered QC evidence in the same project.</p>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                {qcLimitFields.map(([name,label]) => <FormField key={name} control={form.control} name={name}
                  render={({field}) => <FormItem><FormLabel>{label}</FormLabel><FormControl>
                    <Input type="number" min="0" step="any" placeholder="Not configured" {...field}/>
                  </FormControl><FormMessage/></FormItem>}/>)}
              </div>
              <FormField control={form.control} name="qc_limit_reference" render={({field}) => <FormItem>
                <FormLabel>Approved method / SOP reference</FormLabel><FormControl><Input maxLength={500} {...field}/></FormControl><FormMessage/>
              </FormItem>}/>
              <FormField control={form.control} name="qc_block_on_failure" render={({field}) => <FormItem>
                <div className="flex items-start gap-2"><FormControl><input type="checkbox" name={field.name} ref={field.ref} checked={field.value} onBlur={field.onBlur} onChange={e=>field.onChange(e.target.checked)}/></FormControl>
                  <FormLabel>Block associated batch approval on a confirmed QC failure</FormLabel></div>
                <FormDescription>QC specimens and paired native results may be approved to establish the comparison. Final release requires all registered, applicable configured QC comparisons to pass. No missing or censored evidence is treated as a pass.</FormDescription><FormMessage/>
              </FormItem>}/>
            </fieldset>
            </>}
            <div className="flex justify-end gap-2 pt-4">
              <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
                Cancel
              </Button>
              <Button type="submit" disabled={!parameterChosen || !registry.ready || createConfig.isPending || updateConfig.isPending}>
                {(createConfig.isPending || updateConfig.isPending) && <Loader2 className="w-4 h-4 mr-2 animate-spin" />}
                {configuration ? 'Save configuration' : 'Create configuration'}
              </Button>
            </div>
          </form>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
