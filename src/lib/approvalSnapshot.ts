import { readReportingPrecision, readSignificantFigures, readBelowMdlConvention, readBelowLoqPolicy } from '../../supabase/functions/_shared/reportingPrecision';
type ApprovalIdentity = { id: string; sample_id: string; parameter_config_id: string; approved_at: string | null; approved_by: string | null };
type Snapshot = { result_id: string; sample_id: string; organization_id: string; approved_at: string; approved_by: string; approver_name: string | null; metadata: unknown; analytical_value: unknown };

function record(value: unknown) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid approval snapshot payload');
  return value as Record<string, unknown>;
}

function requiredString(value: unknown) {
  if (typeof value !== 'string' || !value.trim()) throw new Error('Missing approval snapshot metadata');
  return value;
}

function nullableString(value: unknown): string | null {
  if (value === null) return null;
  if (typeof value !== 'string') throw new Error('Invalid approval snapshot text');
  return value;
}

function finite(value: unknown) {
  if (typeof value !== 'number' || !Number.isFinite(value)) throw new Error('Invalid approval snapshot number');
  return value;
}

function readAllowedUnits(value: unknown): string[] | undefined {
  if (value === undefined) return undefined;
  if (!Array.isArray(value) || value.some(u => typeof u !== 'string' || !u.trim())) throw new Error('Invalid approval snapshot allowed units');
  return [...value];
}

function nullableFinite(value: unknown): number | null {
  return value === null ? null : finite(value);
}

function nullableBoolean(value: unknown): boolean | null {
  if (value === null) return null;
  if (typeof value !== 'boolean') throw new Error('Invalid approval snapshot flag');
  return value;
}

/** Match the exact approval event, not the latest catalog values or a previous revision. */
export function readApprovalSnapshot(snapshots: readonly Snapshot[], row: ApprovalIdentity, organizationId: string) {
  if (!Array.isArray(snapshots)) throw new Error('Approval snapshot query incomplete');
  if (!snapshots.length) return null;
  const matches = snapshots.filter(s => s.approved_at === row.approved_at);
  if (matches.length !== 1) throw new Error('Current approval snapshot cannot be identified');
  const s = matches[0];
  if (!row.approved_at || !row.approved_by || s.approved_by !== row.approved_by ||
      s.result_id !== row.id || s.sample_id !== row.sample_id || s.organization_id !== organizationId) {
    throw new Error('Approval snapshot identity mismatch');
  }
  const m = record(s.metadata);
  const v = record(s.analytical_value);
  if (m.parameter_config_id !== row.parameter_config_id) throw new Error('Approval snapshot configuration mismatch');
  const mdl = finite(m.mdl);
  const loq = finite(m.loq);
  if (mdl < 0 || loq < mdl) throw new Error('Invalid approval snapshot limits');
  return {
    metadata: {
      canonical_unit: requiredString(m.canonical_unit), mdl, loq,
      allowed_units: readAllowedUnits(m.allowed_units),
      ...readBelowLoqPolicy(m.report_below_loq_as,m.loq_reporting_reference),
      decimal_places: readReportingPrecision(m.decimal_places), significant_figures: readSignificantFigures(m.significant_figures), report_below_mdl_as: readBelowMdlConvention(m.report_below_mdl_as),
      parameter_name: requiredString(m.parameter_name), parameter_abbr: requiredString(m.parameter_abbr),
      lab_section: requiredString(m.lab_section), analyte_group: requiredString(m.analyte_group),
      method_code: requiredString(m.method_code),
    },
    value: {
      entered_value: nullableString(v.entered_value), entered_unit: nullableString(v.entered_unit),
      canonical_value: nullableFinite(v.canonical_value), canonical_unit: nullableString(v.canonical_unit),
      qualifier: nullableString(v.qualifier), is_below_mdl: nullableBoolean(v.is_below_mdl),
    },
    approver_name: nullableString(s.approver_name),
  };
}
