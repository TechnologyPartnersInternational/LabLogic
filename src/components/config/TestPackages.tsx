import { useState } from 'react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { useAuth } from '@/hooks/useAuth';
import { useDepartments } from '@/hooks/useDepartments';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import { useParameterConfigs } from '@/hooks/useParameterConfigs';
import { useCreateTestPackage, useTestPackages, useResolvedTestPackage } from '@/hooks/useTestPackages';
import { toast } from 'sonner';
import { providerErrorMessage } from '@/lib/errorMessage';
import { mergePackageSelection } from '@/lib/testPackages';

export function TestPackageCard() {
  const {isAdmin}=useAuth();
  const departments=useDepartments();
  const registry=useMatrixRegistry();
  const configs=useParameterConfigs();
  const packages=useTestPackages();
  const create=useCreateTestPackage();
  const [name,setName]=useState('');
  const [department,setDepartment]=useState('');
  const [matrix,setMatrix]=useState('');
  const [ids,setIds]=useState<string[]>([]);
  if(!isAdmin) return null;
  const available=(configs.data??[]).filter(c=>c.parameter?.department_id===department && c.matrix===matrix && c.method && !c.method.description?.startsWith('Setup reference only.'));
  const ready=registry.ready && departments.isSuccess && !departments.isFetching && configs.isSuccess && !configs.isFetching;
  const submit=async()=>{
    if(!ready || !ids.length || !ids.every(id=>available.some(c=>c.id===id))) return;
    try {
      await create.mutateAsync({name,departmentId:department,matrix,configIds:ids});
      setName('');setIds([]);toast.success('Test package created');
    } catch(error) {
      toast.error(providerErrorMessage(error, 'Package could not be created. Check the package name and current laboratory test selections, then refresh before retrying.'));
    }
  };
  return <section className="lab-section-card p-4 space-y-3">
    <h2 className="font-semibold">Test packages</h2>
    <p className="text-sm text-muted-foreground">Create a reusable selection for one department and matrix. Registration previews the current methods and units; missing or ambiguous configurations cannot be applied.</p>
    {packages.isError ? <p role="alert">Packages could not be loaded. <Button variant="link" onClick={()=>void packages.refetch()}>Retry</Button></p> :
      <ul className="space-y-1 text-sm">{(packages.data??[]).map(p=><li key={p.id}>{p.name} — {p.matrices.map(registry.label).join(', ')}</li>)}</ul>}
    {!ready && <p role="status">Waiting for laboratory catalogue. <Button variant="link" onClick={()=>{void departments.refetch();void configs.refetch();void registry.refresh();}}>Refresh</Button></p>}
    <div className="grid gap-2 sm:grid-cols-3">
      <label className="text-sm">Package name<Input id="package-name" value={name} maxLength={120} onChange={e=>setName(e.target.value)}/></label>
      <label className="text-sm">Package department<select id="package-department" className="w-full border rounded h-10 bg-background" value={department} onChange={e=>{setDepartment(e.target.value);setIds([]);}}><option value="">Select department</option>{(departments.data??[]).map(d=><option key={d.id} value={d.id}>{d.name}</option>)}</select></label>
      <label className="text-sm">Package matrix<select id="package-matrix" className="w-full border rounded h-10 bg-background" value={matrix} onChange={e=>{setMatrix(e.target.value);setIds([]);}}><option value="">Select matrix</option>{registry.matrices.filter(m=>m.value!=='water').map(m=><option key={m.value} value={m.value}>{m.label}</option>)}</select></label>
    </div>
    {department&&matrix&&<div className="max-h-64 overflow-auto space-y-1">
      {!available.length && <p className="text-sm">No configured tests for this department and matrix.</p>}
      {available.map(c=><label className="flex items-center gap-2 text-sm" key={c.id}><input type="checkbox" aria-label={`Include ${c.parameter?.name} / ${c.method?.code}`} checked={ids.includes(c.id)} onChange={e=>setIds(current=>e.target.checked?[...current,c.id]:current.filter(id=>id!==c.id))}/>{c.parameter?.name} · {c.method?.code} · {c.canonical_unit}</label>)}
    </div>}
    <Button type="button" disabled={!ready||!name.trim()||!department||!matrix||!ids.length||ids.length>500||create.isPending} onClick={()=>void submit()}>Create test package</Button>
  </section>;
}
type PreviewConfig={id:string;matrix:string;parameter?:{name:string};method?:{code:string};canonical_unit:string};
export function ApplyTestPackage({matrices,configs,selected,onApply}:{matrices:string[];configs:PreviewConfig[];selected:string[];onApply:(ids:string[])=>void}) {
  const registry=useMatrixRegistry();
  const packages=useTestPackages();
  const [matrix,setMatrix]=useState('');
  const [packageId,setPackage]=useState('');
  const currentMatrix=matrices.includes(matrix)?matrix:'';
  const eligible=(packages.isSuccess&&!packages.isFetching?packages.data??[]:[]).filter(p=>p.matrices.includes(currentMatrix));
  const currentPackage=eligible.some(p=>p.id===packageId)?packageId:'';
  const resolved=useResolvedTestPackage(currentPackage,currentMatrix);
  const ids=resolved.data??[];
  const preview=ids.map(id=>configs.find(c=>c.id===id));
  const selection=mergePackageSelection(selected,ids,currentMatrix,configs);
  if(!matrices.length) return null;
  return <div className="border rounded p-3 space-y-2 text-sm">
    <p className="font-medium">Apply a saved test package</p>
    {packages.isError&&<p role="alert">Packages unavailable. <Button type="button" variant="link" onClick={()=>void packages.refetch()}>Retry</Button></p>}
    <div className="grid sm:grid-cols-2 gap-2">
      <label>Sample matrix<select id="package-registration-matrix" className="w-full border rounded h-9 bg-background" value={currentMatrix} onChange={e=>{setMatrix(e.target.value);setPackage('');}}><option value="">Select matrix</option>{matrices.map(m=><option key={m} value={m}>{registry.label(m)}</option>)}</select></label>
      <label>Saved package<select id="package-registration-choice" className="w-full border rounded h-9 bg-background" value={currentPackage} onChange={e=>setPackage(e.target.value)}><option value="">Select package</option>{eligible.map(p=><option key={p.id} value={p.id}>{p.name}</option>)}</select></label>
    </div>
    {currentPackage&&resolved.isError&&<p role="alert">Package tests could not be verified. Review missing, duplicate or inconsistent catalogue configurations.</p>}
    {currentPackage&&resolved.isFetching&&<p role="status">Verifying current tests…</p>}
    {currentPackage&&resolved.isSuccess&&!resolved.isFetching&&selection&&<ul className="list-disc pl-5">{preview.map((c,i)=><li key={ids[i]}>{c?.parameter?.name} · {c?.method?.code} · {c?.canonical_unit}</li>)}</ul>}
    {currentPackage&&resolved.isSuccess&&!selection&&<p role="alert">Package selection is incomplete or exceeds the registration limit.</p>}
    <Button type="button" variant="outline" disabled={!currentPackage||!resolved.isSuccess||resolved.isFetching||!selection} onClick={()=>{if(selection)onApply(selection);}}>Apply package tests</Button>
  </div>;
}
