import { afterEach, describe, expect, it, vi } from 'vitest';
import ExcelJS from 'exceljs';
import { buildCOAWorkbook } from './coaExcelBuilder';
import { buildCOAPdf } from './coaPdfBuilder';
import { workingCopyCSV } from './workingCopyTables';
import { certificateLogoPng } from './certificateLogoBrowser';
vi.mock('./certificateLogoBrowser',async importOriginal=>({ ...await importOriginal<typeof import('./certificateLogoBrowser')>(), certificateLogoPng:vi.fn() }));
import type { ProjectReportData, ApprovedResultData } from '@/hooks/useReportData';

const samples: ProjectReportData['samples'] = [
  {id:'a',sample_id:'SYN-001',field_id:'F1',matrix:'surface_water',depth:'1 m',location:'Synthetic',collection_date:'2026-12-01',status:'completed'},
  {id:'b',sample_id:'SYN-001',field_id:'F1',matrix:'soil',depth:'2 m',location:'Synthetic',collection_date:'2026-12-01',status:'completed'},
  {id:'c',sample_id:'SYN-001',field_id:'F1',matrix:'surface_water',depth:'3 m',location:'Synthetic',collection_date:'2026-12-01',status:'completed'},
];
const row=(i:number, value:string, method:string, unit:string, mdl:number):ApprovedResultData=>({
  id:'r'+i,sample_id:samples[i].id,sample_name:samples[i].sample_id,field_id:samples[i].field_id,
  matrix:samples[i].matrix,depth:samples[i].depth,collection_date:samples[i].collection_date,location:samples[i].location,
  entered_value:value,report_value:value,canonical_value:Number(value),canonical_unit:unit,is_below_mdl:false,
  parameter_name:'Calcium',parameter_abbr:'Ca',lab_section:'wet_chemistry',analyte_group:'Cations',
  mdl,loq:0.5,method_code:method,approved_at:'2026-12-02T12:00:00Z',approved_by:'qa',approval_metadata_source:'snapshot',
});
const data:ProjectReportData={
  project:{id:'synthetic-project',code:'SYN-P',title:'Synthetic matrix comparison',location:'Synthetic',
    sample_collection_date:'2026-12-01',sample_receipt_date:'2026-12-01',analysis_start_date:'2026-12-01',
    analysis_end_date:'2026-12-02',results_issued_date:null,regulatory_program:null,tat:null},
  client:{name:'Synthetic client',address:null,contact_name:null,email:null},samples,
  results:[row(0,'41.25','SYN-WATER-A','mg/L',0.1),row(1,'82.75','SYN-SOIL','mg/kg',0.2),
    row(2,'63.50','SYN-WATER-B','mg/L',0.3)],
  summary:{totalSamples:3,approvedResults:3,pendingResults:0,allApproved:true},
};
const options={includeMethodInfo:true,includeMDLs:true,groupByLabSection:true};
describe('actual working-copy renderers retain matrix and revision evidence',()=>{
  afterEach(()=>vi.unstubAllGlobals());
  it('round-trips Excel sheets with distinct depth results, units and methods below the data',async()=>{
    vi.stubGlobal('fetch',vi.fn(async()=>{throw new Error('No logo in synthetic fixture')}));
    const workbook=await buildCOAWorkbook(data,options);
    const restored=new ExcelJS.Workbook();
    await restored.xlsx.load(await workbook.xlsx.writeBuffer());
    expect(restored.worksheets).toHaveLength(4);
    const water=restored.worksheets.find(s=>s.name.includes('surface_water'))!;
    const soil=restored.worksheets.find(s=>s.name.includes('soil'))!;
    expect(water.getCell('C4').value).toBe('1 m');
    expect(water.getCell('C5').value).toBe('3 m');
    expect(water.getCell('D4').value).toBe('41.25');
    expect(water.getCell('E5').value).toBe('63.50');
    expect(water.getCell('D5').value ?? '').toBe('');
    expect(water.getCell('E4').value ?? '').toBe('');
    expect(water.getCell('C9').value).toBe('Unit:');
    expect(water.getCell('D9').value).toBe('mg/L');
    expect(water.getCell('D10').value).toBe('0.1');
    expect(water.getCell('E10').value).toBe('0.3');
    expect(water.getCell('D12').value).toBe('SYN-WATER-A');
    expect(water.getCell('E12').value).toBe('SYN-WATER-B');
    expect(soil.getCell('C4').value).toBe('2 m');
    expect(soil.getCell('D4').value).toBe('82.75');
    expect(soil.getCell('D8').value).toBe('mg/kg');
    expect(soil.getCell('D11').value).toBe('SYN-SOIL');
  });
  it('labels every historical artifact as unverified, current-catalogue and not issued',async()=>{
    const historical:ProjectReportData={...data,summary:{...data.summary,allApproved:false,legacyWorkingCopy:true}};
    vi.stubGlobal('fetch',vi.fn(async()=>{throw new Error('No logo in synthetic fixture')}));
    const workbook=await buildCOAWorkbook(historical,options);
    const restored=new ExcelJS.Workbook();
    await restored.xlsx.load(await workbook.xlsx.writeBuffer());
    for(const sheet of restored.worksheets){
      const text=JSON.stringify(sheet.getSheetValues());
      expect(text).toContain('UNVERIFIED LEGACY WORKING COPY');
      expect(text).toContain('NOT ISSUED');
    }
    const raw=(await buildCOAPdf(historical,options)).output();
    expect(raw).toContain('UNVERIFIED LEGACY WORKING COPY - CURRENT CATALOGUE - NOT ISSUED');
    const csv=workingCopyCSV(historical.samples,historical.results,{...options,projectCode:'SYN-P',legacyWorkingCopy:true});
    expect(csv.split('\n').slice(1).every(row=>row.startsWith('UNVERIFIED LEGACY WORKING COPY - CURRENT CATALOGUE - NOT ISSUED'))).toBe(true);
  });
  it('keeps scientific result notation and units consistent between actual working PDF and Excel output',async()=>{
    vi.stubGlobal('fetch',vi.fn(async()=>{throw new Error('No logo in synthetic fixture')}));
    const special:ProjectReportData={...data,results:data.results.map((r,i)=>i!==0?r:{
      ...r,entered_value:'7.50×10¹',report_value:'7.50×10¹',canonical_value:75,
      canonical_unit:'µg/m³',parameter_name:'Nitrate NO₃⁻',parameter_abbr:'NO₃⁻',
    })};
    const raw=(await buildCOAPdf(special,options)).output();
    expect(raw).toContain('7.50×10¹');
    expect(raw).toContain('µg/m³');
    expect(raw).not.toContain('7.50x101');
    const workbook=await buildCOAWorkbook(special,options);
    const restored=new ExcelJS.Workbook();
    await restored.xlsx.load(await workbook.xlsx.writeBuffer());
    const cells=JSON.stringify(restored.worksheets.map(sheet=>sheet.getSheetValues()));
    expect(cells).toContain('7.50×10¹');
    expect(cells).toContain('µg/m³');
    expect(cells).toContain('NO₃⁻');
  });
  it('renders PDF with all three values and matrix-specific metadata following each result',async()=>{
    const pdf=await buildCOAPdf(data,options);
    const raw=pdf.output();
    expect(raw.startsWith('%PDF-')).toBe(true);
    for(const [value,method] of [['41.25','SYN-WATER-A'],['63.50','SYN-WATER-B'],['82.75','SYN-SOIL']]){
      const valueIndex=raw.indexOf('('+value+') Tj');
      const mi=raw.indexOf('('+method+') Tj');
      expect(valueIndex).toBeGreaterThanOrEqual(0);
      expect(mi).toBeGreaterThan(valueIndex);
    }
    expect(raw).toContain('(mg/kg) Tj');
    expect(raw).toContain('(mg/L) Tj');
    expect(raw).toContain('ANALYTICAL WORKING COPY');
  });
});

describe('configured certificate branding in working copies',()=>{
  afterEach(()=>{vi.unstubAllGlobals();vi.mocked(certificateLogoPng).mockReset();});
  it('uses the recorded lab logo rather than fetching the legacy logo and embeds it in XLSX',async()=>{
    const red='/wAA'.repeat(240*120);
    const labSettings={lab_name:'Synthetic lab',lab_short_name:'',lab_address:'',lab_phone:'',lab_email:'',lab_accreditation:'',lab_tagline:'',lab_type:'',lab_certificate_logo_rgb:red};
    const request=vi.fn(async()=>{throw new Error('Unexpected logo network fetch')});
    vi.stubGlobal('fetch',request);
    // Browser canvas conversion is tested by the actual upload/reload rehearsal.
    // Here the ExcelJS integration uses a valid synthetic PNG returned by it.
    vi.mocked(certificateLogoPng).mockReturnValue('data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j4AAAAABJRU5ErkJggg==');
    const pdf=(await buildCOAPdf(data,{...options,labSettings,organization:{name:'Synthetic lab',logo_url:'https://synthetic.test/old.png'}})).output();
    expect(pdf).toContain('/Subtype /Image');
    expect(pdf).toContain('/Width 240');
    expect(pdf).toContain('/Height 120');
    const workbook=await buildCOAWorkbook(data,{...options,labSettings});
    const restored=new ExcelJS.Workbook();
    await restored.xlsx.load(await workbook.xlsx.writeBuffer());
    expect(vi.mocked(certificateLogoPng)).toHaveBeenCalledWith(red);
    expect(restored.getWorksheet('Cover Page')!.getImages()).toHaveLength(1);
    expect(request).not.toHaveBeenCalled();
    const removed={...labSettings,lab_certificate_logo_rgb:''};
    const plain=(await buildCOAPdf(data,{...options,labSettings:removed,organization:{name:'Synthetic lab',logo_url:'https://synthetic.test/old.png'}})).output();
    expect(plain).not.toContain('/Subtype /Image');
    const noLogo=await buildCOAWorkbook(data,{...options,labSettings:removed});
    expect(noLogo.getWorksheet('Cover Page')!.getImages()).toHaveLength(0);
    expect(request).not.toHaveBeenCalled();
  });
});

describe('recorded laboratory contacts in working copies',()=>{
  it('includes both contacts in actual PDF and Excel artifacts without implying issuance',async()=>{
    vi.stubGlobal('fetch',vi.fn(async()=>{throw new Error('No logo in synthetic fixture')}));
    try {
      const labSettings={lab_name:'Synthetic lab',lab_short_name:'',lab_address:'',lab_phone:'',lab_email:'',lab_accreditation:'',lab_tagline:'',lab_type:'',lab_manager_name:'Synthetic manager contact',lab_qa_contact_name:'Synthetic QA contact'};
      const pdf=(await buildCOAPdf(data,{...options,labSettings})).output();
      expect(pdf).toContain('Synthetic manager contact');
      expect(pdf).toContain('Synthetic QA contact');
      expect(pdf).toContain('ANALYTICAL WORKING COPY');
      const workbook=await buildCOAWorkbook(data,{...options,labSettings});
      const restored=new ExcelJS.Workbook();
      await restored.xlsx.load(await workbook.xlsx.writeBuffer());
      const cells=JSON.stringify(restored.getWorksheet('Cover Page')!.getSheetValues());
      expect(cells).toContain('RECORDED LABORATORY CONTACTS (NOT AUTHORIZATION)');
      expect(cells).toContain('Synthetic manager contact');
      expect(cells).toContain('Synthetic QA contact');
    } finally {vi.unstubAllGlobals();}
  });
});

describe('SEC-10: actual report output treats formula and markup text as data',()=>{
  afterEach(()=>vi.unstubAllGlobals());
  it('round-trips literal cells, neutralizes CSV formulas and renders PDF text without actions',async()=>{
    vi.stubGlobal('fetch',vi.fn(async()=>{throw new Error('No logo in synthetic fixture')}));
    const location='<script>x</script>';
    const labSettings={lab_name:'=2+3',lab_short_name:'',lab_address:'',lab_phone:'',lab_email:'',lab_accreditation:'',lab_tagline:'',lab_type:''};
    const special:ProjectReportData={
      ...data,project:{...data.project,title:'=1+2',code:'=5+6',location},
      samples:data.samples.map(s=>({...s,field_id:'=7+8',location})),
      results:data.results.map(r=>({...r,field_id:'=7+8',location})),
    };
    const workbook=await buildCOAWorkbook(special,{...options,labSettings});
    const restored=new ExcelJS.Workbook();
    await restored.xlsx.load(await workbook.xlsx.writeBuffer());
    const values:string[]=[];
    restored.eachSheet(sheet=>sheet.eachRow(row=>row.eachCell(cell=>{
      expect(cell.type).not.toBe(ExcelJS.ValueType.Formula);
      if(typeof cell.value==='string') values.push(cell.value);
    })));
    for(const value of ['=1+2','=2+3','=5+6','=7+8',location]) expect(values).toContain(value);
    const csv=workingCopyCSV(special.samples,special.results,{...options,projectCode:special.project.code});
    expect(csv).toContain("'=5+6");
    expect(csv).toContain("'=7+8");
    const pdf=await buildCOAPdf(special,{...options,labSettings});
    const raw=pdf.output();
    expect(raw.startsWith('%PDF-')).toBe(true);
    expect(raw).toContain('=1+2');
    expect(raw).toContain('=2+3');
    expect(raw).toContain(location);
    expect(raw).not.toMatch(/\/JavaScript\b|\/Launch\b|\/OpenAction\s*<<[^>]*\/JS\b/);
  });
});

describe('REP-17: large analytical working copies retain complete page identity',()=>{
  it('renders every sample and parameter, long metadata and the status on each physical page',async()=>{
    vi.stubGlobal('fetch',vi.fn(async()=>{throw new Error('No logo in synthetic fixture')}));
    try {
      const manySamples:ProjectReportData['samples']=Array.from({length:45},(_,i)=>({
        ...samples[0],id:'large-s'+i,sample_id:'LARGE-'+String(i).padStart(3,'0'),
        field_id:'FIELD-'+i,depth:String(i)+' m',
      }));
      const manyResults:ApprovedResultData[]=manySamples.flatMap((sample,i)=>
        Array.from({length:13},(_,j)=>({
          ...row(0,'1','SYN-METHOD','mg/L',0.1),
          id:'large-r'+i+'-'+j,sample_id:sample.id,sample_name:sample.sample_id,
          field_id:sample.field_id,depth:sample.depth,
          parameter_abbr:'AN'+j,parameter_name:'Long synthetic parameter '+j,
          entered_value:String(100000+i*100+j),report_value:String(100000+i*100+j),
          canonical_value:100000+i*100+j,
        })));
      const large:ProjectReportData={
        ...data,
        project:{...data.project,title:'Long synthetic title '.repeat(30)+'TITLEEND',
          regulatory_program:'SYNTHETIC-PROGRAMME',released_by_name:'Long recorded releaser '.repeat(40)+'RELEASEREND'},
        client:{...data.client!,address:'Long synthetic address '.repeat(60)+'ADDRESSEND'},
        samples:manySamples,results:manyResults,
        summary:{totalSamples:manySamples.length,approvedResults:manyResults.length,pendingResults:0,allApproved:true},
      };
      const pdf=await buildCOAPdf(large,options);
      const raw=pdf.output();
      const count=pdf.getNumberOfPages();
      expect(count).toBeGreaterThan(4);
      // Each result value is unique and must occur exactly once in the
      // uncompressed PDF's actual text commands, not only in the input model.
      for(const result of manyResults){
        expect(raw.split('('+result.report_value+') Tj')).toHaveLength(2);
      }
      for(const marker of ['TITLEEND','ADDRESSEND','RELEASEREND','SYNTHETIC-PROGRAMME','LARGE-044','Long synthetic parameter 12']){
        expect(raw).toContain(marker);
      }
      const commands=(pdf.internal as unknown as {pages:string[][]}).pages.slice(1);
      expect(commands).toHaveLength(count);
      for(let i=0;i<commands.length;i++){
        const page=commands[i].join('\n');
        expect(page.split('(ANALYTICAL WORKING COPY) Tj')).toHaveLength(2);
        expect(page).toContain('(Not an issued certificate) Tj');
        expect(page).toContain('(Page '+(i+1)+' of '+count+') Tj');
      }
      const workbook=await buildCOAWorkbook(large,options);
      const restored=new ExcelJS.Workbook();
      await restored.xlsx.load(await workbook.xlsx.writeBuffer());
      const values=new Set<string>();
      restored.eachSheet(sheet=>sheet.eachRow(row=>row.eachCell(cell=>{
        if(typeof cell.value==='string') values.add(cell.value);
      })));
      for(const result of manyResults) expect(values.has(result.report_value)).toBe(true);
      expect(values.has('SYNTHETIC-PROGRAMME')).toBe(true);
    } finally {vi.unstubAllGlobals();}
  });
});

describe('REP-16: Excel working copy retains sample register and printable identity',()=>{
  afterEach(()=>vi.unstubAllGlobals());
  it('preserves distinct sample locations and collection dates, correct counts and literal formula-like fields after XLSX reload',async()=>{
    vi.stubGlobal('fetch',vi.fn(async()=>{throw new Error('No logo in synthetic fixture')}));
    const location='=1+2';
    const longAddress='Synthetic address '.repeat(15)+'ADDRESS END';
    const exportData:ProjectReportData={
      ...data,
      project:{...data.project,title:'Synthetic project '.repeat(10)+'TITLE END',regulatory_program:'SYNTHETIC PROGRAMME'},
      client:{...data.client!,address:longAddress},
      samples:data.samples.map((sample,i)=>({...sample,location:i===0?location:'Distinct location '+i,collection_date:'2026-12-0'+(i+1)})),
    };
    const workbook=await buildCOAWorkbook(exportData,options);
    const restored=new ExcelJS.Workbook();
    await restored.xlsx.load(await workbook.xlsx.writeBuffer());
    const inventory=restored.getWorksheet('Sample Register')!;
    expect(inventory).toBeDefined();
    expect(inventory.rowCount).toBe(6);
    expect(inventory.getRow(3).values).toEqual([undefined,'Sample ID','Field ID','Matrix','Location','Depth','Collected']);
    for (const [i,sample] of exportData.samples.entries()) {
      const cells=inventory.getRow(i+4);
      expect(cells.getCell(1).value).toBe(sample.sample_id);
      expect(cells.getCell(2).value).toBe(sample.field_id);
      expect(cells.getCell(3).value).toBe(sample.matrix);
      expect(cells.getCell(4).value).toBe(sample.location);
      expect(cells.getCell(4).type).toBe(ExcelJS.ValueType.String);
      expect(cells.getCell(5).value).toBe(sample.depth);
      expect(cells.getCell(6).value).toBe(sample.collection_date);
    }
    expect(inventory.pageSetup.printTitlesRow).toBe('1:3');
    expect(inventory.pageSetup.orientation).toBe('landscape');
    expect(inventory.views[0].state).toBe('frozen');
    const cover=restored.getWorksheet('Cover Page')!;
    const labels=new Map<string,ExcelJS.CellValue>();
    cover.eachRow(row=>{const label=row.getCell(1).value;if(typeof label==='string')labels.set(label,row.getCell(2).value)});
    expect(labels.get('Approved Results:')).toBe(3);
    expect(labels.get('Distinct Parameter Labels:')).toBe(1);
    expect(labels.get('Total Samples Analyzed:')).toBe(3);
    expect(labels.get('Address:')).toBe(longAddress);
    expect(labels.get('Regulatory Program:')).toBe('SYNTHETIC PROGRAMME');
    let addressHeight=0;
    cover.eachRow(row=>{if(row.getCell(1).value==='Address:'){expect(row.getCell(2).alignment.wrapText).toBe(true);addressHeight=row.height??0;}});
    expect(addressHeight).toBeGreaterThan(50);
    for(const sheet of restored.worksheets) expect(sheet.headerFooter.oddFooter).toContain('WORKING COPY - NOT ISSUED');
    const results=restored.worksheets.find(s=>s.name.includes('surface_water'))!;
    expect(results.pageSetup.printTitlesRow).toBe('1:3');
    expect(results.pageSetup.printTitlesColumn).toBe('A:C');
  });
});
