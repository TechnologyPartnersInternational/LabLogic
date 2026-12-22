/** A read-only companion to one retrieved, fingerprinted certificate version.
 * All report content stays text, including qualified numbers and formula-like labels.
 */
export interface WorkbookIdentity {
  actor:string; lab:string; project:string; version:number; sha256:string;
}
function object(value:unknown):Record<string,unknown> {
  if(!value || typeof value!=='object' || Array.isArray(value)) throw new Error('Invalid workbook evidence');
  return value as Record<string,unknown>;
}
function cell(value:unknown):string {
  if(typeof value!=='string' || value.length>32767) throw new Error('Invalid workbook cell');
  return value;
}
function lines(value:unknown):string[] {
  if(!Array.isArray(value) || !value.length || value.length>20000) throw new Error('Invalid workbook evidence lines');
  return value.map(cell);
}
export function issuedWorkbookRows(value:unknown,expected:WorkbookIdentity) {
  const p=object(value);
  const number='COA-'+expected.project.replace(/-/g,'').toUpperCase();
  if(!/^COA-[A-F0-9]{32}$/.test(number) || p.number!==number || p.version!==expected.version ||
    !Number.isInteger(expected.version) || expected.version<1 || expected.version>1000 ||
    !/^[a-f0-9]{64}$/.test(expected.sha256) || p.pdf_sha256!==expected.sha256 ||
    p.retrieved_by!==expected.actor || p.organization_id!==expected.lab || p.project_id!==expected.project)
    throw new Error('Workbook certificate identity changed');
  const header=lines(p.header);
  if(!header.some(line=>line==='Certificate of analysis: '+number+' | Version '+expected.version))
    throw new Error('Workbook certificate header mismatch');
  if(!Array.isArray(p.records) || !p.records.length || p.records.length>10000) throw new Error('Invalid workbook records');
  const summary=[['Certificate workbook companion — reconstructed from the immutable manifest with the current renderer; historical PDF formatting may differ. The stored PDF remains authoritative.'],
    ['Certificate',number],['Version',String(expected.version)],['Stored PDF SHA-256',expected.sha256],
    ...header.filter(Boolean).map(line=>[line])];
  const results=[['Matrix / location','Sample evidence','Parameter / source','Reported result (manifest rendition)','Unit','Recorded method, limits and authorization']];
  for(const value of p.records){
    const r=object(value), resultLines=lines(r.resultLines);
    if(resultLines.length!==2 || !resultLines[1].startsWith('Result: ')) throw new Error('Invalid workbook result evidence');
    results.push([cell(r.groupLabel),cell(lines(r.sampleLines).join('\n')),resultLines[0],resultLines[1].slice(8),cell(r.unit),cell(lines(r.metadataLines).join('\n'))]);
  }
  return {summary,results,filename:number+'_v'+expected.version+'_companion.xlsx'};
}
