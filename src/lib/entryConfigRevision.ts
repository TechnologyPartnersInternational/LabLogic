import type { ParameterConfigWithRelations } from '@/hooks/useParameterConfigs';

/** Capture the same visible configuration in manual entry and spreadsheet preview.
 *  A changed unit, method, limit or analyte identity must not silently reinterpret an edit.
 *  This is a client preflight; server result-revision and workflow checks remain authoritative.
 */
export function entryConfigRevision(c:ParameterConfigWithRelations):string{
  return JSON.stringify([
    c.updated_at,c.parameter_id,c.matrix,c.method_id,c.canonical_unit,c.allowed_units,c.mdl,c.loq,c.min_value,c.max_value,
    c.decimal_places,c.significant_figures,c.report_below_mdl_as,c.report_below_loq_as,c.loq_reporting_reference,c.parameter?.result_type,c.parameter?.abbreviation,c.parameter?.name,
    c.parameter?.department_id,c.parameter?.analyte_group,c.parameter?.lab_section,c.method?.code,c.method?.name,
  ]);
}
