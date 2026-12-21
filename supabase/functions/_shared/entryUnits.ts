/** Exact SI-prefix conversions only. Denominator and explicit chemical/reporting basis must match.
 * No density, moisture, chemical-species, temperature correction or ppm inference.
 */
const mass: Record<string,number> = {ng:-9,ug:-6,'µg':-6,'μg':-6,mg:-3,g:0,kg:3};
const conductance: Record<string,number> = {uS:-6,'µS':-6,'μS':-6,mS:-3,S:0};
const massPattern = /^(ng|ug|µg|μg|mg|g|kg)\/(L|mL|kg|g|m3|m³)( .+)?$/;
/** Matrix-spike recovery needs an explicit additive mass concentration or mass fraction. */
export function isSpikeConcentrationUnit(unit: string): boolean {
  return massPattern.test(unit);
}
const conductancePattern = /^(uS|µS|μS|mS|S)\/(cm|m)( .+)?$/;
const numericPattern = /^([+-]?(?:\d+(?:\.\d*)?|\.\d+))(?:e([+-]?\d+))?$/i;
export function entryUnitExponent(from:string,to:string):number|null {
  if (!from || !to) return null;
  if (from===to) return 0;
  for (const [pattern,prefixes] of [[massPattern,mass],[conductancePattern,conductance]] as const) {
    const a=pattern.exec(from),b=pattern.exec(to);
    if(a&&b&&a[2]===b[2]&&(a[3]??'')===(b[3]??''))return prefixes[a[1]]-prefixes[b[1]];
  }
  return null;
}
export function alternativeEntryUnits(canonical:string,allowed:readonly string[]|null|undefined):string[] {
  return Array.from(new Set((allowed??[]).filter(unit=>unit!==canonical&&entryUnitExponent(unit,canonical)!==null)));
}
/** Shift the written decimal exponent, not the binary floating-point value.
 * The existing numeric(12,6) storage contract is enforced without rounding.
 */
export function convertedEntryLiteral(raw:string,from:string,to:string):string|null {
  const text=raw.trim(),match=numericPattern.exec(text),shift=entryUnitExponent(from,to);
  if(text.length>256||!match||shift===null)return null;
  const exponent=Number(match[2]??'0'),value=Number(text),next=exponent+shift;
  if(!Number.isSafeInteger(exponent)||Math.abs(exponent)>400||Math.abs(next)>400||!Number.isFinite(value)||Math.abs(value)>Number.MAX_SAFE_INTEGER)return null;
  const digits=match[1].replace(/^[+-]/,'').replace('.','');
  const nonzero=/[1-9]/.test(digits);
  if(nonzero&&value===0)return null;
  const canonical=match[1]+'e'+String(next),converted=Number(canonical);
  const fraction=(match[1].split('.')[1]??'').length;
  const trailing=/0*$/.exec(digits)?.[0].length??0;
  if(!Number.isFinite(converted)||Math.abs(converted)>999999.999999||(nonzero&&(converted===0||fraction-next-trailing>6)))return null;
  return canonical;
}
export function verifiedConvertedEntry(raw:string,from:string,to:string,canonical:string|number|null):boolean {
  if(canonical===null||String(canonical).trim()===''||!numericPattern.test(String(canonical)))return false;
  const literal=convertedEntryLiteral(raw,from,to);
  return literal!==null&&Number.isFinite(Number(canonical))&&Number(literal)===Number(canonical);
}

/** Verify a recorded point in its own unit, including accepted microbiology count notation.
 * Reject altered, underflowed or overprecision raw evidence instead of substituting a point. */
export function verifiedSameUnitPoint(raw:string,unit:string,canonical:string|number|null):boolean {
  const count = /^([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*[x×]\s*10\s*\^\s*([+-]?\d+)$/i.exec(raw.trim());
  return verifiedConvertedEntry(count ? count[1]+'e'+count[2] : raw,unit,unit,canonical);
}
