import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { departmentProgressKey, matchesDepartment } from '@/lib/accessPolicy';
import { readReportPages, readReportIdBatches } from '@/lib/reportIntegrity';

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
        .select('id, sample_id')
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
        percentComplete: counts.total > 0 ? Math.round((counts.approved / counts.total) * 100) : 0,
      }));

      const totalResults = results?.length || 0;
      const enteredResults = results?.filter(r => r.entered_value !== null && r.entered_value !== '').length || 0;
      const reviewedResults = results?.filter(r => r.status === 'reviewed' || r.status === 'approved').length || 0;
      const approvedResults = results?.filter(r => r.status === 'approved').length || 0;

      const progress: SampleProgress = {
        sampleId: sample.id,
        sampleLabId: sample.sample_id,
        totalResults,
        enteredResults,
        reviewedResults,
        approvedResults,
        overallPercent: totalResults > 0 ? Math.round((approvedResults / totalResults) * 100) : 0,
        labProgress,
        isComplete: totalResults > 0 && approvedResults === totalResults,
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
        .eq('organization_id', scope.orgId!).eq('project_id', projectId)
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
          percentComplete: counts.total > 0 ? Math.round((counts.approved / counts.total) * 100) : 0,
        }));

        const totalResults = sampleResults.length;
        const enteredResults = sampleResults.filter(r => r.entered_value !== null && r.entered_value !== '').length;
        const reviewedResults = sampleResults.filter(r => r.status === 'reviewed' || r.status === 'approved').length;
        const approvedResults = sampleResults.filter(r => r.status === 'approved').length;

        return {
          sampleId: sample.id,
          sampleLabId: sample.sample_id,
          totalResults,
          enteredResults,
          reviewedResults,
          approvedResults,
          overallPercent: totalResults > 0 ? Math.round((approvedResults / totalResults) * 100) : 0,
          labProgress,
          isComplete: totalResults > 0 && approvedResults === totalResults,
        };
      });

      return progressMap;
    },
    enabled: !!projectId && scope.enabled,
  });
}

// Hook to get lab-specific work order data
export function useLabWorkOrder(projectId: string, labSection: string, departmentId: string) {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  return useQuery({
    queryKey: ['lab-work-order', projectId, departmentId, labSection, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId || !departmentId) throw new Error('Laboratory and department required');
      const labLabels = await getDepartmentLabels(scope.orgId);

      const { data: project, error: projectError } = await supabase
        .from('projects')
        .select('id, code, title, client:clients(name)')
        .eq('organization_id', scope.orgId)
        .eq('id', projectId)
        .single();

      if (projectError) throw projectError;

      const samples = await readReportPages((from, to) => supabase
        .from('samples').select('id, sample_id, field_id, matrix, collection_date, location, status', { count: 'exact' })
        .eq('organization_id', scope.orgId!).eq('project_id', projectId)
        .order('sample_id').order('id').range(from, to));
      if (!samples.length) return null;

      const sampleIds = samples.map(s => s.id);

      const results = await readReportIdBatches(sampleIds, (ids, from, to) => supabase
        .from('results')
        .select(`
          id,
          sample_id,
          status,
          entered_value,
          parameter_config:parameter_configs(
            id,
            mdl,
            loq,
            canonical_unit,
            parameter:parameters(id, name, abbreviation, lab_section, department_id, analyte_group)
          )
        `, { count: 'exact' })
        .eq('organization_id', scope.orgId!).in('sample_id', ids)
        .order('id').range(from, to));

      const labResults = results?.filter(r => {
        const parameter=r.parameter_config?.parameter;
        return !!parameter && matchesDepartment(parameter,departmentId,labSection);
      }) || [];

      const uniqueParams = new Map<string, { name: string; abbreviation: string; unit: string; mdl: number; analyteGroup: string }>();
      labResults.forEach(r => {
        const param = r.parameter_config?.parameter;
        const config = r.parameter_config;
        if (param && config && !uniqueParams.has(param.id)) {
          uniqueParams.set(param.id, {
            name: param.name,
            abbreviation: param.abbreviation,
            unit: config.canonical_unit,
            mdl: config.mdl,
            analyteGroup: param.analyte_group,
          });
        }
      });

      const sampleRows = samples.map(sample => {
        const sampleLabResults = labResults.filter(r => r.sample_id === sample.id);
        const parameters = sampleLabResults.map(r => ({
          parameterId: r.parameter_config?.parameter?.id || '',
          abbreviation: r.parameter_config?.parameter?.abbreviation || '',
          status: r.status,
          hasValue: r.entered_value !== null && r.entered_value !== '',
        }));

        return {
          sampleId: sample.id,
          labId: sample.sample_id,
          fieldId: sample.field_id,
          matrix: sample.matrix,
          collectionDate: sample.collection_date,
          location: sample.location,
          sampleStatus: sample.status,
          parameters,
          totalTests: parameters.length,
          completedTests: parameters.filter(p => p.hasValue).length,
        };
      }).filter(s => s.totalTests > 0);

      return {
        project: {
          id: project.id,
          code: project.code,
          title: project.title,
          clientName: (project.client as { name: string } | null)?.name || 'Unknown',
        },
        labSection,
        labLabel: labLabels[`department:${departmentId}`] || 'Unavailable department',
        generatedAt: new Date().toISOString(),
        parameters: Array.from(uniqueParams.values()),
        samples: sampleRows,
        totalSamples: sampleRows.length,
        totalTests: sampleRows.reduce((sum, s) => sum + s.totalTests, 0),
      };
    },
    enabled: !!projectId && !!departmentId && scope.enabled,
  });
}
