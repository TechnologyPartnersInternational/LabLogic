import { verifiedConvertedEntry, verifiedSameUnitPoint } from '../../supabase/functions/_shared/entryUnits';
import { formatBelowMdlValue, formatBelowLoqValue, formatQuantifiedValue, type ReportingSettings } from '../../supabase/functions/_shared/reportingPrecision';
export type ReportValue = {
  entered_value: string | null;
  entered_unit: string | null;
  canonical_value: number | null;
  canonical_unit: string | null;
  qualifier: string | null;
  is_below_mdl: boolean | null;
  is_calculated?: boolean | null;
};

const unitKey = (unit: string | null) => (unit ?? '').normalize('NFKC').replace(/[µμ]/g, 'u').replace(/\s/g, '');
export function assertReportUnit(recorded: string | null, configured: string | null): string {
  if (!recorded || !configured || !unitKey(recorded) || unitKey(recorded) !== unitKey(configured)) {
    throw new Error('Recorded reporting unit differs from the configured unit; verify analytical metadata before export');
  }
  return recorded;
}

const numeric = /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i;
const countNotation = /^([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*[x×]\s*10\s*\^\s*([+-]?\d+)$/i;
function finiteNumber(text: string): boolean {
  const count = countNotation.exec(text);
  return numeric.test(text) ? Number.isFinite(Number(text)) : !!count && Number.isFinite(Number(count[1]) * 10 ** Number(count[2]));
}

/** Render the recorded reporting basis without silently substituting today's limits. */
export function formatReportValue(result: ReportValue, settings?: ReportingSettings): string {
  const text = result.entered_value?.trim() ?? '';
  const qualifier = result.qualifier?.trim() ?? '';
  const unit = unitKey(result.canonical_unit);
  const enteredUnit = unitKey(result.entered_unit);
  if (!text || !unit || !enteredUnit) throw new Error('Result is missing its recorded value or reporting unit');
  const sameUnit = unit === enteredUnit;
  const canonicalText = result.canonical_value === null ? null : String(result.canonical_value);
  const converted=!sameUnit&&verifiedConvertedEntry(text,result.entered_unit!,result.canonical_unit!,canonicalText)&&Array.isArray(settings?.allowed_units)&&settings.allowed_units.includes(result.entered_unit);
  const bound = /^([<>])\s*(.+)$/.exec(text);
  if (bound) {
    if (!sameUnit || !finiteNumber(bound[2].trim()) || (qualifier && qualifier !== bound[1]) || (result.is_below_mdl && bound[1] === '>')) {
      throw new Error('Qualified reporting limit cannot be verified in the report unit');
    }
    return text;
  }
  if (qualifier === '<' || qualifier === '>') throw new Error('Recorded reporting limit is missing');
  if (/^ND$/i.test(text)) {
    if (!sameUnit || (qualifier && !['ND', 'non_detect'].includes(qualifier))) throw new Error('Non-detect reporting basis cannot be verified');
    return 'ND';
  }
  if (['ND', 'non_detect'].includes(qualifier)) throw new Error('Non-detect qualifier conflicts with the recorded value');
  if (qualifier === 'Nil') {
    if (!sameUnit || !/^nil$/i.test(text) || result.canonical_value !== null || result.is_below_mdl !== false) throw new Error('Qualitative Nil must not carry a numeric or detection-limit substitution');
    return text;
  }
  if (result.is_below_mdl || qualifier === 'below_mdl') {
    if ((!sameUnit&&!converted) || !finiteNumber(text) || qualifier === 'below_loq') throw new Error('Below-MDL result cannot be verified');
    return formatBelowMdlValue(sameUnit?text:canonicalText!, canonicalText, settings, converted || (sameUnit && verifiedSameUnitPoint(text,result.canonical_unit!,canonicalText)));
  }
  if (qualifier === 'below_loq') {
    if ((!sameUnit&&!converted) || !finiteNumber(text)) throw new Error('Below-LOQ result cannot be verified');
    return formatBelowLoqValue(canonicalText,settings,converted || (sameUnit && verifiedSameUnitPoint(text,result.canonical_unit!,canonicalText)));
  }
  // The database preserves exact calculated decimal text (up to nine fractional
  // digits). The JSON numeric projection is only a consistency check; use the
  // authoritative saved text for reporting rather than binary re-rounding.
  if (result.is_calculated === true && sameUnit && !qualifier && numeric.test(text)) {
    if (result.canonical_value === null || !Number.isFinite(Number(text)) || Number(text) !== result.canonical_value)
      throw new Error('Stored calculation value and canonical evidence differ');
    return formatQuantifiedValue(text, text, settings);
  }
  if (sameUnit) return !qualifier && finiteNumber(text) ? formatQuantifiedValue(text, canonicalText, settings) : text;
  if ((Array.isArray(settings?.allowed_units)&&!converted) || qualifier || !finiteNumber(text) || result.canonical_value === null || !Number.isFinite(result.canonical_value)) {
    throw new Error('Result cannot be represented in the report unit');
  }
  return formatQuantifiedValue(String(result.canonical_value), canonicalText, settings);
}

/** Preview of current configuration only; the saved value remains untouched. */
export function currentReportingPreview(result: ReportValue, settings: ReportingSettings): string | null {
  // Report conventions and approved unit conversions apply even without a rounding policy.
  if (!result.entered_value?.trim()) return null;
  try { return formatReportValue(result, settings); } catch { return null; }
}
