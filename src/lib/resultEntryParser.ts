/** Parse a result in its configured reporting unit. No implicit conversion or rounding. */
export type EntryType = 'numeric' | 'presence_absence' | 'mpn' | 'cfu' | 'text';
export type EntryConfig = { type: EntryType; mdl: number; loq: number; min?: number | null; max?: number | null };
export type ParsedEntry = { ok: true; text: string | null; value: number | null; qualifier: string | null; belowMdl: boolean; belowLoq: boolean } | { ok: false; error: string };
const numeric = /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i;
const sciCount = /^([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*[x×]\s*10\s*\^\s*([+-]?\d+)$/i;
function numberFrom(text: string, count: boolean): number | null {
  const s = count ? sciCount.exec(text) : null;
  const n = numeric.test(text) ? Number(text) : s ? Number(s[1]) * Math.pow(10, Number(s[2])) : NaN;
  // Reject underflow, overflow and unsafe magnitude rather than silently changing a measurement.
  if (!Number.isFinite(n) || Math.abs(n) > Number.MAX_SAFE_INTEGER) return null;
  if (n === 0 && /[1-9]/.test((s ? s[1] : text.split(/e/i)[0]))) return null;
  return n;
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
  const qualified = /^([<>])\s*(.+)$/.exec(text);
  const value = numberFrom(qualified ? qualified[2] : text, count);
  if (value === null) return fail('Enter a complete number, ND or a numeric < or > limit; do not use commas or units.');
  if ((count || qualified) && value < 0) return fail('Counts and reporting limits cannot be negative.');
  if (qualified) return pass(null, qualified[1], qualified[1] === '<' && value <= config.mdl);
  if (config.min != null && value < config.min) return fail('Result is below the configured minimum.');
  if (config.max != null && value > config.max) return fail('Result exceeds the configured maximum.');
  const belowMdl = config.mdl > 0 && value < config.mdl;
  const belowLoq = config.loq > 0 && value < config.loq && !belowMdl;
  return pass(value, belowMdl ? 'below_mdl' : belowLoq ? 'below_loq' : null, belowMdl, belowLoq);
}
