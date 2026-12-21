import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { reportReadScope } from '@/lib/reportRefreshScope';
import { readReportPages, summarizeReport, legacyWorkingCopyAllowed } from '@/lib/reportIntegrity';
import { readReleaseEvidence } from '@/lib/releaseEvidence';
import { assertReportUnit, formatReportValue } from '@/lib/reportValue';
import { readApprovalSnapshot } from '@/lib/approvalSnapshot';
import { workingCopyParameterLabel } from '@/lib/workingCopyParameterLabel';

async function loadReleaseEvidence(projectId: string, actor: string, lab: string) {
  const { data, error } = await supabase.rpc('get_project_release_readiness_for_actor', {
    _expected_actor: actor, _expected_lab: lab, _project_id: projectId,
  });
  if (error) throw error;
  if (!data || typeof data !== 'object' || Array.isArray(data) || data.actor_id !== actor ||
      data.organization_id !== lab || data.project_id !== projectId) throw new Error('Release readiness identity changed');
  return readReleaseEvidence(data);
}

export interface ApprovedResultData {
  id: string;
  sample_id: string;
  sample_name: string;
  field_id: string | null;
  matrix: string;
  depth: string | null;
  collection_date: string;
  location: string | null;
  entered_value: string | null;
  report_value: string;
  canonical_value: number | null;
  canonical_unit: string | null;
  is_below_mdl: boolean | null;
  parameter_name: string;
  parameter_abbr: string;
  lab_section: string;
  analyte_group: string;
  mdl: number;
  loq: number;
  method_code: string;
  approved_at: string | null;
  approved_by: string | null;
  approval_metadata_source?: 'snapshot' | 'legacy_live';
  approver_name?: string | null;
}

export interface ProjectReportData {
  project: {
    id: string;
    code: string;
    title: string;
    location: string | null;
    sample_collection_date: string | null;
    sample_receipt_date: string | null;
    analysis_start_date: string | null;
    analysis_end_date: string | null;
    results_issued_date: string | null;
    released_by_name?: string | null;
    regulatory_program: string | null;
    tat: string | null;
  };
  client: {
    name: string;
    address: string | null;
    contact_name: string | null;
    email: string | null;
  };
  samples: Array<{
    id: string;
    sample_id: string;
    field_id: string | null;
    matrix: string;
    depth: string | null;
    location: string | null;
    collection_date: string;
    status: string;
  }>;
  results: ApprovedResultData[];
  summary: {
    totalSamples: number;
    approvedResults: number;
    pendingResults: number;
    allApproved: boolean;
    /** Read-only recovery for fully released legacy measured records. Not release eligibility. */
    legacyWorkingCopy?: boolean;
  };
}

export function useProjectReportData(projectId: string) {
  const { user, profile, roles, loading } = useAuth();
  const { orgId, userId, roleKey, enabled } = reportReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['project-report', projectId, orgId, userId, roleKey],
    queryFn: async (): Promise<ProjectReportData | null> => {
      if (!projectId || !orgId || !userId || !enabled) return null;

      // Fetch project with client info
      const { data: project, error: projectError } = await supabase
        .from('projects')
        .select(`
          id, code, title, location, status, released_at,
          sample_collection_date, sample_receipt_date, 
          analysis_start_date, analysis_end_date, results_issued_date, released_by_name,
          regulatory_program, tat,
          client:clients(name, address, contact_name, email)
        `)
        .eq('id', projectId)
        .eq('organization_id', orgId)
        .single();

      if (projectError) throw projectError;
      const evidence = await loadReleaseEvidence(projectId, userId, orgId);

      // Fetch samples
      const samples = await readReportPages((from, to) => supabase
        .from('samples')
        .select('id, sample_id, field_id, matrix, depth, location, collection_date, status', { count: 'exact' })
        .eq('project_id', projectId)
        .eq('organization_id', orgId).neq('status','cancelled')
        .order('sample_id').order('id')
        .range(from, to));

      const sampleIds = samples?.map(s => s.id) || [];
      if (sampleIds.length !== evidence.totalSamples) throw new Error('Complete project samples unavailable; retry');
      if (sampleIds.length === 0) {
        return {
          project: {
            id: project.id,
            code: project.code,
            title: project.title,
            location: project.location,
            sample_collection_date: project.sample_collection_date,
            sample_receipt_date: project.sample_receipt_date,
            analysis_start_date: project.analysis_start_date,
            analysis_end_date: project.analysis_end_date,
            results_issued_date: project.results_issued_date,
            released_by_name: project.released_by_name,
            regulatory_program: project.regulatory_program,
            tat: project.tat,
          },
          client: project.client as ProjectReportData['client'],
          samples: samples || [],
          results: [],
          summary: {
            totalSamples: 0,
            approvedResults: 0,
            pendingResults: 0,
            allApproved: false,
          },
        };
      }

      // Fetch all results with parameter config and method info
      const loadResultChunk = (ids: string[]) => readReportPages((from, to) => supabase
        .from('results')
        .select(`
          id,
          sample_id,
          entered_value,
          entered_unit,
          qualifier,
          canonical_value,
          canonical_unit,
          is_below_mdl,
          is_calculated,
          calculation_provenance_id,
          status,
          approved_at,
          approved_by,
          parameter_config_id,
          approval_snapshots:result_approval_snapshots(result_id, organization_id, sample_id, approved_at, approved_by, approver_name, metadata, analytical_value),
          parameter_config:parameter_configs(
            matrix,
            mdl,
            loq,
            canonical_unit,
            decimal_places,
            significant_figures,
            allowed_units,
            report_below_mdl_as,
            report_below_loq_as,
            loq_reporting_reference,
            method:methods(code),
            parameter:parameters(name, abbreviation, lab_section, analyte_group)
          )
        `, { count: 'exact' })
        .eq('organization_id', orgId)
        .in('sample_id', ids)
        .order('id').range(from, to));
      const results: Awaited<ReturnType<typeof loadResultChunk>> = [];
      for (let i = 0; i < sampleIds.length; i += 50) {
        results.push(...await loadResultChunk(sampleIds.slice(i, i + 50)));
      }

      // Create sample lookup
      const sampleMap = new Map(samples?.map(s => [s.id, s]) || []);

      // Transform results
      const transformedResults: ApprovedResultData[] = (results || [])
        .filter(r => r.status === 'approved')
        .map(r => {
          const sample = sampleMap.get(r.sample_id);
          if (!sample) throw new Error('Approved result is missing its sample');
          const snapshot = readApprovalSnapshot(r.approval_snapshots, r, orgId);
          const config = r.parameter_config;
          // Legacy approvals remain available only as explicitly unverified working copies.
          const metadata = snapshot?.metadata ?? (() => {
            if (!config?.parameter || !config.method || config.mdl == null || config.loq == null) {
              throw new Error('Legacy approved result is missing its parameter, method or limits');
            }
            return {
              canonical_unit: config.canonical_unit, mdl: config.mdl, loq: config.loq,
              decimal_places: config.decimal_places, significant_figures: config.significant_figures, allowed_units: config.allowed_units ?? undefined, report_below_mdl_as: config.report_below_mdl_as,
              report_below_loq_as:config.report_below_loq_as,loq_reporting_reference:config.loq_reporting_reference,
              parameter_name: config.parameter.name, parameter_abbr: config.parameter.abbreviation,
              lab_section: config.parameter.lab_section, analyte_group: config.parameter.analyte_group,
              method_code: config.method.code,
            };
          })();
          const value = snapshot?.value ?? r;
          const reportUnit = assertReportUnit(value.canonical_unit, metadata.canonical_unit);
          const reportValue = formatReportValue({...value, is_calculated:r.is_calculated}, metadata) + (r.is_calculated ? ' (calculated)' : '');
          return {
            id: r.id,
            sample_id: r.sample_id,
            sample_name: sample?.sample_id || '',
            field_id: sample?.field_id || null,
            matrix: sample?.matrix || '',
            depth: sample?.depth || null,
            collection_date: sample?.collection_date || '',
            location: sample?.location || null,
            entered_value: value.entered_value,
            report_value: reportValue,
            canonical_value: value.canonical_value,
            canonical_unit: reportUnit,
            is_below_mdl: value.is_below_mdl,
            parameter_name: metadata.parameter_name,
            parameter_abbr: workingCopyParameterLabel(metadata.parameter_abbr, r.is_calculated),
            lab_section: metadata.lab_section,
            analyte_group: metadata.analyte_group,
            mdl: metadata.mdl,
            loq: metadata.loq,
            method_code: metadata.method_code,
            approved_at: r.approved_at,
            approved_by: r.approved_by,
            approval_metadata_source: snapshot ? 'snapshot' : 'legacy_live',
            approver_name: snapshot?.approver_name ?? null,
          };
        });

      const visible = summarizeReport(samples, results);
      if (results.length !== evidence.totalResults || visible.approvedResults !== evidence.approvedResults)
        throw new Error('Complete project results unavailable or changed; retry');
      const summary = { totalSamples: evidence.totalSamples, approvedResults: evidence.approvedResults,
        pendingResults: evidence.pendingResults, allApproved: evidence.allApproved && visible.allApproved,
        legacyWorkingCopy: legacyWorkingCopyAllowed(project, evidence, samples, results) };

      return {
        project: {
          id: project.id,
          code: project.code,
          title: project.title,
          location: project.location,
          sample_collection_date: project.sample_collection_date,
          sample_receipt_date: project.sample_receipt_date,
          analysis_start_date: project.analysis_start_date,
          analysis_end_date: project.analysis_end_date,
          results_issued_date: project.results_issued_date,
            released_by_name: project.released_by_name,
          regulatory_program: project.regulatory_program,
          tat: project.tat,
        },
        client: project.client as ProjectReportData['client'],
        samples: samples || [],
        results: transformedResults,
        summary,
      };
    },
    enabled: !!projectId && enabled,
    refetchInterval: enabled && projectId ? 30000 : false,
  });
}

// Active projects, with readiness derived from all visible analytical rows.
export function useReleasableProjects() {
  const { user, profile, roles, loading } = useAuth();
  const { orgId, userId, roleKey, enabled } = reportReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['releasable-projects', orgId, userId, roleKey],
    enabled,
    refetchInterval: enabled ? 30000 : false,
    queryFn: async () => {
      if (!orgId || !userId || !enabled) throw new Error('Laboratory reporting access required');
      const projects = await readReportPages((from, to) => supabase
        .from('projects')
        .select('id, code, title, status, results_issued_date, client:clients(name)', { count: 'exact' })
        .eq('organization_id', orgId)
        .eq('status', 'active')
        .order('code').order('id').range(from, to));
      const projectsWithStatus = [];
      for (const project of projects) {
        const readiness = await loadReleaseEvidence(project.id, userId, orgId);
        projectsWithStatus.push({ ...project, ...readiness });
      }
      return projectsWithStatus;
    },
  });
}
