import {useQuery} from '@tanstack/react-query';
import {useAuth} from '@/hooks/useAuth';
import {supabase} from '@/integrations/supabase/client';
import {useCommercialScope} from '@/hooks/useCommercialScope';
import {requireAnalyticsIdentity} from '@/lib/analyticsIdentity';
import {readReportIdBatches,readReportPages} from '@/lib/reportIntegrity';
import type {SampleRow,ResultRow,ProjectRow,DepartmentRow} from '@/lib/analyticsMetrics';

/** Server RLS remains authoritative; every query is additionally tenant-bound.
 * A registration-date cohort keeps test/sample counts on the same denominator. */
export function useLaboratoryAnalytics(start:string,endExclusive:string,valid:boolean){
  const scope=useCommercialScope();
  const {isAdmin}=useAuth();
  return useQuery({
    queryKey:['laboratory-analytics',...scope.key,isAdmin,start,endExclusive],
    enabled:scope.enabled&&valid,
    refetchOnMount:'always',
    queryFn:async({signal})=>{
      const {orgId}=await requireAnalyticsIdentity(scope);
      const samples:SampleRow[]=await readReportPages((from,to)=>supabase.from('samples')
        .select('id,sample_id,project_id,matrix,status,sample_type,created_at,qc_parent_sample_id',{count:'exact'})
        .eq('organization_id',orgId).gte('created_at',start).lt('created_at',endExclusive).order('id').range(from,to).abortSignal(signal));
      const ids=samples.map(s=>s.id),projectIds=Array.from(new Set(samples.map(s=>s.project_id)));
      const [results,projects,departments]=await Promise.all([
        readReportIdBatches<ResultRow>(ids,(batch,from,to)=>supabase.from('results')
          .select('id,sample_id,status,entered_at,entered_by,instrument_id,rejected_at,canonical_value,canonical_unit,is_below_mdl,is_calculated,qualifier,entered_value,parameter_config_id,parameter_config:parameter_configs(matrix,canonical_unit,mdl,loq,method:methods(code),parameter:parameters(name,department_id,lab_section,result_type))',{count:'exact'})
          .eq('organization_id',orgId).in('sample_id',batch).order('id').range(from,to).abortSignal(signal)),
        readReportIdBatches<ProjectRow>(projectIds,(batch,from,to)=>isAdmin
          ? supabase.from('projects').select('id,code,title,client_id,status,sample_receipt_date,results_issued_date,client:clients(name)',{count:'exact'}).eq('organization_id',orgId).in('id',batch).order('id').range(from,to).abortSignal(signal)
          : supabase.from('projects').select('id,code,title,status,sample_receipt_date,results_issued_date',{count:'exact'}).eq('organization_id',orgId).in('id',batch).order('id').range(from,to).abortSignal(signal)),
        readReportPages<DepartmentRow>((from,to)=>supabase.from('departments').select('id,name',{count:'exact'})
          .eq('organization_id',orgId).order('id').range(from,to).abortSignal(signal)),
      ]);
      await requireAnalyticsIdentity(scope);
      if(signal.aborted) throw new DOMException('Analytics read cancelled','AbortError');
      return {samples,results,projects,departments};
    },
  });
}
