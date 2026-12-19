import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { useAuth } from '@/hooks/useAuth';

export function useTestPackages(enabled = true) {
  const scope = useCommercialScope();
  const { isAdmin, isLabSupervisor } = useAuth();
  return useQuery({
    queryKey: ['test-packages', ...scope.key],
    enabled: enabled && scope.enabled && (isAdmin || isLabSupervisor),
    queryFn: async () => {
      const { orgId } = await requireCommercialIdentity(scope);
      return readReportPages((from,to) => supabase.from('test_packages').select('*',{count:'exact'})
        .eq('organization_id',orgId).order('name').order('id').range(from,to));
    },
  });
}
export function useCreateTestPackage() {
  const scope = useCommercialScope();
  const client = useQueryClient();
  return useMutation({
    mutationFn: async (values: {name:string; departmentId:string; matrix:string; configIds:string[]}) => {
      const { userId,orgId } = await requireCommercialIdentity(scope);
      const {data,error} = await supabase.rpc('create_test_package_for_actor',{
        _expected_actor:userId,_expected_lab:orgId,_name:values.name,_department_id:values.departmentId,
        _matrix:values.matrix,_config_ids:values.configIds,
      });
      if(error || !data) throw error ?? new Error('Package could not be created');
      return data;
    },
    onSuccess: async () => { await client.invalidateQueries({queryKey:['test-packages']}); },
  });
}
export function useResolvedTestPackage(packageId:string,matrix:string) {
  const scope = useCommercialScope();
  const {isAdmin,isLabSupervisor}=useAuth();
  return useQuery({
    queryKey:['test-package-resolution',...scope.key,packageId,matrix],
    enabled:scope.enabled && (isAdmin || isLabSupervisor) && !!packageId && !!matrix,
    retry:false,
    queryFn: async () => {
      const {userId,orgId}=await requireCommercialIdentity(scope);
      const {data,error}=await supabase.rpc('resolve_test_package_for_actor',{
        _expected_actor:userId,_expected_lab:orgId,_package_id:packageId,_matrix:matrix,
      });
      if(error || !Array.isArray(data) || !data.length) throw error ?? new Error('No valid package tests');
      return data;
    },
  });
}
