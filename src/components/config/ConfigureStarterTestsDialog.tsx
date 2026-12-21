import { useState } from 'react';
import { Link } from 'react-router-dom';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Checkbox } from '@/components/ui/checkbox';
import { useMethods } from '@/hooks/useMethods';
import { useConfigureStarterMatrixTests } from '@/hooks/useStarterCatalogue';
import { validateParameterConfig, type ConfigFields } from '@/lib/parameterConfigValidation';
import { type StarterProfile } from '@/constants/matrixCatalogue';
import { type MatrixType } from '@/constants/matrices';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import { providerErrorMessage } from '@/lib/errorMessage';
import { toast } from 'sonner';

export type StarterTestRow = StarterProfile & { parameterId: string };
type Draft = ConfigFields & { method_id: string };
type Props = { matrix: MatrixType; tests: StarterTestRow[]; onClose: () => void };

export function ConfigureStarterTestsDialog({ matrix, tests, onClose }: Props) {
  const {label}=useMatrixRegistry();
  const methods = useMethods();
  const configure = useConfigureStarterMatrixTests();
  const validMethods = (methods.data ?? []).filter(m => !m.description?.startsWith('Setup reference only.'));
  const [drafts, setDrafts] = useState<Record<string, Draft>>({});
  const [errors, setErrors] = useState<Record<string,string>>({});
  const [confirmed, setConfirmed] = useState(false);
  const setSelected = (test: StarterTestRow, selected: boolean) => {
    setConfirmed(false);
    setDrafts(previous => {
      const next = {...previous};
      if (!selected) delete next[test.parameterId];
      else next[test.parameterId] = {
        method_id: validMethods.find(m => m.code === test.methodCode)?.id ?? '',
        canonical_unit: test.unit, mdl: test.resultType === 'presence_absence' ? '0' : '', loq: test.resultType === 'presence_absence' ? '0' : '', decimal_places: test.resultType === 'presence_absence' ? '0' : '2', min_value: '', max_value: '',
      };
      return next;
    });
  };
  const update = (id: string, field: keyof Draft, value: string) => {
    setConfirmed(false);
    setDrafts(previous => ({...previous, [id]: {...previous[id], [field]: value}}));
  };
  const save = async () => {
    if (!confirmed || configure.isPending || !methods.isSuccess || methods.isFetching) return;
    const invalid: Record<string,string> = {};
    const configs = Object.entries(drafts).flatMap(([id,draft]) => {
      const parsed = validateParameterConfig(draft);
      if (!parsed.ok) { invalid[id] = Object.values(parsed.errors).join(' '); return []; }
      if (!tests.some(t => t.parameterId === id) || !validMethods.some(m => m.id === draft.method_id)) {
        invalid[id] = 'Select an available validated method.'; return [];
      }
      return [{parameter_id:id,method_id:draft.method_id,...parsed.values,report_below_mdl_as:'<MDL'}];
    });
    setErrors(invalid);
    if (Object.keys(invalid).length || !configs.length) return;
    try {
      const added = await configure.mutateAsync({matrix, configs});
      toast.success(`Configured ${added} ${label(matrix)} tests.`);
      onClose();
    } catch (error) { toast.error(providerErrorMessage(error,'Unable to confirm starter test configuration. Refresh the register before retrying.')); }
  };
  return <Dialog open onOpenChange={open => {if (!open && !configure.isPending) onClose();}}>
    <DialogContent className="max-w-5xl max-h-[90vh] overflow-y-auto">
      <DialogHeader>
        <DialogTitle>Configure {label(matrix)} starter tests</DialogTitle>
        <DialogDescription>Select tests, confirm the reference method and reporting unit, and enter laboratory-specific MDL and LOQ for each. Existing configurations will not be overwritten. For qualitative presence/absence tests, numeric limits are not applicable (stored as zero); define the validated test portion.</DialogDescription>
      </DialogHeader>
      <p className="text-sm text-muted-foreground">Setup-only references require a validated method from the <Link className="underline text-primary" to="/config/methods" target="_blank" rel="noopener">Methods Library</Link>. <Button type="button" variant="link" className="h-auto p-0" onClick={() => methods.refetch()}>Refresh methods</Button>.</p>
      {methods.isError && <p role="alert" className="text-destructive text-sm">Unable to load methods. Refresh before selecting tests.</p>}
      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <thead><tr className="border-b text-left text-muted-foreground"><th className="p-2">Test / reporting basis</th><th className="p-2 min-w-48">Validated method</th><th className="p-2 min-w-28">Unit</th><th className="p-2 min-w-24">MDL</th><th className="p-2 min-w-24">LOQ</th><th className="p-2 w-20">Decimals</th></tr></thead>
          <tbody>{tests.map(test => {
            const draft = drafts[test.parameterId];
            return <tr className="border-b align-top" key={test.parameterId}>
              <td className="p-2"><label className="flex items-start gap-2"><Checkbox checked={!!draft} disabled={configure.isPending || !methods.isSuccess || methods.isFetching} onCheckedChange={value=>setSelected(test,value===true)}/><span className="font-medium">{test.parameterName}</span></label><p className="text-xs text-muted-foreground mt-1">{test.methodCode} · {test.unit}</p><p className="text-xs text-muted-foreground">{test.basis}</p>{errors[test.parameterId] && <p role="alert" className="text-xs text-destructive">{errors[test.parameterId]}</p>}</td>
              {draft ? <>
                <td className="p-2"><select aria-label={test.parameterName+' method'} className="w-full rounded-md border bg-background h-10 px-2 text-sm" value={draft.method_id} disabled={configure.isPending} onChange={e=>update(test.parameterId,'method_id',e.target.value)}><option value="">Select method</option>{validMethods.map(m=><option key={m.id} value={m.id}>{m.code} — {m.name}</option>)}</select></td>
                {(['canonical_unit','mdl','loq','decimal_places'] as const).map((field,i) => <td className="p-2" key={field}><Input aria-label={test.parameterName+' '+['unit','MDL','LOQ','decimals'][i]} value={draft[field]} disabled={configure.isPending || (test.resultType==='presence_absence' && (field==='mdl' || field==='loq'))} onChange={e=>update(test.parameterId,field,e.target.value)} inputMode={i?'decimal':'text'}/></td>)}
              </> : <td colSpan={5} className="p-2 text-muted-foreground text-xs">Select to configure</td>}
            </tr>;
          })}</tbody>
        </table>
      </div>
      <div className="border-t pt-3 space-y-3">
        <label className="flex items-start gap-2 text-sm"><Checkbox checked={confirmed} disabled={!Object.keys(drafts).length || configure.isPending} onCheckedChange={value=>setConfirmed(value===true)}/>I have verified each selected method, reporting basis, unit, limits and decimal precision against our laboratory SOP. Results below MDL will display as &lt;MDL.</label>
        <div className="flex flex-wrap justify-end gap-2"><Button variant="outline" disabled={configure.isPending} onClick={onClose}>Cancel</Button><Button disabled={!confirmed || !Object.keys(drafts).length || configure.isPending || !methods.isSuccess || methods.isFetching} onClick={()=>void save()}>{configure.isPending?'Saving…':`Configure ${Object.keys(drafts).length} selected tests`}</Button></div>
      </div>
    </DialogContent>
  </Dialog>;
}
