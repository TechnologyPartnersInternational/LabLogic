import { createContext, useContext, useMemo, type ReactNode } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { z } from 'zod';
import { supabase } from '@/integrations/supabase/client';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { matrices as environmentalMatrices, matrixLabel, matrixCodePattern } from '@/constants/matrices';
import { starterProfiles as environmentalProfiles, type StarterProfile } from '@/constants/matrixCatalogue';
import industry from '@/data/industryStarterPacks.json';

const profileSchema = z.object({
  matrix:z.string().regex(matrixCodePattern),parameterName:z.string(),labSection:z.enum(['wet_chemistry','instrumentation','microbiology']),
  methodCode:z.string(),unit:z.string(),basis:z.string(),resultType:z.enum(['numeric','presence_absence','mpn','cfu','text']),
});
const registrySchema = z.object({
  matrices:z.array(z.object({value:z.string().regex(matrixCodePattern),label:z.string()})),
  packs:z.array(z.object({id:z.string(),name:z.string(),description:z.string(),matrixCount:z.number(),profileCount:z.number(),installed:z.boolean()})),
  profiles:z.array(profileSchema),
});
const installResult = z.object({methods:z.number(),parameters:z.number(),configurations:z.number(),matrices:z.number()});
type RegistryData = Omit<z.infer<typeof registrySchema>,'profiles'> & {profiles: StarterProfile[]};
type Registry = RegistryData & {
  ready:boolean; loading:boolean; error:boolean; defaultMatrix:string; hasProvider:boolean;
  labels:Record<string,string>; label:(matrix:string)=>string;
  starterForMatrix:(matrix:string)=>StarterProfile[];
  starterForParameter:(matrix:string,parameter:{name:string;lab_section:string;result_type?:string})=>StarterProfile|undefined;
  refresh:()=>Promise<unknown>;
  install:(packs:string[])=>Promise<z.infer<typeof installResult>>;
  create:(code:string,label:string)=>Promise<string>;
};
const unavailable = async ():Promise<never>=>{throw new Error('Laboratory matrix registry is unavailable.')};
const fallbackData:RegistryData={
  matrices:environmentalMatrices,
  profiles:environmentalProfiles,
  packs:[{id:'environmental',name:'Environmental',description:'Environmental testing',matrixCount:environmentalMatrices.length,profileCount:environmentalProfiles.length,installed:false},
    ...industry.packs.map(p=>({id:p.id,name:p.name,description:p.description,matrixCount:p.matrices.length,profileCount:p.profiles.reduce((n,g)=>n+g.matrices.length,0),installed:false}))],
};
function lookup(data:RegistryData) {
  const labels=Object.fromEntries(data.matrices.map(m=>[m.value,m.label]));
  const label=(matrix:string)=>labels[matrix]??matrixLabel(matrix);
  const defaultMatrix=data.matrices.some(m=>m.value==='surface_water')?'surface_water':data.matrices[0]?.value??'';
  const starterForMatrix=(matrix:string)=>data.profiles.filter(p=>p.matrix===matrix);
  const key=(m:string,n:string,s:string)=>JSON.stringify([m,n.trim().toLowerCase(),s]);
  const profileMap=new Map(data.profiles.map(p=>[key(p.matrix,p.parameterName,p.labSection),p]));
  const starterForParameter=(matrix:string,parameter:{name:string;lab_section:string;result_type?:string})=>{
    const profile=profileMap.get(key(matrix,parameter.name,parameter.lab_section));
    return profile && (!profile.resultType || !parameter.result_type || profile.resultType===parameter.result_type)?profile:undefined;
  };
  return {labels,label,defaultMatrix,starterForMatrix,starterForParameter};
}
const fallback:Registry={...fallbackData,...lookup(fallbackData),hasProvider:false,ready:true,loading:false,error:false,
  refresh:async()=>undefined,install:unavailable,create:unavailable};
const MatrixRegistryContext=createContext<Registry>(fallback);

export function MatrixRegistryProvider({children}:{children:ReactNode}) {
  const scope=useCommercialScope();
  const client=useQueryClient();
  const query=useQuery({
    queryKey:['matrix-catalogue',...scope.key],
    enabled:scope.enabled,
    staleTime:30000,
    queryFn:async()=>{
      const {userId,orgId}=await requireCommercialIdentity(scope);
      const {data,error}=await supabase.rpc('get_lab_matrix_catalogue',{_expected_actor:userId,_expected_lab:orgId});
      if(error)throw error;
      return registrySchema.parse(data);
    },
  });
  const data:RegistryData=useMemo(()=>scope.enabled && !query.isError && query.data?query.data:{matrices:[],profiles:[],packs:[]},[scope.enabled,query.isError,query.data]);
  const mapped=useMemo(()=>lookup(data),[data]);
  const install=async(packs:string[])=>{
    const {userId,orgId}=await requireCommercialIdentity(scope);
    const {data,error}=await supabase.rpc('install_lab_starter_packs',{_expected_actor:userId,_expected_lab:orgId,_packs:packs});
    if(error)throw error;
    const result=installResult.parse(data);
    await Promise.all(['matrix-catalogue','methods','parameters','parameter_configs'].map(k=>client.invalidateQueries({queryKey:[k]})));
    return result;
  };
  const create=async(code:string,label:string)=>{
    const {userId,orgId}=await requireCommercialIdentity(scope);
    const {data,error}=await supabase.rpc('create_lab_matrix',{_expected_actor:userId,_expected_lab:orgId,_code:code,_label:label});
    if(error)throw error;
    if(data!==code)throw new Error('Matrix creation could not be verified.');
    await client.invalidateQueries({queryKey:['matrix-catalogue']});
    return data;
  };
  return <MatrixRegistryContext.Provider value={{...data,...mapped,hasProvider:true,ready:scope.enabled && !!query.data && !query.isError,
    loading:scope.enabled && query.isPending,error:query.isError,refresh:query.refetch,install,create}}>{children}</MatrixRegistryContext.Provider>;
}

export const useMatrixRegistry=()=>useContext(MatrixRegistryContext);
