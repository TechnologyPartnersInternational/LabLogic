import {matchesParameter} from './parameterMatching';

export const MASS_VALIDATION_ALIASES={
  THC:['THC','Total Hydrocarbons'],
  TPH:['TPH','Total Petroleum Hydrocarbons'],
  PAH:['PAH','Polycyclic Aromatic Hydrocarbons'],
  BTEX:['BTEX','Benzene Toluene Ethylbenzene Xylene'],
  COD:['COD','Chemical Oxygen Demand'],
  BOD5:['BOD5','BOD₅','BOD','Biological Oxygen Demand','Biochemical Oxygen Demand'],
} as const;
type Key=keyof typeof MASS_VALIDATION_ALIASES;
type Basis='mg/L'|'mg/L as O2'|'mg/kg dry weight'|'mg/kg wet weight';
export interface MassValidationRow {
  parameterId:string;abbreviation:string;parameterName:string;analyteGroup:string;
  value:number|null;unit:string;source:'measured'|'calculated';censored?:boolean;
}
type ComparableRow=MassValidationRow&{value:number;unit:Basis};
export interface MassValidationGroup {basis:Basis;rows:ComparableRow[]}
const scale:Record<string,number>={mg:1,ug:0.001,g:1000};
function isOxygen(key:Key){return key==='COD'||key==='BOD5';}
function normalizeMass(row:MassValidationRow,key:Key,matrix:string,water:boolean):ComparableRow|null{
  if(row.value===null||!Number.isFinite(row.value)||row.value<0||row.censored)return null;
  const unit=row.unit.normalize('NFKC').toLowerCase().replace(/[µμ]/g,'u').replace(/\s/g,'')
    .replace(/\((dryweight|wetweight|dry|wet|dw|ww|aso2|o2)\)$/,'$1');
  let match:RegExpExecArray|null=null;
  let basis:Basis;
  if(isOxygen(key)){
    if(!water)return null;
    // Recognized COD/BOD quantities are oxygen demand; reject unrelated bases.
    match=/^(mg|ug|g)(?:o2\/l|\/l(?:aso2|o2)?)$/.exec(unit);
    basis='mg/L as O2';
  }else if(water){
    match=/^(mg|ug|g)\/l$/.exec(unit);
    basis='mg/L';
  }else if(matrix==='soil'||matrix==='sediment'){
    // Do not assume an unspecified soil/sediment reporting basis or convert
    // between dry and wet mass without an approved moisture determination.
    match=/^(mg|ug|g)\/kg[-_]?(dryweight|wetweight|dry|wet|dw|ww)$/.exec(unit);
    basis=match&&['dryweight','dry','dw'].includes(match[2])?'mg/kg dry weight':'mg/kg wet weight';
  }else return null;
  if(!match)return null;
  const value=row.value*scale[match[1]];
  return Number.isFinite(value)?{...row,value,unit:basis}:null;
}

/** Prepare only unique, measured, quantifiable results with explicit comparable
 * units. Duplicate methods, ambiguous labels and censored results cannot be
 * silently replaced by another result. Separate mass bases are never combined. */
export function massValidationGroups(rows:readonly MassValidationRow[],matrix:string,water:boolean):MassValidationGroup[]{
  const seen=new Set<Key>(),invalid=new Set<Key>(),valid=new Map<Key,ComparableRow>();
  const keys=Object.keys(MASS_VALIDATION_ALIASES) as Key[];
  for(const row of rows){
    if(row.source!=='measured'||(row.value===null&&!row.censored))continue;
    const hits=keys.filter(k=>matchesParameter(row,MASS_VALIDATION_ALIASES[k]));
    for(const key of hits){
      if(hits.length!==1||seen.has(key)){invalid.add(key);valid.delete(key);}
      else{
        const normalized=normalizeMass(row,key,matrix,water);
        if(normalized)valid.set(key,normalized);else invalid.add(key);
      }
      seen.add(key);
    }
  }
  const groups=new Map<Basis,ComparableRow[]>();
  for(const key of keys){
    if(invalid.has(key))continue;
    const row=valid.get(key);if(!row)continue;
    const group=groups.get(row.unit);if(group)group.push(row);else groups.set(row.unit,[row]);
  }
  return Array.from(groups,([basis,rows])=>({basis,rows}));
}
