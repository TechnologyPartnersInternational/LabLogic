import { entryUnitExponent, verifiedConvertedEntry } from '../../supabase/functions/_shared/entryUnits';
/** Explicit units and matrix gates for the environmental calculation engine. */
export type WaterClass = 'freshwater' | 'brackish' | 'seawater' | 'unknown';
export interface ContextRow {
  abbreviation: string;
  parameterName: string;
  value: number | null;
  unit: string;
  source: 'measured' | 'calculated';
  censored?: boolean;
}
export interface CalculationContext {
  matrix: string;
  waterClass?: WaterClass; // only use an independently verified classification
  sampleId?: string;
}
export const WATER_MATRICES = new Set(['surface_water','groundwater','stormwater','borehole_water','wastewater','freshwater','brackish_water','seawater']);
const label = (s: string) => s.normalize('NFKC').toLowerCase().replace(/[\s\-‐‑‒–—−]/g,'');
const unitText = (s: string) => s.normalize('NFKC').toLowerCase().replace(/[µμ]/g,'u').replace(/\s/g,'');
const aliases: Record<string,string[]> = {
  Ca:['Ca','Calcium','Ca2+'], Mg:['Mg','Magnesium','Mg2+'], Na:['Na','Sodium','Na+'], K:['K','Potassium','K+'],
  Cl:['Cl','Chloride','Cl-'], SO4:['SO4','SO₄²⁻','Sulfate','Sulphate'], HCO3:['HCO3','HCO₃⁻','Bicarbonate'], CO3:['CO3','CO₃²⁻','Carbonate'],
  EC:['EC','Conductivity','Electrical Conductivity','EC25','Specific Conductance'], TDS:['TDS','Total Dissolved Solids'], pH:['pH'], Temperature:['Temperature','Temp'],
  Alkalinity:['Alkalinity','Total Alkalinity','Alk'], TKN:['TKN','Total Kjeldahl Nitrogen'],
  'NH3-N':['NH3-N','Ammonia','NH3','Ammonia-Nitrogen','NH4-N','Ammonium','NH4','Ammonium-Nitrogen','Ammonia as N','Ammonium as N'],
  'NO3-N':['NO3-N','Nitrate','NO3','Nitrate-Nitrogen','Nitrate as N','Nitrate as NO3'],
  'NO2-N':['NO2-N','Nitrite','NO2','Nitrite-Nitrogen','Nitrite as N','Nitrite as NO2'],
  TS:['TS','Total Solids'], TSS:['TSS','Total Suspended Solids'],
  'Total Hardness':['Total Hardness','TH','Hardness'], 'Ca Hardness':['Ca Hardness','Calcium Hardness'], 'Mg Hardness':['Mg Hardness','Magnesium Hardness'],
  TN:['TN','Total Nitrogen'], 'Org-N':['Org-N','Organic Nitrogen'], Salinity:['Salinity','SAL'],
};
const eq: Record<string,number> = {Ca:20.04,Mg:12.15,Na:22.99,K:39.10,Cl:35.45,SO4:48.03,HCO3:61.02,CO3:30};
const nitrogen = new Set(['TKN','TN','Org-N','NO3-N','NO2-N','NH3-N']);
const carbonateBasis = new Set(['Alkalinity','Total Hardness','Ca Hardness','Mg Hardness']);
export const canonicalUnit = (key: string) => key==='EC'?'µS/cm':key==='Temperature'?'°C':key==='pH'?'pH':nitrogen.has(key)?'mg/L as N':carbonateBasis.has(key)?'mg/L as CaCO₃':key==='Salinity'?'g/kg':'mg/L';
function parameterKeys(row: ContextRow): string[] {
  return Object.keys(aliases).filter(key => aliases[key].some(a => [row.abbreviation,row.parameterName].some(s=>label(a)===label(s))));
}
export function parameterKey(row: ContextRow): string | undefined {
  const hits = parameterKeys(row);
  return hits.length===1?hits[0]:undefined;
}
function nutrientForm(s: string, key: string): string | undefined {
  const n=label(s);
  if (key==='NO3-N' && /^(no3n|nitratenitrogen|nitrateasn)$/.test(n)) return 'n';
  if (key==='NO2-N' && /^(no2n|nitritenitrogen|nitriteasn)$/.test(n)) return 'n';
  if (key==='NH3-N' && /^(nh3n|nh4n|ammonianitrogen|ammoniumnitrogen|ammoniaasn|ammoniumasn)$/.test(n)) return 'n';
  if (key==='NO3-N' && /^(no3|nitrateasno3)$/.test(n)) return 'no3';
  if (key==='NO2-N' && /^(no2|nitriteasno2)$/.test(n)) return 'no2';
  if (key==='NH3-N' && n==='nh3') return 'nh3';
  if (key==='NH3-N' && n==='nh4') return 'nh4';
  return undefined;
}
export function normalizeValue(row: ContextRow, key: string): number | null {
  const v=row.value, u=unitText(row.unit);
  if (v===null || !Number.isFinite(v) || row.censored || row.source!=='measured') return null;
  if (key==='Temperature') {
    const c=['°c','degc','c'].includes(u)?v:['°f','degf','f'].includes(u)?(v-32)*5/9:u==='k'?v-273.15:NaN;
    return Number.isFinite(c)&&c>=-273.15?c:null;
  }
  if (v<0) return null;
  if (key==='pH') return ['ph','phunits','dimensionless','unitless'].includes(u)&&v<=14?v:null;
  if (key==='Salinity') return ['g/kg','ppt','‰'].includes(u)?v:null; // no PSU to mass conversion
  if (key==='EC') {
    const f: Record<string,number>={'us/cm':1,'umho/cm':1,'ms/cm':1000,'ds/m':1000,'s/m':10000,'us/cm@25°c':1,'ms/cm@25°c':1000,'ds/m@25°c':1000};
    return f[u]!==undefined&&Number.isFinite(v*f[u])?v*f[u]:null;
  }
  if (u==='meq/l') { const n=carbonateBasis.has(key)?v*50:eq[key]?v*eq[key]:NaN; return Number.isFinite(n)?n:null; }
  const m=/^(mg|ug|g)\/l(?:as)?(n|no3|no2|nh3|nh4|caco3|ca|mg|na|k|cl|so4|hco3|co3)?$/.exec(u);
  if (!m) return null;
  const mass=v*({mg:1,ug:0.001,g:1000}[m[1]]!);
  const form=m[2];
  if (!Number.isFinite(mass)) return null;
  if (nitrogen.has(key)) {
    const forms=[nutrientForm(row.abbreviation,key),nutrientForm(row.parameterName,key)].filter(Boolean);
    if (new Set(forms).size>1 || (form && forms.some(f=>f!==form))) return null;
    const basis=form||forms[0]||(['TKN','TN','Org-N'].includes(key)?'n':undefined);
    if (basis==='n') return mass;
    if (key==='NO3-N' && basis==='no3') return mass*14.01/62;
    if (key==='NO2-N' && basis==='no2') return mass*14.01/46.01;
    if (key==='NH3-N' && basis==='nh3') return mass*14.01/17.03;
    if (key==='NH3-N' && basis==='nh4') return mass*14.01/18.04;
    return null;
  }
  if (carbonateBasis.has(key)) return form==='caco3'?mass:null;
  if (form==='caco3' && ['HCO3','CO3'].includes(key)) return mass*eq[key]/50;
  return !form||form===key.toLowerCase()?mass:null;
}
export function prepareInputs(rows: ContextRow[]) {
  const values: Record<string,number>={};
  const raw: Record<string,ContextRow>={};
  const invalid = new Set<string>();
  const seen = new Set<string>();
  for (const row of rows) {
    if (row.source!=='measured'||(row.value===null&&!row.censored)) continue;
    const hits=parameterKeys(row);
    // A contradictory name/abbreviation can refer to several analytes.
    // Do not silently ignore it, then compute from a different matching row.
    // Invalidate every candidate, regardless of its position in the input.
    for (const key of hits) {
      const v=normalizeValue(row,key);
      if (hits.length!==1||seen.has(key)||invalid.has(key)||v===null) {
        invalid.add(key); delete values[key]; delete raw[key];
      } else { values[key]=v; raw[key]=row; }
      seen.add(key);
    }
  }
  return {values,raw,invalid};
}
export function classifyWater(context: CalculationContext, values: Record<string,number>): WaterClass {
  if (!WATER_MATRICES.has(context.matrix)) return 'unknown';
  const s=values.Salinity;
  const inferred:WaterClass=s===undefined?'unknown':s<0.5?'freshwater':s<30?'brackish':s<=40?'seawater':'unknown';
  const explicit=context.waterClass??({freshwater:'freshwater',brackish_water:'brackish',seawater:'seawater'} as Record<string,WaterClass>)[context.matrix];
  if (explicit && s!==undefined && explicit!==inferred) return 'unknown';
  return explicit??inferred;
}
export function ecProfile(kind: WaterClass, overrides: Record<string,number>, ec: number, row: ContextRow) {
  if(kind==='unknown') return null;
  const k=overrides[`ec_factor_${kind}`], min=overrides[`ec_min_${kind}`]??0, max=overrides[`ec_max_${kind}`];
  const ec25=[row.abbreviation,row.parameterName].some(s=>['ec25','specificconductance'].includes(label(s)))||unitText(row.unit).endsWith('@25°c')||overrides[`ec25_confirmed_${kind}`]===1;
  return ec25&&[k,min,max].every(Number.isFinite)&&k>0&&min>=0&&max>min&&ec>=min&&ec<=max?{factor:k,min,max}:null;
}

/** Use a value/unit pair from the same reporting basis; never parse a numeric prefix. */
export function readAnalyticalValue(input: {
  entered: string | null; enteredUnit: string | null; canonical: number | null;
  canonicalUnit: string | null; belowMdl?: boolean | null; mdl?: number; loq?: number;
  qualifier?: string | null; configUnit?: string; local?: string;
}) {
  const text = input.local !== undefined ? input.local : input.entered;
  const hasText = !!text?.trim();
  const parsed = hasText && /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i.test(text!.trim()) ? Number(text) : null;
  const local = input.local !== undefined;
  const enteredPair = !!input.enteredUnit && hasText;
  const converted=!local&&enteredPair&&!!input.canonicalUnit&&!!input.configUnit&&input.enteredUnit!==input.canonicalUnit&&unitText(input.canonicalUnit)===unitText(input.configUnit)
    &&verifiedConvertedEntry(text!,input.enteredUnit!,input.canonicalUnit,input.canonical);
  const incompatibleStoredConversion=!local&&enteredPair&&!!input.canonicalUnit&&input.enteredUnit!==input.canonicalUnit
    &&entryUnitExponent(input.enteredUnit!,input.canonicalUnit)!==null&&!converted;
  const value = converted?input.canonical:local || enteredPair ? parsed : input.canonical;
  const unit = converted?input.canonicalUnit:local ? input.configUnit : enteredPair ? input.enteredUnit : input.canonicalUnit;
  const invalidText = hasText && (parsed === null || !Number.isFinite(parsed));
  const comparable = !!unit && !!input.configUnit && unitText(unit) === unitText(input.configUnit);
  // For historical entries in alternate units, compare the stored canonical pair,
  // never the entered number against a detection/quantitation limit in another unit.
  const canonicalComparable = !local && !!input.canonicalUnit && !!input.configUnit &&
    unitText(input.canonicalUnit) === unitText(input.configUnit);
  const limitValue = comparable ? value : canonicalComparable ? input.canonical : null;
  const positiveLimits = [input.mdl, input.loq].filter((limit): limit is number =>
    limit !== undefined && Number.isFinite(limit) && limit > 0);
  // A positive reporting limit is a gate, not an optional check. If the
  // stored value cannot be compared on the configured basis, withhold it.
  const unverifiedLimit = positiveLimits.length > 0 && (limitValue === null || !Number.isFinite(limitValue));
  const belowLimit = limitValue !== null && Number.isFinite(limitValue) &&
    positiveLimits.some(limit => limitValue < limit);
  const censored = incompatibleStoredConversion || invalidText || (!local && (!!input.belowMdl ||
    ['below_mdl', 'below_loq', 'non_detect', 'ND', 'TNTC', 'Nil', '<', '>'].includes(input.qualifier ?? ''))) || belowLimit || unverifiedLimit;
  return {value: value !== null && Number.isFinite(value) && !invalidText && !(local && !hasText) ? value : null, unit: unit ?? '', censored};
}
