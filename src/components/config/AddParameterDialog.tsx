import { providerErrorMessage } from '@/lib/errorMessage';
import { useEffect } from 'react';
import { useForm, useFieldArray } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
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
import { useCreateParameterWithMatrices } from '@/hooks/useStarterCatalogue';
import { useMethods } from '@/hooks/useMethods';
import { useDepartments } from '@/hooks/useDepartments';
import { matrixCodePattern, type MatrixType } from '@/constants/matrices';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import { validateParameterConfig } from '@/lib/parameterConfigValidation';
import { Link } from 'react-router-dom';
import { toast } from 'sonner';
import { Loader2, Plus, Trash2 } from 'lucide-react';
import { ChemicalFormula } from '@/components/ui/chemical-formula';

const matrixConfigSchema = z.object({
  matrix: z.string().regex(matrixCodePattern).refine(m=>m!=='water','Select a specific matrix'), method_id: z.string().uuid('Select a method'),
  canonical_unit: z.string(), mdl: z.string(), loq: z.string(), min_value: z.string(), max_value: z.string(),
  decimal_places: z.string(), report_below_mdl_as: z.enum(['<MDL', 'ND', 'value']),
}).superRefine((data, ctx) => {
  const parsed = validateParameterConfig(data);
  if (!parsed.ok) for (const [field, message] of Object.entries(parsed.errors)) {
    ctx.addIssue({ code: 'custom', path: [field], message });
  }
});

const parameterSchema = z.object({
  name: z.string().min(2, 'Name must be at least 2 characters').max(100),
  abbreviation: z.string().min(1, 'Abbreviation is required').max(20),
  department_id: z.string().uuid('Select an active department'),
  analyte_group: z.string().min(1, 'Analyte group is required').max(50),
  result_type: z.enum(['numeric', 'presence_absence', 'mpn', 'cfu', 'text']),
  cas_number: z.string().max(50).optional(),
  configs: z.array(matrixConfigSchema).min(1).max(100),
}).superRefine(({configs}, ctx) => {
  const seen = new Set<string>();
  configs.forEach((config, i) => {
    if (seen.has(config.matrix)) ctx.addIssue({ code: 'custom', path: ['configs', i, 'matrix'], message: 'Choose a different matrix.' });
    seen.add(config.matrix);
  });
});

type ParameterFormData = z.infer<typeof parameterSchema>;
const blankConfig = (matrix: MatrixType): ParameterFormData['configs'][number] => ({
  matrix, method_id: '', canonical_unit: '', mdl: '', loq: '', min_value: '', max_value: '', decimal_places: '2', report_below_mdl_as: '<MDL',
});

interface AddParameterDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  preselectedMatrix?: MatrixType;
}

export function AddParameterDialog({ open, onOpenChange, preselectedMatrix }: AddParameterDialogProps) {
  const createParameter = useCreateParameterWithMatrices();
  const methods = useMethods();
  const departments = useDepartments();
  const registry=useMatrixRegistry();
  const {matrices,defaultMatrix}=registry;
  const initialMatrix=preselectedMatrix && matrices.some(m=>m.value===preselectedMatrix) ? preselectedMatrix : defaultMatrix;
  
  const form = useForm<ParameterFormData>({
    resolver: zodResolver(parameterSchema),
    defaultValues: {
      name: '',
      abbreviation: '',
      department_id: '',
      analyte_group: '',
      result_type: 'numeric',
      cas_number: '',
      configs: [blankConfig(initialMatrix)],
    },
  });

  const { fields, append, remove } = useFieldArray({ control: form.control, name: 'configs' });
  const { reset } = form;
  useEffect(() => {
    if (open) reset({name:'', abbreviation:'', department_id:'', analyte_group:'', result_type:'numeric', cas_number:'', configs:[blankConfig(initialMatrix)]});
  }, [open, initialMatrix, reset]);
  const selectedMatrices = form.watch('configs').map(c => c.matrix);

  const onSubmit = async ({configs, ...parameter}: ParameterFormData) => {
    const department = departments.data?.find(d => d.id === parameter.department_id && d.is_active);
    if (!departments.isSuccess || departments.isFetching || !department) { toast.error('Choose an active laboratory department before saving.'); return; }
    const legacySection = department.slug === 'instrumentation' ? 'instrumentation' : department.slug === 'microbiology' ? 'microbiology' : 'wet_chemistry';
    if (!registry.ready || !configs.every(c=>matrices.some(m=>m.value===c.matrix))) {toast.error('Verify each registered matrix before saving.'); return;}
    if (!methods.isSuccess || methods.isFetching || !configs.every(c => methods.data.some(m => m.id === c.method_id && !m.description?.startsWith('Setup reference only.')))) {
      toast.error('Verify the laboratory methods before saving.');
      return;
    }
    const validated = configs.map(c => {
      const parsed = validateParameterConfig(c);
      return parsed.ok ? { ...parsed.values, matrix:c.matrix, method_id:c.method_id, report_below_mdl_as:c.report_below_mdl_as } : null;
    });
    if (validated.some(c => c === null)) return;
    try {
      await createParameter.mutateAsync({parameter:{...parameter, lab_section:legacySection, cas_number:parameter.cas_number || null}, configs:validated.filter(c => c !== null)});
      toast.success(`Parameter created with ${configs.length} matrix configuration(s)`);
      onOpenChange(false);
    } catch (error: unknown) {
      toast.error(providerErrorMessage(error, 'Unable to confirm parameter creation. Refresh the register before retrying.'));
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-3xl max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Add New Parameter</DialogTitle>
          <DialogDescription>
            Define an analytical parameter and configure the matrices it can be assigned to. Each matrix needs its own laboratory-approved method, unit and limits.
          </DialogDescription>
        </DialogHeader>
        
        <Form {...form}>
          <form onSubmit={form.handleSubmit(onSubmit)} className="space-y-4">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <FormField
                control={form.control}
                name="name"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Parameter Name</FormLabel>
                    <FormControl>
                      <Input placeholder="e.g., Total Nitrogen" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
              
              <FormField
                control={form.control}
                name="abbreviation"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Abbreviation</FormLabel>
                    <FormControl>
                      <Input placeholder="e.g., NH3, SO4, PO4^3-" {...field} />
                    </FormControl>
                    <FormDescription className="text-xs">
                      Preview: <ChemicalFormula formula={field.value || 'NH3'} className="font-medium" />
                    </FormDescription>
                    <FormMessage />
                  </FormItem>
                )}
              />
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <FormField
                control={form.control}
                name="department_id"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Department</FormLabel>
                    <FormControl>
                      <select className="flex h-10 w-full rounded-md border border-input bg-background px-3 text-sm" {...field} disabled={!departments.isSuccess || departments.isFetching}>
                        <option value="">Select department</option>
                        {departments.data?.filter(d => d.is_active).map(d => <option key={d.id} value={d.id}>{d.name}</option>)}
                      </select>
                    </FormControl>
                    {departments.isError && <FormDescription>Unable to load departments. <Button type="button" variant="link" onClick={() => departments.refetch()}>Retry</Button></FormDescription>}
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="analyte_group"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Analyte Group</FormLabel>
                    <FormControl>
                      <Input placeholder="e.g., Nutrients" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <FormField
                control={form.control}
                name="result_type"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Result Type</FormLabel>
                    <Select onValueChange={field.onChange} value={field.value}>
                      <FormControl>
                        <SelectTrigger>
                          <SelectValue placeholder="Select type" />
                        </SelectTrigger>
                      </FormControl>
                      <SelectContent>
                        <SelectItem value="numeric">Numeric</SelectItem>
                        <SelectItem value="presence_absence">Presence/Absence</SelectItem>
                        <SelectItem value="mpn">MPN</SelectItem>
                        <SelectItem value="cfu">CFU</SelectItem>
                        <SelectItem value="text">Text</SelectItem>
                      </SelectContent>
                    </Select>
                    <FormMessage />
                  </FormItem>
                )}
              />

              <FormField
                control={form.control}
                name="cas_number"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>CAS Number (Optional)</FormLabel>
                    <FormControl>
                      <Input placeholder="e.g., 7727-37-9" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
            </div>

            <section className="space-y-3 border-t pt-4" aria-label="Matrix configurations">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h3 className="font-semibold">Applicable matrices ({fields.length})</h3>
                <Button type="button" variant="outline" size="sm" disabled={fields.length >= matrices.length} onClick={() => {
                  const next = matrices.find(m => !selectedMatrices.includes(m.value));
                  if (next) append(blankConfig(next.value));
                }}><Plus className="w-4 h-4 mr-1" />Add another matrix</Button>
              </div>
              {methods.isError ? <p role="alert" className="text-sm text-destructive">Methods could not be loaded. <Button type="button" variant="link" onClick={() => methods.refetch()}>Retry</Button></p> :
               methods.isSuccess && !methods.data.length ? <p className="text-sm text-muted-foreground">No laboratory methods yet. <Link to="/config/methods" target="_blank" rel="noopener" className="underline">Open Methods Library in a new tab</Link>, then <Button type="button" variant="link" onClick={() => methods.refetch()}>refresh methods</Button>.</p> : null}
              {fields.map((item, index) => <fieldset key={item.id} className="rounded-lg border p-3 space-y-3">
                <legend className="text-sm font-medium px-1">Matrix {index+1}</legend>
                <div className="flex justify-end">{fields.length > 1 && <Button type="button" size="icon" variant="ghost" aria-label={`Remove matrix ${index+1}`} onClick={() => remove(index)}><Trash2 className="w-4 h-4" /></Button>}</div>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <FormField control={form.control} name={`configs.${index}.matrix`} render={({field}) => <FormItem><FormLabel>Matrix</FormLabel><FormControl><select className="flex h-10 w-full rounded-md border border-input bg-background px-3 text-sm" {...field}>{matrices.map(m => <option key={m.value} value={m.value} disabled={m.value!==field.value && selectedMatrices.includes(m.value)}>{m.label}</option>)}</select></FormControl><FormMessage/></FormItem>}/>
                  <FormField control={form.control} name={`configs.${index}.method_id`} render={({field}) => <FormItem><FormLabel>Analytical method</FormLabel><FormControl><select className="flex h-10 w-full rounded-md border border-input bg-background px-3 text-sm" {...field}><option value="">Select method</option>{methods.data?.filter(m => !m.description?.startsWith('Setup reference only.')).map(m => <option key={m.id} value={m.id}>{m.code} — {m.name}</option>)}</select></FormControl><FormMessage/></FormItem>}/>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                  {([
                    ['canonical_unit','Reporting unit','e.g., mg/L'], ['mdl','MDL','Enter explicitly'], ['loq','LOQ','Enter explicitly'],
                    ['min_value','Minimum (optional)',''], ['max_value','Maximum (optional)',''], ['decimal_places','Decimal places','2'],
                  ] as const).map(([key,label,placeholder]) => <FormField key={key} control={form.control} name={`configs.${index}.${key}`} render={({field}) => <FormItem><FormLabel>{label}</FormLabel><FormControl><Input placeholder={placeholder} {...field} inputMode={key==='canonical_unit'?'text':'decimal'}/></FormControl><FormMessage/></FormItem>}/>)}
                  <FormField control={form.control} name={`configs.${index}.report_below_mdl_as`} render={({field}) => <FormItem><FormLabel>Below MDL display</FormLabel><FormControl><select className="flex h-10 w-full rounded-md border border-input bg-background px-3 text-sm" {...field}><option value="<MDL">&lt;MDL</option><option value="ND">ND</option><option value="value">Value</option></select></FormControl><FormMessage/></FormItem>}/>
                </div>
              </fieldset>)}
            </section>
            <div className="flex justify-end gap-2 pt-4">
              <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
                Cancel
              </Button>
              <Button type="submit" disabled={!departments.isSuccess || departments.isFetching || !departments.data?.some(d => d.is_active && d.id === form.watch('department_id')) || !registry.ready || !matrices.length || createParameter.isPending || !methods.isSuccess || methods.isFetching || !methods.data?.length}>
                {createParameter.isPending && <Loader2 className="w-4 h-4 mr-2 animate-spin" />}
                Create Parameter & Matrices
              </Button>
            </div>
          </form>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
