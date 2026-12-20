import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { departmentProgressKey } from '@/lib/accessPolicy';
import { readReportPages, readReportIdBatches } from '@/lib/reportIntegrity';
import { isSampleFinished, visibleApprovalPercent } from '@/lib/sampleProgress';
import { parseDepartmentWorkOrder } from '@/lib/departmentWorkOrder';

export interface LabProgress {
  labSection: string;
  labLabel: string;
  totalResults: number;
  enteredResults: number;
  reviewedResults: number;
  approvedResults: number;
  percentComplete: number;
}

export interface SampleProgress {
  sampleId: string;
  sampleLabId: string;
  /** Database lifecycle status; never derived from actor-visible result rows. */
  sampleStatus: string;
  totalResults: number;
  enteredResults: number;
  reviewedResults: number;
  approvedResults: number;
  overallPercent: number;
  labProgress: LabProgress[];
  isComplete: boolean;
}

// Dynamically fetch department names for lab labels
async function getDepartmentLabels(orgId: string): Promise<Record<string, string>> {
  const data = await readReportPages((from, to) => supabase
    .from('departments').select('id, slug, name', { count: 'exact' })
    .eq('organization_id', orgId).order('id').range(from, to));
  
  const labels: Record<string, string> = {};
  data?.forEach(d => {
    // Map both slug and underscore form
    labels[`department:${d.id}`] = d.name;
    labels[d.slug] = d.name;
    labels[d.slug.replace(/-/g, '_')] = d.name;
  });
  return labels;
}

export function useSampleProgress(sampleId: string) {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  return useQuery({
    queryKey: ['sample-progress', sampleId, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory login required');
      const labLabels = await getDepartmentLabels(scope.orgId);

      const { data: sample, error: sampleError } = await supabase
        .from('samples')
        .select('id, sample_id, status')
        .eq('organization_id', scope.orgId)
        .eq('id', sampleId)
        .single();

      if (sampleError) throw sampleError;

      const results = await readReportPages((from, to) => supabase
        .from('results')
        .select(`
          id,
          status,
          entered_value,
          parameter_config:parameter_configs(
            parameter:parameters(lab_section, department_id)
          )
        `, { count: 'exact' })
        .eq('organization_id', scope.orgId!)
        .eq('sample_id', sampleId).order('id').range(from, to));

      const byLab: Record<string, { total: number; entered: number; reviewed: number; approved: number }> = {};

      results?.forEach((result) => {
        const labSection = departmentProgressKey(result.parameter_config?.parameter);
        
        if (!byLab[labSection]) {
          byLab[labSection] = { total: 0, entered: 0, reviewed: 0, approved: 0 };
        }
        
        byLab[labSection].total++;
        
        if (result.entered_value !== null && result.entered_value !== '') {
          byLab[labSection].entered++;
        }
        if (result.status === 'reviewed' || result.status === 'approved') {
          byLab[labSection].reviewed++;
        }
        if (result.status === 'approved') {
          byLab[labSection].approved++;
        }
      });

      const labProgress: LabProgress[] = Object.entries(byLab).map(([labSection, counts]) => ({
        labSection,
        labLabel: labLabels[labSection] || (labSection.startsWith('department:') ? 'Unavailable department' : labSection.replace(/_/g, ' ')),
        totalResults: counts.total,
        enteredResults: counts.entered,
        reviewedResults: counts.reviewed,
        approvedResults: counts.approved,
        percentComplete: visibleApprovalPercent(counts.approved, counts.total),
      }));

      const totalResults = results?.length || 0;
      const enteredResults = results?.filter(r => r.entered_value !== null && r.entered_value !== '').length || 0;
      const reviewedResults = results?.filter(r => r.status === 'reviewed' || r.status === 'approved').length || 0;
      const approvedResults = results?.filter(r => r.status === 'approved').length || 0;

      const progress: SampleProgress = {
        sampleId: sample.id,
        sampleLabId: sample.sample_id,
          sampleStatus: sample.status,
        totalResults,
        enteredResults,
        reviewedResults,
        approvedResults,
        overallPercent: visibleApprovalPercent(approvedResults, totalResults),
        labProgress,
        isComplete: isSampleFinished(sample.status),
      };

      return progress;
    },
    enabled: !!sampleId && scope.enabled,
  });
}

export function useProjectSamplesProgress(projectId: string) {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  return useQuery({
    queryKey: ['project-samples-progress', projectId, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory login required');
      const labLabels = await getDepartmentLabels(scope.orgId);

      const samples = await readReportPages((from, to) => supabase
        .from('samples').select('id, sample_id, status', { count: 'exact' })
        .eq('organization_id', scope.orgId!).eq('project_id', projectId).neq('status','cancelled')
        .order('sample_id').order('id').range(from, to));
      if (!samples.length) return [];

      const sampleIds = samples.map(s => s.id);

      const results = await readReportIdBatches(sampleIds, (ids, from, to) => supabase
        .from('results')
        .select(`
          id,
          sample_id,
          status,
          entered_value,
          parameter_config:parameter_configs(
            parameter:parameters(lab_section, department_id)
          )
        `, { count: 'exact' })
        .eq('organization_id', scope.orgId!).in('sample_id', ids)
        .order('id').range(from, to));

      const progressMap: SampleProgress[] = samples.map(sample => {
        const sampleResults = results?.filter(r => r.sample_id === sample.id) || [];
        
        const byLab: Record<string, { total: number; entered: number; reviewed: number; approved: number }> = {};

        sampleResults.forEach((result) => {
          const labSection = departmentProgressKey(result.parameter_config?.parameter);
          
          if (!byLab[labSection]) {
            byLab[labSection] = { total: 0, entered: 0, reviewed: 0, approved: 0 };
          }
          
          byLab[labSection].total++;
          
          if (result.entered_value !== null && result.entered_value !== '') {
            byLab[labSection].entered++;
          }
          if (result.status === 'reviewed' || result.status === 'approved') {
            byLab[labSection].reviewed++;
          }
          if (result.status === 'approved') {
            byLab[labSection].approved++;
          }
        });

        const labProgress: LabProgress[] = Object.entries(byLab).map(([labSection, counts]) => ({
          labSection,
          labLabel: labLabels[labSection] || (labSection.startsWith('department:') ? 'Unavailable department' : labSection.replace(/_/g, ' ')),
          totalResults: counts.total,
          enteredResults: counts.entered,
          reviewedResults: counts.reviewed,
          approvedResults: counts.approved,
          percentComplete: visibleApprovalPercent(counts.approved, counts.total),
        }));

        const totalResults = sampleResults.length;
        const enteredResults = sampleResults.filter(r => r.entered_value !== null && r.entered_value !== '').length;
        const reviewedResults = sampleResults.filter(r => r.status === 'reviewed' || r.status === 'approved').length;
        const approvedResults = sampleResults.filter(r => r.status === 'approved').length;

        return {
          sampleId: sample.id,
          sampleLabId: sample.sample_id,
          sampleStatus: sample.status,
          totalResults,
          enteredResults,
          reviewedResults,
          approvedResults,
          overallPercent: visibleApprovalPercent(approvedResults, totalResults),
          labProgress,
          isComplete: isSampleFinished(sample.status),
        };
      });

      return progressMap;
    },
    enabled: !!projectId && scope.enabled,
    // Other departments may complete a sample without changing any result visible to this actor.
    refetchInterval: 60_000,
    refetchIntervalInBackground: false,
  });
}

// Complete scoped manifest: the server returns assignment metadata, not other analysts' results.
export function useLabWorkOrder(projectId:string,departmentId:string,enabled:boolean) {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  return useQuery({
    queryKey:['lab-work-order',projectId,departmentId,...scope.key],
    enabled:enabled&&!!projectId&&!!departmentId&&scope.enabled&&!!user?.id,
    queryFn:async()=>{
      if(!scope.orgId||!user?.id||!projectId||!departmentId)throw new Error('Laboratory and department required');
      const {data,error}=await supabase.rpc('department_work_order_for_actor',{
        _expected_actor:user.id,_expected_lab:scope.orgId,_project_id:projectId,_department_id:departmentId,
      });
      if(error)throw error;
      return parseDepartmentWorkOrder(data,{actor_id:user.id,organization_id:scope.orgId,project_id:projectId,department_id:departmentId});
    },
    staleTime:0,
  });
}
