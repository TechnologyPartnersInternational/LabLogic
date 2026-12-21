import ExcelJS from 'exceljs';
import { ProjectReportData } from '@/hooks/useReportData';
import { LabSettings } from '@/hooks/useLabSettings';
import appLogoUrl from '@/assets/lablogic-logo.png';
import { workingCopyTables } from './workingCopyTables';
import { certificateLogoPng } from './certificateLogoBrowser';

interface SampleInfo {
  id: string;
  sample_id: string;
  field_id: string | null;
  matrix: string;
  depth: string | null;
}

interface ResultInfo {
  sample_id: string;
  sample_name: string;
  field_id: string | null;
  matrix: string;
  parameter_abbr: string;
  parameter_name: string;
  report_value: string;
  canonical_unit: string | null;
  mdl: number;
  loq: number;
  method_code: string;
  lab_section: string;
}

// Color palette
const COLORS = {
  darkBlue: '1a365d',
  mediumBlue: '2c5282',
  lightBlue: 'e2e8f0',
  veryLightBlue: 'f7fafc',
  white: 'ffffff',
  black: '000000',
  gray: '718096',
  lightGray: 'edf2f7',
  gold: 'd69e2e',
};

// Border styles
const thickBorder: Partial<ExcelJS.Border> = { style: 'medium', color: { argb: COLORS.darkBlue } };
const thinBorder: Partial<ExcelJS.Border> = { style: 'thin', color: { argb: COLORS.gray } };

export async function buildCOAWorkbook(
  reportData: ProjectReportData,
  options: {
    includeMethodInfo: boolean;
    includeMDLs: boolean;
    groupByLabSection: boolean;
    labSettings?: LabSettings;
  }
): Promise<ExcelJS.Workbook> {
  const tables = workingCopyTables(reportData.samples, reportData.results);
  const labName = options.labSettings?.lab_name || 'Laboratory';
  
  const workbook = new ExcelJS.Workbook();
  workbook.creator = labName;
  workbook.created = new Date();

  // Create Cover Sheet
  await createCoverSheet(workbook, reportData, options.labSettings);

  // Matrix-specific sheets preserve method/limit variations and stable sample identities.
  let sheetIndex = 0;
  for (const table of tables) {
    const sections = new Map<string, typeof table.results>();
    for (const result of table.results) {
      const section = options.groupByLabSection ? result.lab_section : 'All Results';
      if (!sections.has(section)) sections.set(section, []);
      sections.get(section)!.push(result);
    }
    for (const [section, sectionResults] of sections) {
      const heading = table.matrix + ' - ' + section;
      // A unique numeric prefix remains even after Excel's 31-character truncation.
      const safeHeading = [...heading].map(ch => ':\\/?*[]'.includes(ch) ? ' ' : ch).join('');
      const tabName = (++sheetIndex + ' ' + safeHeading).substring(0,31).trim().replace(/'+$/, '');
      createResultsSheet(workbook, tabName, heading, reportData.project.title,
        sectionResults, table.samples, options, reportData.summary.legacyWorkingCopy === true);
    }
  }

  createSampleInventory(workbook, reportData);
  for (const sheet of workbook.worksheets) {
    sheet.headerFooter.oddFooter = '&LWORKING COPY - NOT ISSUED&RPage &P of &N';
  }
  return workbook;
}

// Keep the same sample identity and recorded location/date evidence as the PDF.
// Cells receive strings, not formula or hyperlink objects.
function createSampleInventory(workbook: ExcelJS.Workbook, data: ProjectReportData) {
  const sheet = workbook.addWorksheet('Sample Register', {
    properties: { tabColor: { argb: COLORS.darkBlue } },
    pageSetup: { paperSize: 9, orientation: 'landscape', fitToPage: true, fitToWidth: 1, fitToHeight: 0 },
  });
  sheet.columns = [22, 22, 22, 40, 16, 18].map(width => ({ width }));
  sheet.mergeCells('A1:F1');
  const title = sheet.getCell('A1');
  title.value = data.summary.legacyWorkingCopy
    ? 'UNVERIFIED LEGACY WORKING COPY - CURRENT CATALOGUE - NOT ISSUED'
    : 'ANALYTICAL WORKING COPY - NOT ISSUED';
  title.font = { bold: true, size: 14, color: { argb: COLORS.darkBlue } };
  title.alignment = { wrapText: true, vertical: 'middle' };
  sheet.getRow(1).height = 30;
  sheet.mergeCells('A2:F2');
  const project = sheet.getCell('A2');
  project.value = data.project.code + ' - ' + data.project.title;
  project.alignment = { wrapText: true, vertical: 'top' };
  sheet.getRow(2).height = wrappedHeight(String(project.value), 110, 12);
  const header = sheet.getRow(3);
  header.values = ['Sample ID', 'Field ID', 'Matrix', 'Location', 'Depth', 'Collected'];
  header.eachCell(cell => {
    cell.font = { bold: true, color: { argb: COLORS.white } };
    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: COLORS.darkBlue } };
    cell.alignment = { wrapText: true, vertical: 'middle' };
  });
  header.height = 24;
  for (const sample of data.samples) {
    const row = sheet.addRow([sample.sample_id, sample.field_id ?? '', sample.matrix,
      sample.location ?? '', sample.depth ?? '', sample.collection_date]);
    let height = 18;
    row.eachCell((cell, col) => {
      cell.alignment = { wrapText: true, vertical: 'top' };
      height = Math.max(height, wrappedHeight(String(cell.value ?? ''), sheet.getColumn(col).width ?? 15, 11));
    });
    row.height = height;
  }
  sheet.views = [{ state: 'frozen', ySplit: 3 }];
  sheet.pageSetup.printTitlesRow = '1:3';
  sheet.pageSetup.printArea = 'A1:F' + sheet.rowCount;
}

// Conservative explicit heights for wrapped cells, within Excel's row limit.
// Preserve the complete underlying text even for unusually long values.
function wrappedHeight(value: string, width: number, fontSize = 11): number {
  const chars = Math.max(1, Math.floor(width * 0.8));
  const lines = value.split(/\r\n|\r|\n/).reduce((n, line) =>
    n + Math.max(1, Math.ceil(Array.from(line).length / chars)), 0);
  return Math.min(409, Math.max(18, lines * (fontSize + 4) + 4));
}

async function createCoverSheet(workbook: ExcelJS.Workbook, reportData: ProjectReportData, labSettings?: LabSettings) {
  const labName = labSettings?.lab_name || 'Laboratory';
  const labTagline = labSettings?.lab_tagline || 'Environmental Laboratory Services';
  const labAccreditation = labSettings?.lab_accreditation || '';
  
  const sheet = workbook.addWorksheet('Cover Page', {
    properties: { tabColor: { argb: COLORS.darkBlue } },
  });

  // Set column widths
  sheet.columns = [
    { width: 30 },
    { width: 50 },
  ];

  // Use the same configured laboratory raster as the issued PDF. Explicit
  // removal must not fall back to unrelated branding. The prior application
  // logo is retained only for unconfigured legacy working copies.
  const configuredLogo=labSettings?.lab_certificate_logo_rgb;
  if (configuredLogo) {
    const imageId=workbook.addImage({base64:certificateLogoPng(configuredLogo),extension:'png'});
    sheet.addImage(imageId,{tl:{col:0,row:0},ext:{width:160,height:80}});
  } else if (configuredLogo===undefined) try {
    const response = await fetch(appLogoUrl);
    const blob = await response.blob();
    const arrayBuffer = await blob.arrayBuffer();
    const base64 = btoa(
      new Uint8Array(arrayBuffer).reduce((data, byte) => data + String.fromCharCode(byte), '')
    );
    
    const imageId = workbook.addImage({
      base64,
      extension: 'png',
    });

    sheet.addImage(imageId, {
      tl: { col: 0, row: 0 },
      ext: { width: 280, height: 80 },
    });
  } catch (e) {
    console.warn('Could not load logo:', e);
  }

  // Starting row after logo
  let row = 5;

  // Company Header - use configurable lab name
  const companyRow = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  companyRow.getCell(1).value = labName.toUpperCase();
  companyRow.getCell(1).font = { bold: true, size: 18, color: { argb: COLORS.darkBlue } };
  companyRow.getCell(1).alignment = { horizontal: 'center' };
  companyRow.height = 28;
  row++;

  const taglineRow = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  taglineRow.getCell(1).value = labTagline;
  taglineRow.getCell(1).font = { italic: true, size: 12, color: { argb: COLORS.gray } };
  taglineRow.getCell(1).alignment = { horizontal: 'center' };
  row++;

  // Accreditation line if available
  if (labAccreditation) {
    const accredRow = sheet.getRow(row);
    sheet.mergeCells(`A${row}:B${row}`);
    accredRow.getCell(1).value = labAccreditation;
    accredRow.getCell(1).font = { italic: true, size: 10, color: { argb: COLORS.gold } };
    accredRow.getCell(1).alignment = { horizontal: 'center' };
  }
  row++;

  // Divider
  const divider1 = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  divider1.getCell(1).border = { bottom: thickBorder };
  row += 2;

  // COA Title
  const titleRow = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  titleRow.getCell(1).value = reportData.summary.legacyWorkingCopy
    ? 'UNVERIFIED LEGACY WORKING COPY - NOT ISSUED' : 'ANALYTICAL WORKING COPY - NOT ISSUED';
  titleRow.getCell(1).font = { bold: true, size: reportData.summary.legacyWorkingCopy ? 15 : 22, color: { argb: COLORS.darkBlue } };
  titleRow.getCell(1).alignment = { horizontal: 'center' };
  titleRow.height = 35;
  row++;

  if (reportData.summary.legacyWorkingCopy) {
    sheet.mergeCells(`A${row}:B${row}`);
    const warning = sheet.getCell(`A${row}`);
    warning.value = 'Approval-time metadata missing. Current catalogue used. Not an issued certificate.';
    warning.alignment = { wrapText: true, horizontal: 'center' };
    warning.font = { italic: true, size: 11 };
    sheet.getRow(row).height = 30;
    row++;
  }

  // Project title subtitle
  const subtitleRow = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  subtitleRow.getCell(1).value = reportData.project.title;
  subtitleRow.getCell(1).font = { bold: true, size: 14, color: { argb: COLORS.mediumBlue } };
  subtitleRow.getCell(1).alignment = { horizontal: 'center', wrapText: true, vertical: 'top' };
  subtitleRow.height = wrappedHeight(reportData.project.title, 80, 14);
  row += 2;

  // Divider
  const divider2 = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  divider2.getCell(1).border = { bottom: thickBorder };
  row += 2;

  // Section helper
  const addSection = (title: string, data: [string, string | number | null][]) => {
    const headerRow = sheet.getRow(row);
    sheet.mergeCells(`A${row}:B${row}`);
    headerRow.getCell(1).value = title;
    headerRow.getCell(1).font = { bold: true, size: 13, color: { argb: COLORS.white } };
    headerRow.getCell(1).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: COLORS.darkBlue } };
    headerRow.getCell(1).alignment = { horizontal: 'left', indent: 1 };
    headerRow.height = 24;
    row++;

    data.forEach(([label, value], idx) => {
      const dataRow = sheet.getRow(row);
      dataRow.getCell(1).value = label;
      dataRow.getCell(1).font = { bold: true, size: 11, color: { argb: COLORS.darkBlue } };
      dataRow.getCell(2).value = value == null || value === '' ? 'N/A' : value;
      dataRow.getCell(2).alignment = { wrapText: true, vertical: 'top' };
      dataRow.height = wrappedHeight(String(dataRow.getCell(2).value), 50);
      dataRow.getCell(2).font = { size: 11 };
      
      // Alternating row colors
      const bgColor = idx % 2 === 0 ? COLORS.veryLightBlue : COLORS.white;
      dataRow.getCell(1).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: bgColor } };
      dataRow.getCell(2).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: bgColor } };
      
      // Borders
      dataRow.getCell(1).border = { left: thinBorder, right: thinBorder, bottom: thinBorder };
      dataRow.getCell(2).border = { right: thinBorder, bottom: thinBorder };
      
      row++;
    });
    row++;
  };

  if (labSettings?.lab_manager_name || labSettings?.lab_qa_contact_name) {
    addSection('RECORDED LABORATORY CONTACTS (NOT AUTHORIZATION)', [
      ['Laboratory Manager:', labSettings.lab_manager_name ?? null],
      ['QA Contact:', labSettings.lab_qa_contact_name ?? null],
    ]);
  }

  // Project Information
  addSection('PROJECT INFORMATION', [
    ['Project Code:', reportData.project.code],
    ['Project Title:', reportData.project.title],
    ['Location:', reportData.project.location],
    ['Regulatory Program:', reportData.project.regulatory_program],
  ]);

  // Client Information
  addSection('CLIENT INFORMATION', [
    ['Client Name:', reportData.client?.name],
    ['Address:', reportData.client?.address],
    ['Contact Person:', reportData.client?.contact_name],
    ['Email:', reportData.client?.email],
  ]);

  // Analysis Summary
  addSection('ANALYSIS SUMMARY', [
    ['Sample Collection Date:', reportData.project.sample_collection_date],
    ['Sample Receipt Date:', reportData.project.sample_receipt_date],
    ['Analysis Start Date:', reportData.project.analysis_start_date],
    ['Analysis End Date:', reportData.project.analysis_end_date],
    ['Recorded Release Date:', reportData.project.results_issued_date || 'Not recorded'],
    ['Recorded Release By:', reportData.project.released_by_name || 'Not recorded'],
    ['Total Samples Analyzed:', reportData.summary.totalSamples],
    ['Approved Results:', reportData.summary.approvedResults],
    ['Distinct Parameter Labels:', new Set(reportData.results.map(r => r.parameter_abbr)).size],
  ]);

  row++;

  // Footer divider
  const footerDivider = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  footerDivider.getCell(1).border = { bottom: thickBorder };
  row += 2;

  // Disclaimer
  const disc1 = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  disc1.getCell(1).value = 'This report shall not be reproduced except in full,';
  disc1.getCell(1).font = { italic: true, size: 10, color: { argb: COLORS.gray } };
  disc1.getCell(1).alignment = { horizontal: 'center' };
  row++;

  const disc2 = sheet.getRow(row);
  sheet.mergeCells(`A${row}:B${row}`);
  disc2.getCell(1).value = `without written approval from ${labName}.`;
  disc2.getCell(1).font = { italic: true, size: 10, color: { argb: COLORS.gray } };
  disc2.getCell(1).alignment = { horizontal: 'center' };
}

function createResultsSheet(
  workbook: ExcelJS.Workbook,
  sheetName: string,
  sectionName: string,
  projectTitle: string,
  results: ResultInfo[],
  samples: SampleInfo[],
  options: { includeMethodInfo: boolean; includeMDLs: boolean },
  legacyWorkingCopy: boolean
) {
  const sheet = workbook.addWorksheet(sheetName, {
    properties: { tabColor: { argb: COLORS.mediumBlue } },
  });

  // Get unique parameters
  const parameterSet = new Map<string, { unit: string; mdl: number; loq: number; method: string; name: string; section: string }>();
  for (const r of results) {
    if (!parameterSet.has(r.parameter_abbr)) {
      parameterSet.set(r.parameter_abbr, {
        unit: r.canonical_unit || '',
        mdl: r.mdl,
        loq: r.loq,
        method: r.method_code, name: r.parameter_name, section: r.lab_section,
      });
    }
  }
  const parameters = Array.from(parameterSet.keys());
  const paramMetadata = Array.from(parameterSet.values());

  // Get samples with results
  const sampleIdsWithResults = new Set(results.map(r => r.sample_id));
  const orderedSamples = samples.filter(s => sampleIdsWithResults.has(s.id));

  // Build result lookup
  const resultMap = new Map<string, Map<string, ResultInfo>>();
  for (const r of results) {
    if (!resultMap.has(r.sample_id)) {
      resultMap.set(r.sample_id, new Map());
    }
    resultMap.get(r.sample_id)!.set(r.parameter_abbr, r);
  }

  const fixedCols = 3; // Now Sample ID, Field ID, Depth
  const totalCols = fixedCols + parameters.length;
  let row = 1;

  // Title row
  sheet.mergeCells(row, 1, row, totalCols);
  const titleCell = sheet.getCell(row, 1);
  titleCell.value = `${legacyWorkingCopy ? 'UNVERIFIED LEGACY WORKING COPY - CURRENT CATALOGUE - NOT ISSUED' : 'WORKING COPY'} - ${sectionName} Results for ${projectTitle}`;
  titleCell.font = { bold: true, size: 16, color: { argb: COLORS.darkBlue } };
  titleCell.alignment = { horizontal: 'center', wrapText: true, vertical: 'top' };
  titleCell.border = { bottom: thickBorder };
  sheet.getRow(row).height = wrappedHeight(String(titleCell.value), 45 + parameters.length * 12, 16);
  row += 2;

  // Header row (parameters)
  const headerRowNum = row;
  const headers = ['Sample ID', 'Field ID', 'Depth', ...parameters];
  headers.forEach((header, colIdx) => {
    const cell = sheet.getCell(row, colIdx + 1);
    cell.value = header;
    cell.font = { bold: true, size: 11, color: { argb: COLORS.white } };
    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: COLORS.darkBlue } };
    cell.alignment = { horizontal: 'center', vertical: 'middle' };
    cell.border = {
      top: thickBorder,
      bottom: thickBorder,
      left: colIdx === 0 ? thickBorder : thinBorder,
      right: colIdx === headers.length - 1 ? thickBorder : thinBorder,
    };
  });
  sheet.getRow(row).height = 22;
  row++;

  // Data rows

  // We need to keep track of contiguous groupings for merging
  type MergeGroup = { startRow: number; endRow: number; sampleId: string; fieldId: string };
  const mergeGroups: MergeGroup[] = [];
  let currentGroup: MergeGroup | null = null;

  orderedSamples.forEach((sample, sampleIdx) => {
    const sampleResults = resultMap.get(sample.id);
    const isEvenRow = sampleIdx % 2 === 0;
    const bgColor = isEvenRow ? COLORS.white : COLORS.veryLightBlue;

    // Track contiguous merges based on exact match of sample_id and field_id
    if (!currentGroup) {
      currentGroup = { startRow: row, endRow: row, sampleId: sample.sample_id, fieldId: sample.field_id || '' };
    } else if (currentGroup.sampleId === sample.sample_id && currentGroup.fieldId === (sample.field_id || '')) {
      currentGroup.endRow = row;
    } else {
      mergeGroups.push({ ...currentGroup });
      currentGroup = { startRow: row, endRow: row, sampleId: sample.sample_id, fieldId: sample.field_id || '' };
    }

    // Fixed columns (Sample ID and Field ID will get overwritten by merge later, but write them anyway)
    const fixedData = [sample.sample_id, sample.field_id || '', sample.depth || ''];
    fixedData.forEach((val, colIdx) => {
      const cell = sheet.getCell(row, colIdx + 1);
      cell.value = val;
      cell.font = { size: 10 };
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: bgColor } };
      
      // We will re-apply distinct borders to merged groups in a second pass
      cell.border = {
        left: colIdx === 0 ? thickBorder : thinBorder,
        right: thinBorder,
        bottom: thinBorder,
      };
    });

    // Parameter columns
    parameters.forEach((param, paramIdx) => {
      const result = sampleResults?.get(param);
      const cell = sheet.getCell(row, fixedCols + paramIdx + 1);
      
      if (result) {
        cell.value = result.report_value;
      } else {
        cell.value = '';
      }
      
      cell.font = { size: 10 };
      cell.alignment = { horizontal: 'center' };
      
      // Alternating column colors within row
      const colIsEven = paramIdx % 2 === 0;
      let cellBg = bgColor;
      if (!isEvenRow && colIsEven) {
        cellBg = COLORS.lightBlue;
      } else if (isEvenRow && !colIsEven) {
        cellBg = COLORS.veryLightBlue;
      }
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: cellBg } };
      
      cell.border = {
        left: thinBorder,
        right: paramIdx === parameters.length - 1 ? thickBorder : thinBorder,
        bottom: thinBorder,
      };
    });

    row++;
  });

  // Push final group
  if (currentGroup) {
    mergeGroups.push(currentGroup);
  }

  // Execute rowspans / merged cells for fixed group columns (SampleID, FieldID)
  mergeGroups.forEach(group => {
    if (group.startRow < group.endRow) {
      // Merge Column 1 (Sample ID)
      sheet.mergeCells(group.startRow, 1, group.endRow, 1);
      const sampleCell = sheet.getCell(group.startRow, 1);
      sampleCell.alignment = { vertical: 'middle', horizontal: 'center' };
      // Paint full thick border strictly bounding this merged box
      sampleCell.border = { top: thinBorder, left: thickBorder, bottom: thinBorder, right: thinBorder };

      // Merge Column 2 (Field ID)
      sheet.mergeCells(group.startRow, 2, group.endRow, 2);
      const fieldCell = sheet.getCell(group.startRow, 2);
      fieldCell.alignment = { vertical: 'middle', horizontal: 'center' };
      fieldCell.border = { top: thinBorder, left: thinBorder, bottom: thinBorder, right: thinBorder };
    }
  });

  // Bottom border for last data row
  for (let col = 1; col <= totalCols; col++) {
    const cell = sheet.getCell(row - 1, col);
    cell.border = {
      ...cell.border,
      bottom: thickBorder,
    };
  }

  row++;

  // Analytical metadata belongs beneath the result rows, not inside the header.
  for (const [label, values] of [['Parameter',paramMetadata.map(p=>p.name)],['Department',paramMetadata.map(p=>p.section)]] as const) {
    ['', '', label+':', ...values].forEach((value,colIdx)=>{
      const cell=sheet.getCell(row,colIdx+1);
      cell.value=value;
      cell.font={size:10,color:{argb:COLORS.gray}};
      cell.alignment={wrapText:true};
    });
    row++;
  }
  // Units row - styled prominently
  const unitsData = ['', '', 'Unit:', ...paramMetadata.map(p => p.unit || 'N/A')];
  unitsData.forEach((val, colIdx) => {
    const cell = sheet.getCell(row, colIdx + 1);
    cell.value = val;
    cell.font = { bold: colIdx >= fixedCols - 1, size: 10, color: { argb: colIdx >= fixedCols - 1 ? COLORS.mediumBlue : COLORS.gray } };
    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: COLORS.lightBlue } };
    cell.alignment = { horizontal: 'center', vertical: 'middle' };
    cell.border = { 
      left: colIdx === 0 ? thickBorder : thinBorder, 
      right: colIdx === unitsData.length - 1 ? thickBorder : thinBorder, 
      bottom: thinBorder 
    };
  });
  sheet.getRow(row).height = 18;
  row++;

  // MDL/LOQ rows
  if (options.includeMDLs) {
    const mdlData = ['', '', 'MDL:', ...paramMetadata.map(p => p.mdl.toString())];
    mdlData.forEach((val, colIdx) => {
      const cell = sheet.getCell(row, colIdx + 1);
      cell.value = val;
      cell.font = { italic: true, size: 10, color: { argb: COLORS.gray } };
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: COLORS.lightGray } };
      cell.border = { left: thinBorder, right: thinBorder, bottom: thinBorder };
    });
    row++;

    const loqData = ['', '', 'LOQ:', ...paramMetadata.map(p => p.loq.toString())];
    loqData.forEach((val, colIdx) => {
      const cell = sheet.getCell(row, colIdx + 1);
      cell.value = val;
      cell.font = { italic: true, size: 10, color: { argb: COLORS.gray } };
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: COLORS.lightBlue } };
      cell.border = { left: thinBorder, right: thinBorder, bottom: thinBorder };
    });
    row++;
  }

  // Method row
  if (options.includeMethodInfo) {
    const methodData = ['', '', 'Method:', ...paramMetadata.map(p => p.method)];
    methodData.forEach((val, colIdx) => {
      const cell = sheet.getCell(row, colIdx + 1);
      cell.value = val;
      cell.font = { italic: true, size: 10, color: { argb: COLORS.gray } };
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: COLORS.lightGray } };
      cell.border = { left: thinBorder, right: thinBorder, bottom: thickBorder };
    });
    row++;
  }

  row++;
  // Footer
  sheet.mergeCells(row, 1, row, totalCols);
  const footerCell = sheet.getCell(row, 1);
  footerCell.value = '─── End of Results ───';
  footerCell.font = { italic: true, size: 10, color: { argb: COLORS.gray } };
  footerCell.alignment = { horizontal: 'center' };

  // Set column widths
  sheet.getColumn(1).width = 15; // Sample ID
  sheet.getColumn(2).width = 15; // Field ID
  sheet.getColumn(3).width = 15; // Depth
  for (let i = 0; i < parameters.length; i++) {
    sheet.getColumn(fixedCols + i + 1).width = 12;
  }

  // Freeze header rows
  sheet.views = [{ state: 'frozen', ySplit: headerRowNum, xSplit: fixedCols }];
  sheet.pageSetup.paperSize = 9;
  sheet.pageSetup.orientation = 'landscape';
  sheet.pageSetup.printTitlesRow = '1:' + headerRowNum;
  sheet.pageSetup.printTitlesColumn = 'A:C';
}

export async function downloadWorkbook(workbook: ExcelJS.Workbook, filename: string) {
  const buffer = await workbook.xlsx.writeBuffer();
  const blob = new Blob([buffer], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  link.click();
  URL.revokeObjectURL(url);
}
