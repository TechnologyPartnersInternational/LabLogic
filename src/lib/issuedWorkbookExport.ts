import {assertArchiveScope} from './archiveScope';
import {issuedWorkbookRows,type WorkbookIdentity} from './issuedWorkbook';
import {certificateSections} from '../../supabase/functions/issue-certificate/content';

function object(v:unknown):Record<string,unknown>{
  if(!v||typeof v!=='object'||Array.isArray(v))throw new Error('Missing archived certificate evidence');
  return v as Record<string,unknown>;
}
/** Uses the existing administrator-only project archive after its full integrity
 * verification. Never recompute from current result/configuration tables. */
export function selectArchivedWorkbook(text:string,expected:WorkbookIdentity){
  assertArchiveScope(text,expected.actor,expected.lab,expected.project);
  const archive=object(JSON.parse(text));
  if(!Array.isArray(archive.certificate_amendments))throw new Error('Missing certificate history');
  const candidates=[archive.issued_certificate,...archive.certificate_amendments].filter(v=>v!==null).map(object);
  const matches=candidates.filter(c=>c.version===expected.version);
  if(matches.length!==1)throw new Error('Exact archived version unavailable');
  const artifact=matches[0],manifest=object(artifact.manifest);
  const number='COA-'+expected.project.replace(/-/g,'').toUpperCase();
  if(artifact.organization_id!==expected.lab||artifact.project_id!==expected.project||
     artifact.pdf_sha256!==expected.sha256||manifest.organization_id!==expected.lab||
     manifest.project_id!==expected.project||manifest.version!==expected.version||manifest.certificate_number!==number)
    throw new Error('Archived certificate identity changed');
  return issuedWorkbookRows({number,version:expected.version,pdf_sha256:artifact.pdf_sha256,
    retrieved_by:expected.actor,organization_id:expected.lab,project_id:expected.project,
    ...certificateSections(manifest)},expected);
}

export async function buildIssuedWorkbook(rows:ReturnType<typeof issuedWorkbookRows>) {
  const {Workbook}=await import('exceljs');
  const workbook=new Workbook();
  const summary=workbook.addWorksheet('Certificate details');
  summary.getColumn(1).width=110;
  summary.getColumn(2).width=75;
  const results=workbook.addWorksheet('Reported results',{views:[{state:'frozen',ySplit:1}]});
  [36,60,42,36,22,70].forEach((width,i)=>{results.getColumn(i+1).width=width;});
  for(const [sheet,data] of [[summary,rows.summary],[results,rows.results]] as const){
    for(const cells of data){
      const row=sheet.addRow(cells);
      row.eachCell(cell=>{cell.numFmt='@';cell.alignment={vertical:'top',wrapText:true};});
      row.height=Math.min(409,Math.max(22,Math.max(...cells.map(cell=>cell.split('\n').reduce((n,line)=>n+Math.max(1,Math.ceil(line.length/35)),0)))*17));
    }
    const title=sheet.getRow(1);title.font={bold:true,color:{argb:'FFFFFFFF'}};
    title.eachCell(cell=>{cell.fill={type:'pattern',pattern:'solid',fgColor:{argb:'FF24545A'}};});
  }
  results.autoFilter={from:'A1',to:'F1'};
  return workbook.xlsx.writeBuffer();
}
