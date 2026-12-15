/** Display Nigerian laboratory dates without changing stored evidence or revision keys. */
const zone='Africa/Lagos';
const dateOnly=/^\d{4}-\d{2}-\d{2}$/;
const timestamp=/^(\d{4}-\d{2}-\d{2})T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(\.\d{1,6})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$/i;
const dateOptions={day:'2-digit',month:'short',year:'numeric'} as const;
const calendarDate=new Intl.DateTimeFormat('en-GB',{...dateOptions,timeZone:'UTC'});
const localDate=new Intl.DateTimeFormat('en-GB',{...dateOptions,timeZone:zone});
const localTime=new Intl.DateTimeFormat('en-GB',{hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23',timeZone:zone});
const localISO=new Intl.DateTimeFormat('en-GB',{year:'numeric',month:'2-digit',day:'2-digit',timeZone:zone});
function validCalendar(value:string):boolean {
  if(!dateOnly.test(value))return false;
  const date=new Date(value+'T00:00:00Z');
  return Number.isFinite(date.getTime())&&date.toISOString().slice(0,10)===value;
}
function parseInstant(value:string):{date:Date;fraction:string}|null {
  const match=timestamp.exec(value);
  if(!match||!validCalendar(match[1]))return null;
  const date=new Date(value);
  return Number.isFinite(date.getTime())?{date,fraction:match[2]||''}:null;
}
export function formatLabDate(value:string|null|undefined):string {
  if(!value)return 'Not recorded';
  if(validCalendar(value))return calendarDate.format(new Date(value+'T00:00:00Z'));
  const parsed=parseInstant(value);
  return parsed?localDate.format(parsed.date):'Invalid recorded date';
}
export function formatLabTimestamp(value:string|null|undefined):string {
  if(!value)return 'Not recorded';
  const parsed=parseInstant(value);
  if(!parsed)return 'Invalid recorded timestamp';
  // Preserve the full stored fractional seconds, not just JS millisecond precision.
  return localDate.format(parsed.date)+', '+localTime.format(parsed.date)+parsed.fraction+' WAT';
}
/** Calendar default only; never use this to replace recorded server timestamps. */
export function labToday(now:Date=new Date()):string {
  const parts=localISO.formatToParts(now);
  return ['year','month','day'].map(type=>parts.find(part=>part.type===type)?.value).join('-');
}
