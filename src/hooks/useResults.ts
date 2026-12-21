import {parseDraftWarningMap,type ExplainedSubmissionItem} from '@/lib/submissionWarnings';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Database } from '@/integrations/supabase/types';
import { useAuth } from '@/hooks/useAuth';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { DraftSaveError, draftSaveErrorMessage, UNCONFIRMED_DRAFT_SAVE } from '@/lib/draftSaveError';

type ResultInsert = Database['public']['Tables']['results']['Insert'];
type ResultUpdate = Database['public']['Tables']['results']['Update'];

export interface Result {
  id: string;
  sample_id: string;
  parameter_config_id: string;
  entered_value: string | null;
  entered_unit: string | null;
  canonical_value: number | null;
  canonical_unit: string | null;
  is_below_mdl: boolean | null;
  qualifier?: string | null;
  is_calculated: boolean;
  status: string;
  entered_by: string | null;
  entered_at: string | null;
  draft_edit_reason?: string | null;
  draft_edit_number?: number;
  draft_handover_history?: unknown;
  analysis_date?: string | null;
  batch_id?: string | null;
  instrument_id?: string | null;
  analyst_notes: string | null;
  rejection_reason: string | null;
  rejected_at: string | null;
  rejected_by: string | null;
  created_at: string;
  updated_at: string;
  parameter_config?: {
    id: string;
    parameter_id: string;
    matrix: string;
    mdl: number;
    loq: number;
    canonical_unit: string;
    decimal_places: number;
    significant_figures?: number | null;
    report_below_mdl_as?: string | null;
    allowed_units?: string[] | null;
    report_below_loq_as?: string | null;
    loq_reporting_reference?: string | null;
    method?: { code: string } | null;
    parameter?: {
      id: string;
      name: string;
      abbreviation: string;
      lab_section: string;
      department_id?: string | null;
      analyte_group: string;
    };
  };
}

const RESULT_READ_COLUMNS = `
  *,
  parameter_config:parameter_configs(
    id, parameter_id, matrix, mdl, loq, canonical_unit, decimal_places, significant_figures, allowed_units, report_below_mdl_as, report_below_loq_as, loq_reporting_reference, method:methods(code),
    parameter:parameters(id, name, abbreviation, lab_section, department_id, analyte_group)
  )
` as const;

export function useResultsBySample(sampleId: string) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['results', 'sample', sampleId, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId || !sampleId) throw new Error('Laboratory and sample are required.');
      const data = await readReportPages((from, to) => supabase
        .from('results').select(RESULT_READ_COLUMNS, { count: 'exact' })
        .eq('organization_id', scope.orgId!).eq('sample_id', sampleId)
        .order('id').range(from, to));
      return data as Result[];
    },
    enabled: !!sampleId && scope.enabled,
  });
}

export function useResultsByProject(projectId: string) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['results', 'project', projectId, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId || !projectId) throw new Error('Laboratory and project are required.');
      const samples = await readReportPages((from, to) => supabase
        .from('samples').select('id', { count: 'exact' })
        .eq('organization_id', scope.orgId!).eq('project_id', projectId).neq('status','cancelled')
        .order('id').range(from, to));
      const ids = samples.map(s => s.id);
      const results: Result[] = [];
      for (let i = 0; i < ids.length; i += 50) {
        const page = await readReportPages((from, to) => supabase
          .from('results').select(RESULT_READ_COLUMNS, { count: 'exact' })
          .eq('organization_id', scope.orgId!).in('sample_id', ids.slice(i, i + 50))
          .order('id').range(from, to));
        results.push(...page as Result[]);
      }
      return results;
    },
    enabled: !!projectId && scope.enabled,
  });
}

export function useCreateResult() {
  const queryClient = useQueryClient();
  const { profile } = useAuth();

  return useMutation({
    mutationFn: async (result: ResultInsert) => {
      const { data, error } = await supabase
        .from('results')
        .insert({ ...result, organization_id: profile?.organization_id })
        .select()
        .single();

      if (error) throw error;
      return data;
    },
    onSuccess: (data) => {
      queryClient.invalidateQueries({ queryKey: ['results'] });
      queryClient.invalidateQueries({ queryKey: ['samples'] });
      queryClient.invalidateQueries({ queryKey: ['sample'] });
      queryClient.invalidateQueries({ queryKey: ['dashboard-exact-counts'] });
      queryClient.invalidateQueries({ queryKey: ['all-validations'] });
      queryClient.invalidateQueries({ queryKey: ['duplicate-qc'] });
      queryClient.invalidateQueries({ queryKey: ['results', 'sample', data.sample_id] });
    },
  });
}

export function useCreateResultsBatch() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();

  return useMutation({
    retry: false,
    mutationFn: async (results: ResultInsert[]) => {
      const { userId, orgId } = await requireCommercialIdentity(scope);
      const pair = (r: {sample_id: string; parameter_config_id: string}) =>
        JSON.stringify([r.sample_id, r.parameter_config_id]);
      const requested = new Set(results.map(pair));
      if (!results.length || requested.size !== results.length) {
        throw new Error('Choose distinct sample and parameter assignments.');
      }
      const { data, error } = await supabase.from('results')
        .insert(results.map(result => ({
          ...result, entered_by: userId, organization_id: orgId,
        }))).select();
      if (error) throw error;
      const received = new Set((data ?? []).map(pair));
      if (!data || data.length !== requested.size || received.size !== requested.size ||
          data.some(row => !row.id || row.organization_id !== orgId || row.entered_by !== userId) ||
          [...requested].some(key => !received.has(key))) {
        throw new Error('Assignment outcome could not be confirmed. Refresh before retrying.');
      }
      await requireCommercialIdentity(scope);
      return data;
    },
    onSettled: () => {
      for (const key of ['results','samples','sample','dashboard-exact-counts','all-validations','duplicate-qc']) {
        queryClient.invalidateQueries({ queryKey: [key] });
      }
    },
  });
}

export function useUpdateResult() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async ({ id, ...updates }: { id: string } & ResultUpdate) => {
      const { data, error } = await supabase
        .from('results')
        .update(updates)
        .eq('id', id)
        .select()
        .single();

      if (error) throw error;
      return data;
    },
    onSuccess: (data) => {
      queryClient.invalidateQueries({ queryKey: ['results'] });
      queryClient.invalidateQueries({ queryKey: ['samples'] });
      queryClient.invalidateQueries({ queryKey: ['sample'] });
      queryClient.invalidateQueries({ queryKey: ['dashboard-exact-counts'] });
      queryClient.invalidateQueries({ queryKey: ['all-validations'] });
      queryClient.invalidateQueries({ queryKey: ['duplicate-qc'] });
      queryClient.invalidateQueries({ queryKey: ['results', 'sample', data.sample_id] });
    },
  });
}

export function useUpdateResultsBatch() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async (updates: Array<{ id: string; requireDraft?: boolean } & ResultUpdate>) => {
      const results = await Promise.all(
        updates.map(async ({ id, requireDraft, ...update }) => {
          let query = supabase.from('results').update(update).eq('id', id);
          if (requireDraft) query = query.eq('status', 'draft');
          const { data, error } = await query
            .select()
            .single();

          if (error) throw error;
          return data;
        })
      );
      return results;
    },
    onSettled: () => {
      queryClient.invalidateQueries({ queryKey: ['results'] });
      queryClient.invalidateQueries({ queryKey: ['samples'] });
      queryClient.invalidateQueries({ queryKey: ['sample'] });
      queryClient.invalidateQueries({ queryKey: ['dashboard-exact-counts'] });
      queryClient.invalidateQueries({ queryKey: ['all-validations'] });
      queryClient.invalidateQueries({ queryKey: ['duplicate-qc'] });
      queryClient.invalidateQueries({ queryKey: ['lab-work-order'] });
      // Invalidate even after a partially failed legacy transition batch
      queryClient.invalidateQueries({ queryKey: ['sample-progress'] });
      queryClient.invalidateQueries({ queryKey: ['project-samples-progress'] });
    },
  });
}

type DraftResultUpdate = Pick<ResultUpdate, 'entered_value' | 'entered_unit' | 'canonical_value' |
  'canonical_unit' | 'qualifier' | 'is_below_mdl' | 'analyst_notes' | 'analysis_date' | 'batch_id' | 'instrument_id' | 'draft_edit_reason'> & {
  id: string;
  expectedUpdatedAt: string;
};

/** One transaction for measured draft saves/imports. Workflow transitions use their existing path. */
export function useSaveDraftResults(projectId: string) {
  const queryClient = useQueryClient();
  const { user, profile } = useAuth();
  return useMutation({
    retry: false,
    mutationFn: async (updates: DraftResultUpdate[]) => {
      if (!projectId || !user || profile?.id !== user.id || !profile.organization_id) {
        throw new DraftSaveError('Laboratory login required. Nothing was submitted.');
      }
      if (updates.length === 0 || updates.length > 5000) throw new DraftSaveError('Select 1 to 5000 results. Nothing was submitted.');
      const payload = updates.map(({ id, expectedUpdatedAt, ...patch }) => {
        if (!expectedUpdatedAt) throw new DraftSaveError('Missing edit version. Review the result before retrying. Nothing was submitted.');
        return { id, expectedUpdatedAt, patch };
      });
      try {
        const { data, error } = await supabase.rpc('save_draft_results_for_actor', {
          _expected_actor: user.id, _expected_lab: profile.organization_id,
          _project_id: projectId, _updates: payload,
        });
        if (error) throw error;
        if (data !== updates.length) throw new DraftSaveError(UNCONFIRMED_DRAFT_SAVE);
        return data;
      } catch(error) {
        throw new DraftSaveError(draftSaveErrorMessage(error));
      }
    },
    // Await active read refreshes before dropping staged UI values. A failed
    // read is not a second mutation; the result-entry view reports unavailable data.
    onSettled: async () => {
      await Promise.all(["results","samples","sample","dashboard-exact-counts","all-validations","duplicate-qc","sample-progress","project-samples-progress","releasable-projects","project-report"].map(key=>queryClient.invalidateQueries({queryKey:[key]})));
    },
  });
}

/** Version-bound, own-result submission. The RPC commits the entire selection or none. */
export async function readDraftSubmissionWarnings(actor:string,lab:string,project:string,department:string,ids:string[]) {
  const {data,error}=await supabase.rpc('read_draft_submission_warnings_for_actor',{
    _expected_actor:actor,_expected_lab:lab,_project_id:project,_department_id:department,_result_ids:ids,
  });
  if(error)throw error;
  return parseDraftWarningMap(data,ids);
}
export function useSubmitDraftResults(projectId:string,departmentId:string) {
  const queryClient=useQueryClient();
  const {user,profile,isAnalyst}=useAuth();
  return useMutation({
    mutationFn:async (items:ExplainedSubmissionItem[])=>{
      if (!projectId || !departmentId || !user || profile?.id!==user.id || !profile.organization_id || !isAnalyst)
        throw new Error('Assigned analyst login required');
      if (!items.length || items.length>5000 || items.some(item=>!item.expectedUpdatedAt))
        throw new Error('Reload the selected draft results before submitting');
      const {data,error}=await supabase.rpc('submit_draft_results_for_actor',{
        _expected_actor:user.id,_expected_lab:profile.organization_id,_project_id:projectId,_department_id:departmentId,_items:items,
      });
      if (error) throw error;
      if (data!==items.length) throw new Error('Submission acknowledgement is incomplete');
      return data;
    },
    onSettled:()=>{
      for(const key of ['results','samples','sample','dashboard-exact-counts','sample-progress','project-samples-progress','lab-work-order','review-queue','releasable-projects','project-report','all-validations','duplicate-qc'])
        void queryClient.invalidateQueries({queryKey:[key]});
    },
  });
}

