/** Reporting only: never round a saved measurement, intermediate or detection limit.
 * Decimal ties are rounded away from zero, using decimal digits rather than
 * binary floating point. Legacy records without settings retain their text.
 */
export type ReportingSettings = { decimal_places?: unknown; report_below_mdl_as?: unknown };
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
export function formatQuantifiedValue(original: string, canonicalText: string | null, settings?: ReportingSettings): string {
  const precision = readReportingPrecision(settings?.decimal_places);
  if (precision === undefined || canonicalText === null) return original;
  return formatConfiguredDecimal(canonicalText, precision);
}
export function formatBelowMdlValue(original: string, canonicalText: string | null, settings?: ReportingSettings): string {
  const convention = readBelowMdlConvention(settings?.report_below_mdl_as);
  if (convention === 'ND') return 'ND';
  if (convention === '<MDL') return '<MDL';
  if (canonicalText === null) throw new Error('Below-MDL recorded value is unavailable');
  return formatQuantifiedValue(original, canonicalText, settings) + ' (below MDL)';
}
