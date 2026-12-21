import {useState} from 'react';
import {Link} from 'react-router-dom';
import {toast} from 'sonner';
import {Button} from '@/components/ui/button';
import {Input} from '@/components/ui/input';
import {Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle} from '@/components/ui/dialog';
import {useMethods} from '@/hooks/useMethods';
import {useParameterConfigs} from '@/hooks/useParameterConfigs';
import {useConfigureParameterMatrices} from '@/hooks/useStarterCatalogue';
import {useMatrixRegistry} from '@/hooks/useMatrixRegistry';
import {validateParameterConfig, type ConfigFields} from '@/lib/parameterConfigValidation';
import { providerErrorMessage } from '@/lib/errorMessage';

type Draft = ConfigFields & {method_id: string; report_below_mdl_as: '<MDL' | 'ND' | 'value'};
const empty = (): Draft => ({method_id:'',canonical_unit:'',mdl:'',loq:'',min_value:'',max_value:'',decimal_places:'2',report_below_mdl_as:'<MDL'});
const labels: [keyof ConfigFields,string][] = [['canonical_unit','Reporting unit'],['mdl','MDL'],['loq','LOQ'],['decimal_places','Decimal places'],['min_value','Minimum (optional)'],['max_value','Maximum (optional)']];

export function ConfigureParameterMatricesDialog({parameter,onClose}:{parameter:{id:string;name:string};onClose:()=>void}) {
  const registry=useMatrixRegistry();
  const methods=useMethods();
  const existing=useParameterConfigs();
  const mutation=useConfigureParameterMatrices();
  const [drafts,setDrafts]=useState<Record<string,Draft>>({});
  const [error,setError]=useState('');
  const assigned=new Set((existing.data??[]).filter(c=>c.parameter_id===parameter.id).map(c=>c.matrix));
  const available=registry.matrices.filter(m=>m.value!=='water'&&!assigned.has(m.value));
  const usableMethods=(methods.data??[]).filter(m=>!m.description?.startsWith('Setup reference only.'));
  const ready=registry.ready&&existing.isSuccess&&!existing.isFetching&&methods.isSuccess&&!methods.isFetching;
  const selected=Object.keys(drafts);
  const update=(matrix:string, patch:Partial<Draft>)=>setDrafts(previous=>({...previous,[matrix]:{...previous[matrix],...patch}}));
  async function save() {
    if(!ready||mutation.isPending||!selected.length||selected.length>100)return;
    setError('');
    const configs=[];
    for(const matrix of selected) {
      const d=drafts[matrix];
      const parsed=validateParameterConfig(d);
      const label=registry.matrices.find(m=>m.value===matrix)?.label??matrix;
      if(!available.some(m=>m.value===matrix)||!usableMethods.some(m=>m.id===d.method_id)) {
        setError(label+': choose an available matrix and laboratory method.'); return;
      }
      if(!parsed.ok){setError(label+': '+Object.values(parsed.errors).join(' '));return;}
      configs.push({...parsed.values,matrix,method_id:d.method_id,report_below_mdl_as:d.report_below_mdl_as});
    }
    try{
      await mutation.mutateAsync({parameterId:parameter.id,configs});
      toast.success(`Added ${configs.length} matrix configurations`);onClose();
    }catch(e){setError(providerErrorMessage(e,'Unable to configure matrices. Refresh the register before retrying.'));}
  }
  return <Dialog open onOpenChange={open=>{if(!open&&!mutation.isPending)onClose();}}>
    <DialogContent className="max-w-3xl max-h-[90vh] overflow-y-auto">
      <DialogHeader><DialogTitle>Configure matrices — {parameter.name}</DialogTitle><DialogDescription>Choose unconfigured matrices and explicitly enter each approved method, reporting unit and limits. Existing tests are not changed. All selected configurations are saved together or none are saved.</DialogDescription></DialogHeader>
      {!ready && <p role="status">Verifying laboratory matrix and method register…</p>}
      {(existing.isError||methods.isError)&&<Button variant="outline" onClick={()=>{void existing.refetch();void methods.refetch();}}>Retry register</Button>}
      <p className="text-sm"><Link to="/config/methods" target="_blank" rel="noopener" className="underline">Open Methods Library</Link> · <Button type="button" variant="link" onClick={()=>void methods.refetch()}>Refresh methods</Button></p>
      {ready&&!available.length&&<p>No unconfigured matrices are available for this parameter.</p>}
      <div className="space-y-3">
        {available.map(m=><fieldset key={m.value} data-matrix={m.value} className="rounded-lg border p-3 space-y-3" disabled={!ready||mutation.isPending}>
          <legend className="font-medium text-sm">{m.label}</legend>
          <label className="flex items-center gap-2"><input type="checkbox" checked={selected.includes(m.value)} onChange={e=>{const checked=e.target.checked;setDrafts(prev=>{const next={...prev};if(checked)next[m.value]=empty();else delete next[m.value];return next;});}}/>Configure {m.label}</label>
          {selected.includes(m.value)&&<div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <label className="text-sm">Analytical method<select name="method_id" className="block w-full h-10 border rounded bg-background" value={drafts[m.value].method_id} onChange={e=>update(m.value,{method_id:e.target.value})}><option value="">Select method</option>{usableMethods.map(method=><option key={method.id} value={method.id}>{method.code} — {method.name}</option>)}</select></label>
            {labels.map(([key,label])=><label key={key} className="text-sm">{label}<Input name={key} value={drafts[m.value][key]} onChange={e=>update(m.value,{[key]:e.target.value})} inputMode={key==='canonical_unit'?'text':'decimal'}/></label>)}
            <label className="text-sm">Below MDL display<select className="block w-full h-10 border rounded bg-background" value={drafts[m.value].report_below_mdl_as} onChange={e=>update(m.value,{report_below_mdl_as:e.target.value as Draft['report_below_mdl_as']})}><option value="<MDL">&lt;MDL</option><option value="ND">ND</option><option value="value">Value</option></select></label>
          </div>}
        </fieldset>)}
      </div>
      {selected.some(matrix=>!available.some(m=>m.value===matrix))&&<p role="alert">The register changed. Close and reopen the form to review existing configurations.</p>}
      {error&&<p role="alert" className="text-sm text-destructive">{error}</p>}
      <div className="flex justify-end gap-2"><Button variant="outline" disabled={mutation.isPending} onClick={onClose}>Cancel</Button><Button disabled={!ready||!selected.length||selected.length>100||mutation.isPending||selected.some(matrix=>!available.some(m=>m.value===matrix))} onClick={()=>void save()}>Save {selected.length} configurations</Button></div>
    </DialogContent>
  </Dialog>;
}
