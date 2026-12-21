/** Reporting only: never round a saved measurement, intermediate or detection limit.
 * Decimal ties are rounded away from zero, using decimal digits rather than
 * binary floating point. Legacy records without settings retain their text.
 */
export type ReportingSettings = { decimal_places?: unknown; significant_figures?: unknown; report_below_mdl_as?: unknown; allowed_units?:unknown; report_below_loq_as?:unknown; loq_reporting_reference?:unknown; mdl?:unknown; loq?:unknown };
export function readReportingPrecision(value: unknown): number | undefined {
  if (value == null) return undefined;
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 0 || value > 10) {
    throw new Error('Invalid recorded reporting precision');
  }
  return value;
}
export function readBelowMdlConvention(value: unknown): '<MDL' | 'ND' | 'value' {
  if (value == null) return '<MDL';
  if (value === '<MDL' || value === 'ND' || value === 'value') return value;
  throw new Error('Invalid recorded below-MDL convention');
}
export function formatConfiguredDecimal(raw: string, places: number): string {
  if (readReportingPrecision(places) === undefined) throw new Error('Missing reporting precision');
  const match = /^([+-]?)(\d*)(?:\.(\d*))?(?:e([+-]?\d+))?$/i.exec(raw);
  const n = Number(raw);
  if (raw.length > 256 || !match || !(match[2] || match[3]) || !Number.isFinite(n)) throw new Error('Invalid recorded decimal');
  const fraction = match[3] ?? '';
  const exponent = Number(match[4] ?? '0');
  if (!Number.isSafeInteger(exponent) || Math.abs(exponent) > 400) throw new Error('Invalid recorded decimal exponent');
  const magnitude = BigInt((match[2] + fraction) || '0');
  if (n === 0 && magnitude !== 0n) throw new Error('Recorded decimal underflow');
  const shift = exponent - fraction.length + places;
  const divisor = shift < 0 ? 10n ** BigInt(-shift) : 1n;
  const rounded = shift >= 0 ? magnitude * 10n ** BigInt(shift) : magnitude / divisor + (2n * (magnitude % divisor) >= divisor ? 1n : 0n);
  const digits = rounded.toString().padStart(places + 1, '0');
  const sign = match[1] === '-' && rounded !== 0n ? '-' : '';
  const formatted = sign + (places ? digits.slice(0, -places) + '.' + digits.slice(-places) : digits);
  // Do not turn a quantified nonzero value into an unqualified reported zero.
  return rounded === 0n && magnitude !== 0n ? formatted + ' (rounded from ' + String(n) + ')' : formatted;
}
export function readSignificantFigures(value: unknown): number | undefined {
  if (value == null) return undefined;
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 1 || value > 15) {
    throw new Error('Invalid recorded significant figures');
  }
  return value;
}

/** Round decimal digits only for display; use exponent notation when an integer
 * would hide the number of significant figures. Canonical units stay unchanged. */
export function formatConfiguredSignificant(raw: string, figures: number): string {
  if (readSignificantFigures(figures) === undefined) throw new Error('Missing significant figures');
  const match = /^([+-]?)(\d*)(?:\.(\d*))?(?:e([+-]?\d+))?$/i.exec(raw);
  const n = Number(raw);
  if (raw.length > 256 || !match || !(match[2] || match[3]) || !Number.isFinite(n)) throw new Error('Invalid recorded decimal');
  const fraction = match[3] ?? '';
  const exponent = Number(match[4] ?? '0');
  if (!Number.isSafeInteger(exponent) || Math.abs(exponent) > 400) throw new Error('Invalid recorded decimal exponent');
  const digits = (match[2] + fraction).replace(/^0+/, '');
  if (!digits) return figures === 1 ? '0' : '0.' + '0'.repeat(figures - 1);
  if (n === 0) throw new Error('Recorded decimal underflow');
  let power = exponent - fraction.length + digits.length - 1;
  let rounded = digits.slice(0, figures).padEnd(figures, '0');
  if (digits.length > figures && digits[figures] >= '5') {
    rounded = (BigInt(rounded) + 1n).toString().padStart(figures, '0');
    if (rounded.length > figures) { rounded = rounded.slice(0, figures); power++; }
  }
  const sign = match[1] === '-' ? '-' : '';
  if (power >= figures || power < -6 || (power === figures - 1 && rounded.endsWith('0'))) {
    return sign + rounded[0] + (figures > 1 ? '.' + rounded.slice(1) : '') + 'e' + String(power);
  }
  if (power < 0) return sign + '0.' + '0'.repeat(-power - 1) + rounded;
  return sign + rounded.slice(0, power + 1) + (power + 1 < figures ? '.' + rounded.slice(power + 1) : '');
}

export function formatQuantifiedValue(original: string, canonicalText: string | null, settings?: ReportingSettings): string {
  const figures = readSignificantFigures(settings?.significant_figures);
  const precision = readReportingPrecision(settings?.decimal_places);
  if (figures !== undefined && canonicalText !== null) return formatConfiguredSignificant(canonicalText, figures);
  if (precision === undefined || canonicalText === null) return original;
  return formatConfiguredDecimal(canonicalText, precision);
}
export function formatBelowMdlValue(original: string, canonicalText: string | null, settings?: ReportingSettings, sourceMatches = false): string {
  const convention = readBelowMdlConvention(settings?.report_below_mdl_as);
  if (convention === 'ND') return 'ND';
  if (convention === '<MDL') return '<MDL';
  if (!sourceMatches) throw new Error('Below-MDL reported value differs from the recorded measurement or approved conversion');
  if (canonicalText === null) throw new Error('Below-MDL recorded value is unavailable');
  // A stored point must also be consistent with the approval-time MDL when
  // present. Older working-copy metadata may lack a limit; do not invent one.
  const point = Number(canonicalText), mdl = settings?.mdl;
  if (!Number.isFinite(point) || (mdl != null && (typeof mdl !== 'number' || !Number.isFinite(mdl) || mdl < 0 || point >= mdl)))
    throw new Error('Below-MDL measured point conflicts with the recorded detection limit');
  return formatQuantifiedValue(original, canonicalText, settings) + ' (below MDL)';
}

/** A qualified estimate is opt-in, with the laboratory's documented method basis.
 * Historical records without this setting retain the original conservative display. */
export function readBelowLoqPolicy(value: unknown, reference: unknown): {
  report_below_loq_as: '<LOQ' | 'qualified_value'; loq_reporting_reference: string | null;
} {
  if ((value == null || value === '<LOQ') && reference == null)
    return {report_below_loq_as:'<LOQ',loq_reporting_reference:null};
  if (value === 'qualified_value' && typeof reference === 'string' && reference.trim() && reference.trim().length <= 500)
    return {report_below_loq_as:'qualified_value',loq_reporting_reference:reference.trim()};
  throw new Error('Invalid recorded below-LOQ reporting policy or method reference');
}
export function formatBelowLoqValue(canonicalText: string | null, settings?: ReportingSettings, sourceMatches = false): string {
  const policy=readBelowLoqPolicy(settings?.report_below_loq_as,settings?.loq_reporting_reference);
  if(policy.report_below_loq_as === '<LOQ') return '<LOQ';
  if(!sourceMatches) throw new Error('Qualified estimate differs from the recorded measurement or approved conversion');
  if(canonicalText === null || !/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i.test(canonicalText))
    throw new Error('Qualified estimate is missing its recorded canonical value');
  const point=Number(canonicalText),mdl=settings?.mdl,loq=settings?.loq;
  if(!Number.isFinite(point)||typeof mdl!=='number'||typeof loq!=='number'||!Number.isFinite(mdl)||!Number.isFinite(loq)||mdl<0||loq<=mdl||point<mdl||point>=loq)
    throw new Error('Qualified estimate conflicts with recorded detection or quantification limits');
  return formatQuantifiedValue(canonicalText,canonicalText,settings)+' (estimated, below LOQ)';
}
