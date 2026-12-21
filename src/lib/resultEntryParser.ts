import { alternativeEntryUnits, convertedEntryLiteral } from '../../supabase/functions/_shared/entryUnits';
/** Parse a result in its configured reporting unit. No implicit conversion or rounding. */
export type EntryType = 'numeric' | 'presence_absence' | 'mpn' | 'cfu' | 'text';
export type EntryConfig = { type: EntryType; mdl: number; loq: number; min?: number | null; max?: number | null };
export type ParsedEntry = { ok: true; text: string | null; value: number | null; qualifier: string | null; belowMdl: boolean; belowLoq: boolean } | { ok: false; error: string };
const numeric = /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i;
const sciCount = /^([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*[x×]\s*10\s*\^\s*([+-]?\d+)$/i;
function numericLiteral(text: string, count: boolean): string {
  const s = count ? sciCount.exec(text) : null;
  return s ? `${s[1]}e${s[2]}` : text;
}
function numberFrom(text: string, count: boolean): number | null {
  const literal = numericLiteral(text, count);
  if (!numeric.test(literal) || Math.abs(Number(literal.split(/e/i)[1] ?? '0')) > 400) return null;
  const n = Number(literal);
  // Reject underflow, overflow and unsafe magnitude rather than silently changing a measurement.
  if (!Number.isFinite(n) || Math.abs(n) > Number.MAX_SAFE_INTEGER) return null;
  if (n === 0 && /[1-9]/.test(literal.split(/e/i)[0])) return null;
  return n;
}
// The existing canonical_value column is numeric(12,6). Check the exact
// decimal spelling, not an already-rounded JavaScript number.
function fitsMeasuredStorage(text: string, count: boolean, value: number): boolean {
  const [mantissa, exponent = '0'] = numericLiteral(text, count).split(/e/i);
  const digits = mantissa.replace(/^[+-]/, '').replace('.', '');
  if (!/[1-9]/.test(digits)) return true;
  const fractional = (mantissa.split('.')[1] ?? '').length;
  const trailing = /0*$/.exec(digits)?.[0].length ?? 0;
  return fractional - Number(exponent) - trailing <= 6 && Math.abs(value) <= 999999.999999;
}
export function parseResultEntry(raw: string, config: EntryConfig): ParsedEntry {
  const text = raw.trim();
  const fail = (error: string): ParsedEntry => ({ok:false,error});
  const pass = (value: number | null, qualifier: string | null = null, belowMdl = false, belowLoq = false): ParsedEntry =>
    ({ok:true,text:text || null,value,qualifier,belowMdl,belowLoq});
  if (!text) return pass(null);
  if (text.length > 256) return fail('Result exceeds 256 characters.');
  if (config.type === 'text') return pass(null);
  const token = text.toLowerCase();
  if (config.type === 'presence_absence') {
    if (token === 'present' || token === 'absent') return pass(null, token);
    return fail('Enter Present or Absent; other qualitative conventions require an approved method.');
  }
  if (!['numeric','mpn','cfu'].includes(config.type)) return fail('Unknown result type.');
  const count = config.type === 'mpn' || config.type === 'cfu';
  if (token === 'nd') return pass(null,'ND',true);
  if (count && token === 'tntc') return pass(null,'TNTC');
  // Nil is a reported qualitative count convention, not a zero or an ND substitution.
  if (count && token === 'nil') return pass(null,'Nil');
  const qualified = /^([<>])\s*(.+)$/.exec(text);
  const value = numberFrom(qualified ? qualified[2] : text, count);
  if (value === null) return fail('Enter a complete number, ND or a numeric < or > limit; do not use commas or units.');
  if ((count || qualified) && value < 0) return fail('Counts and reporting limits cannot be negative.');
  if (qualified) return pass(null, qualified[1], qualified[1] === '<' && value <= config.mdl);
  if (!fitsMeasuredStorage(text, count, value)) return fail('Result exceeds the current database precision or range; no rounding was applied.');
  if (config.min != null && value < config.min) return fail('Result is below the configured minimum.');
  if (config.max != null && value > config.max) return fail('Result exceeds the configured maximum.');
  const belowMdl = config.mdl > 0 && value < config.mdl;
  const belowLoq = config.loq > 0 && value < config.loq && !belowMdl;
  return pass(value, belowMdl ? 'below_mdl' : belowLoq ? 'below_loq' : null, belowMdl, belowLoq);
}

/** Numeric alternatives are explicitly approved per configuration. Qualified
 * bounds and qualitative conventions are entered in the canonical unit. */
export function parseResultEntryInUnit(raw:string,config:EntryConfig,enteredUnit:string,canonicalUnit:string,allowed:readonly string[]|null|undefined):ParsedEntry {
  if(enteredUnit===canonicalUnit||!raw.trim())return parseResultEntry(raw,config);
  if(config.type!=='numeric'||!alternativeEntryUnits(canonicalUnit,allowed).includes(enteredUnit))
    return {ok:false,error:'Select an approved comparable entry unit for this numeric configuration.'};
  const literal=convertedEntryLiteral(raw,enteredUnit,canonicalUnit);
  if(literal===null)return {ok:false,error:'Enter a complete numeric measurement that converts exactly into the reporting unit and storage precision. Enter ND and bounds in the reporting unit.'};
  const parsed=parseResultEntry(literal,config);
  return parsed.ok?{...parsed,text:raw.trim()}:parsed;
}
