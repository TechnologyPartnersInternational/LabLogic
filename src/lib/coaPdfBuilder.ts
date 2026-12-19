import { formatLabDate } from '@/lib/labDates';
import jsPDF from 'jspdf';
import autoTable from 'jspdf-autotable';
import type { ProjectReportData, ApprovedResultData } from '@/hooks/useReportData';
import type { LabSettings } from '@/hooks/useLabSettings';
import { matrixLabel } from '@/constants/matrices';
import { workingCopyTables } from './workingCopyTables';
import { decodeCertificateLogo, type CertificateLogoRaster } from '../../supabase/functions/_shared/certificateLogo';

import { formatScientificPdfText } from '../../supabase/functions/_shared/pdfScientificText';

const sanitize = (s: string | null | undefined): string => s == null ? '' : formatScientificPdfText(s);

export interface COAPdfOptions {
  includeMethodInfo: boolean;
  includeMDLs: boolean;
  groupByLabSection: boolean;
  organization?: {
    name: string;
    accreditation?: string | null;
    logo_url?: string | null;
  } | null;
  labSettings?: LabSettings | null;
}

const COLORS = {
  primary: [15, 23, 41] as [number, number, number],   // dark navy #0f1729
  accent:  [37, 99, 235] as [number, number, number],   // blue
  light:   [241, 245, 249] as [number, number, number], // slate-100
  border:  [203, 213, 225] as [number, number, number], // slate-300
  muted:   [100, 116, 139] as [number, number, number], // slate-500
  text:    [15, 23, 41] as [number, number, number],
  white:   [255, 255, 255] as [number, number, number],
};

type WorkingLogo = { data: string; w: number; h: number; format:'PNG' } | { data: CertificateLogoRaster; w: number; h: number; format:'RGBA' };

const getSetting = (
  settings: COAPdfOptions['labSettings'],
  key: string,
  fallback = ''
): string => (settings?.[key as keyof LabSettings] as string) || fallback;

async function loadImageAsDataUrl(url: string): Promise<{ data: string; w: number; h: number } | null> {
  try {
    const res = await fetch(url, { mode: 'cors' });
    if (!res.ok) return null;
    const blob = await res.blob();
    return await new Promise((resolve) => {
      const reader = new FileReader();
      reader.onload = () => {
        const img = new Image();
        img.onload = () => resolve({ data: reader.result as string, w: img.width, h: img.height });
        img.onerror = () => resolve(null);
        img.src = reader.result as string;
      };
      reader.onerror = () => resolve(null);
      reader.readAsDataURL(blob);
    });
  } catch {
    return null;
  }
}

const formatDate = (d: string | null | undefined): string => {
  if (!d) return '-';
  return formatLabDate(d);
};

const formatValue = (r: ApprovedResultData): string => {
  return sanitize(r.report_value);
};

function drawHeader(
  doc: jsPDF,
  opts: COAPdfOptions,
  logo: WorkingLogo | null,
  pageW: number
) {
  // Top accent bar
  doc.setFillColor(...COLORS.primary);
  doc.rect(0, 0, pageW, 22, 'F');
  doc.setFillColor(...COLORS.accent);
  doc.rect(0, 22, pageW, 1.2, 'F');

  const labName = sanitize(getSetting(opts.labSettings, 'lab_name', opts.organization?.name || 'Laboratory'));
  const accred = sanitize(opts.organization?.accreditation || getSetting(opts.labSettings, 'lab_accreditation', ''));

  // Logo (left)
  let textX = 14;
  if (logo) {
    const targetW = Math.min(60, (logo.w / logo.h) * 14);
    const targetH = targetW * logo.h / logo.w;
    if (logo.format==='RGBA') {
      // A configured certificate logo is authoritative; fail the export if
      // it cannot be rendered rather than silently showing the wrong brand.
      doc.addImage(logo.data, 'RGBA', 14, 4, targetW, targetH, 'certificate-brand-v1');
      textX = 14 + targetW + 5;
    } else {
      try {
        doc.addImage(logo.data, 'PNG', 14, 4, targetW, targetH);
        textX = 14 + targetW + 5;
      } catch { /* legacy working-copy logo unavailable */ }
    }
  }

  doc.setTextColor(...COLORS.white);
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(13);
  // The full laboratory name is retained in the paginated cover. Never
  // let a long name overwrite the working-copy status in the page header.
  const labelWidth = pageW - 14 - doc.getTextWidth('ANALYTICAL WORKING COPY') - textX - 16;
  doc.text(doc.getTextWidth(labName) <= labelWidth ? labName : 'Laboratory details on cover', textX, 11);
  if (accred) {
    doc.setFont('helvetica', 'normal');
    doc.setFontSize(8);
    doc.text(doc.getTextWidth(accred) <= labelWidth ? accred : 'Accreditation details on cover', textX, 17);
  }

  // Right: COA title
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(11);
  doc.text('ANALYTICAL WORKING COPY', pageW - 14, 11, { align: 'right' });
  doc.setFont('helvetica', 'normal');
  doc.setFontSize(8);
  doc.text('Not an issued certificate', pageW - 14, 17, { align: 'right' });
}

function drawFooter(doc: jsPDF, pageW: number, pageH: number, legacyWorkingCopy: boolean) {
  const totalPages = doc.getNumberOfPages();
  for (let i = 1; i <= totalPages; i++) {
    doc.setPage(i);
    doc.setDrawColor(...COLORS.border);
    doc.setLineWidth(0.3);
    doc.line(14, pageH - 14, pageW - 14, pageH - 14);
    doc.setFontSize(7.5);
    doc.setTextColor(...COLORS.muted);
    doc.setFont('helvetica', 'normal');
    doc.text(legacyWorkingCopy ? 'UNVERIFIED LEGACY WORKING COPY - CURRENT CATALOGUE - NOT ISSUED' : 'WORKING COPY - NOT ISSUED', 14, pageH - 9);
    doc.text(`Page ${i} of ${totalPages}`, pageW - 14, pageH - 9, { align: 'right' });
    // small disclaimer on page 1 footer area only
    if (i === 1) {
      doc.setFontSize(7);
      doc.text(
        'This certificate shall not be reproduced except in full, without written approval from the laboratory.',
        pageW / 2, pageH - 5, { align: 'center' }
      );
    }
  }
}

const HEADER_RESERVE = 30;
const FOOTER_RESERVE = 18;
const lastTableY = (doc: jsPDF): number =>
  (doc as unknown as { lastAutoTable?: { finalY: number } }).lastAutoTable?.finalY ?? HEADER_RESERVE;

function nextTableY(doc: jsPDF, reserve = 24): number {
  const y = lastTableY(doc) + 8;
  if (y > doc.internal.pageSize.getHeight() - FOOTER_RESERVE - reserve) {
    doc.addPage();
    return HEADER_RESERVE + 6;
  }
  return y;
}

function drawCoverPage(doc: jsPDF, data: ProjectReportData, opts: COAPdfOptions) {
  // Fixed-height boxes previously allowed wrapped titles/addresses to overlap
  // the next record. AutoTable measures actual lines and paginates long fields.
  const metadata: Array<[string,string]> = [
    ['Laboratory', sanitize(getSetting(opts.labSettings, 'lab_name', opts.organization?.name || 'Laboratory'))],
    ['Accreditation', sanitize(opts.organization?.accreditation || getSetting(opts.labSettings, 'lab_accreditation', '')) || '-'],
    ['Recorded laboratory manager (contact)', sanitize(getSetting(opts.labSettings, 'lab_manager_name')) || 'Not recorded'],
    ['Recorded QA contact', sanitize(getSetting(opts.labSettings, 'lab_qa_contact_name')) || 'Not recorded'],
    ['Document status', data.summary.legacyWorkingCopy
      ? 'UNVERIFIED LEGACY WORKING COPY - CURRENT CATALOGUE - NOT ISSUED'
      : 'ANALYTICAL WORKING COPY - NOT ISSUED'],
    ['Project', sanitize(data.project.title)],
    ['Project Code', sanitize(data.project.code)],
    ['Client', sanitize(data.client?.name) || '-'],
    ['Contact', sanitize(data.client?.contact_name) || '-'],
    ['Email', sanitize(data.client?.email) || '-'],
    ['Address', sanitize(data.client?.address) || '-'],
    ['Location', sanitize(data.project.location) || '-'],
    ['Collection', formatDate(data.project.sample_collection_date)],
    ['Receipt', formatDate(data.project.sample_receipt_date)],
    ['Analysis', formatDate(data.project.analysis_start_date) + ' - ' + formatDate(data.project.analysis_end_date)],
    ['Regulatory Program', sanitize(data.project.regulatory_program) || '-'],
    ['Recorded release date', data.project.results_issued_date || 'Not recorded'],
    ['Samples', String(data.summary.totalSamples)],
    ['Approved Results', String(data.summary.approvedResults)],
    ['Parameters', String(new Set(data.results.map(r => r.parameter_abbr)).size)],
    ['Methods', String(new Set(data.results.map(r => r.method_code)).size)],
  ];
  autoTable(doc,{
    startY: HEADER_RESERVE + 6,
    head: [['Project and client information','Recorded value']],
    body: metadata,
    theme: 'grid',
    headStyles: { fillColor: COLORS.primary, textColor: COLORS.white, fontStyle:'bold' },
    bodyStyles: { fontSize: 9, textColor: COLORS.text, cellPadding: 2 },
    alternateRowStyles: { fillColor: COLORS.light },
    styles: { lineColor: COLORS.border, lineWidth: 0.2, overflow:'linebreak' },
    columnStyles: { 0: { cellWidth: 54, fontStyle:'bold' } },
    rowPageBreak:'avoid',
    margin: { left:14, right:14, top:HEADER_RESERVE, bottom:FOOTER_RESERVE },
  });

  const sampleRows = data.samples.map(sample => [
    sanitize(sample.sample_id), sanitize(sample.field_id || '-'),
    sanitize(matrixLabel(sample.matrix)), sanitize(sample.location || '-'),
    sanitize(sample.depth || '-'), formatDate(sample.collection_date),
  ]);
  autoTable(doc, {
    startY: nextTableY(doc),
    head: [['Lab ID', 'Field ID', 'Matrix', 'Location', 'Depth', 'Collected']],
    body: sampleRows,
    theme: 'grid',
    headStyles: { fillColor: COLORS.primary, textColor: COLORS.white, fontStyle: 'bold', fontSize: 8.5, halign: 'left' },
    bodyStyles: { fontSize: 8, textColor: COLORS.text, cellPadding: 2 },
    alternateRowStyles: { fillColor: COLORS.light },
    styles: { lineColor: COLORS.border, lineWidth: 0.2, overflow:'linebreak' },
    rowPageBreak: 'avoid',
    margin: { left:14, right:14, top:HEADER_RESERVE, bottom:FOOTER_RESERVE },
  });
}

interface ParamMeta {
  abbr: string;
  name: string;
  unit: string;
  mdl: number;
  loq: number;
  method: string;
  lab_section: string;
}

function buildParameterMatrix(results: ApprovedResultData[]) {
  const paramMap = new Map<string, ParamMeta>();
  for (const r of results) {
    if (!paramMap.has(r.parameter_abbr)) {
      paramMap.set(r.parameter_abbr, {
        abbr: r.parameter_abbr,
        name: r.parameter_name,
        unit: r.canonical_unit || '',
        mdl: r.mdl,
        loq: r.loq,
        method: r.method_code,
        lab_section: r.lab_section,
      });
    }
  }
  // Pivot results by sample
  const bySample = new Map<string, Map<string, ApprovedResultData>>();
  for (const r of results) {
    if (!bySample.has(r.sample_id)) bySample.set(r.sample_id, new Map());
    bySample.get(r.sample_id)!.set(r.parameter_abbr, r);
  }
  return { paramMap, bySample };
}

function drawResultsTable(
  doc: jsPDF,
  title: string,
  params: ParamMeta[],
  samples: ProjectReportData['samples'],
  bySample: Map<string, Map<string, ApprovedResultData>>,
  opts: COAPdfOptions
) {
  // Reserve space for the section heading, table header and first result.
  let startY = nextTableY(doc, 50);
  // Section title
  doc.setFontSize(12);
  doc.setFont('helvetica', 'bold');
  doc.setTextColor(...COLORS.primary);
  doc.text(title, 14, startY);
  startY += 2;

  const head = [['Lab ID', 'Field ID', 'Matrix', 'Depth', ...params.map(p => sanitize(p.abbr))]];
  const foot = [
    ['', '', '', 'Parameter', ...params.map(p => sanitize(p.name))],
    ['', '', '', 'Department', ...params.map(p => sanitize(p.lab_section))],
    ['', '', '', 'Unit', ...params.map(p => sanitize(p.unit))],
  ];
  if (opts.includeMDLs) {
    foot.push(['', '', '', 'MDL', ...params.map(p => String(p.mdl))]);
    foot.push(['', '', '', 'LOQ', ...params.map(p => String(p.loq))]);
  }
  if (opts.includeMethodInfo) foot.push(['', '', '', 'Method', ...params.map(p => sanitize(p.method))]);

  // Body
  const orderedSamples = samples.filter(s => params.some(p => bySample.get(s.id)?.has(p.abbr)));
  const body = orderedSamples.map(s => {
    const row: string[] = [
      sanitize(s.sample_id),
      sanitize(s.field_id || ''),
      sanitize(matrixLabel(s.matrix)),
      sanitize(s.depth || ''),
    ];
    const sampleRes = bySample.get(s.id);
    for (const p of params) {
      const r = sampleRes?.get(p.abbr);
      row.push(r ? formatValue(r) : '-');
    }
    return row;
  });

  autoTable(doc, {
    startY: startY + 2,
    head,
    body,
    foot,
    showFoot: 'lastPage',
    footStyles: { fillColor: COLORS.light, textColor: COLORS.text, fontSize: 7, fontStyle: 'normal', halign: 'center' },
    theme: 'grid',
    headStyles: {
      fillColor: COLORS.primary, textColor: COLORS.white,
      fontStyle: 'bold', fontSize: 7.5, halign: 'center', valign: 'middle',
      cellPadding: 1.6,
    },
    bodyStyles: { fontSize: 7.5, textColor: COLORS.text, cellPadding: 1.6, halign: 'center' },
    alternateRowStyles: { fillColor: COLORS.light },
    styles: { lineColor: COLORS.border, lineWidth: 0.15, overflow: 'linebreak' },
    columnStyles: {
      0: { halign: 'left', fontStyle: 'bold', cellWidth: 26 },
      1: { halign: 'left', cellWidth: 22 },
      2: { halign: 'left', cellWidth: 22 },
      3: { halign: 'left', cellWidth: 17 },
    },
    margin: { left: 8, right: 8, top: HEADER_RESERVE, bottom: FOOTER_RESERVE },
    rowPageBreak: 'avoid',
    didParseCell: (cellData) => {
      if (cellData.section === 'head' && cellData.row.index > 0) {
        cellData.cell.styles.fillColor = COLORS.light as unknown as string;
        cellData.cell.styles.textColor = COLORS.muted as unknown as string;
        cellData.cell.styles.fontStyle = 'normal';
        cellData.cell.styles.fontSize = 7;
      }
      // Highlight below-MDL values
      if (cellData.section === 'body' && typeof cellData.cell.raw === 'string' && cellData.cell.raw.startsWith('<')) {
        cellData.cell.styles.textColor = COLORS.muted as unknown as string;
        cellData.cell.styles.fontStyle = 'italic';
      }
    },
  });
}

function drawSignatureBlock(doc: jsPDF, data: ProjectReportData) {
  // Keep long releaser names and notes out of the footer margin.
  autoTable(doc, {
    startY: nextTableY(doc),
    head: [['Release record (not a certificate signature)']],
    body: [
      [sanitize('Recorded release by: ' + (data.project.released_by_name || 'Not recorded'))],
      ['Recorded release date: ' + (data.project.results_issued_date || 'Not recorded')],
      ['MDL: Method Detection Limit. LOQ: Limit of Quantification. ND: recorded non-detect. <LOQ: below quantitation.'],
      ['<MDL and <LOQ denote recorded qualifiers; explicit numeric reporting bounds are preserved.'],
    ],
    theme: 'grid',
    headStyles: { fillColor:COLORS.primary, textColor:COLORS.white },
    bodyStyles: { fontSize:9, textColor:COLORS.text, cellPadding:2 },
    styles: { overflow:'linebreak', lineColor:COLORS.border },
    rowPageBreak:'avoid',
    margin: { left:14, right:14, top:HEADER_RESERVE, bottom:FOOTER_RESERVE },
  });
}

export async function buildCOAPdf(
  data: ProjectReportData,
  opts: COAPdfOptions
): Promise<jsPDF> {
  const tables = workingCopyTables(data.samples, data.results);
  const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
  const pageW = doc.internal.pageSize.getWidth();
  const pageH = doc.internal.pageSize.getHeight();

  // Logo
  let logo: WorkingLogo | null = null;
  const configuredLogo=opts.labSettings?.lab_certificate_logo_rgb;
  if (configuredLogo) {
    const raster=decodeCertificateLogo(configuredLogo);
    logo={data:raster,w:raster.width,h:raster.height,format:'RGBA'};
  } else if (configuredLogo===undefined && opts.organization?.logo_url) {
    // Existing organization logo remains a legacy working-copy fallback.
    // An explicit empty certificate logo suppresses this fallback.
    const legacy=await loadImageAsDataUrl(opts.organization.logo_url);
    if(legacy)logo={...legacy,format:'PNG'};
  }

  // The cover and subsequent tables may span any number of pages.
  drawCoverPage(doc, data, opts);

  // Each matrix has its own method/limit metadata and depth-specific rows.
  for (const table of tables) {
    const { paramMap, bySample } = buildParameterMatrix(table.results);
    const sections = new Map<string, ParamMeta[]>();
    for (const meta of paramMap.values()) {
      const section = opts.groupByLabSection ? meta.lab_section : 'All results';
      if (!sections.has(section)) sections.set(section, []);
      sections.get(section)!.push(meta);
    }
    for (const [section, params] of sections) {
      const title = sanitize('Analytical Results: ' + table.matrix + ' - ' + section);
      const chunks: ParamMeta[][] = [];
      for (let i = 0; i < params.length; i += 10) chunks.push(params.slice(i, i + 10));
      chunks.forEach((chunk, idx) => {
        const t = chunks.length > 1 ? title + ' (Part ' + (idx+1) + ' of ' + chunks.length + ')' : title;
        drawResultsTable(doc,t,chunk,table.samples,bySample,opts);
      });
    }
  }

  // Signature & notes
  drawSignatureBlock(doc, data);

  // Decorate every physical page once after pagination, including inventory,
  // long metadata and release-record pages created by AutoTable.
  for (let page=1; page<=doc.getNumberOfPages(); page++) {
    doc.setPage(page);
    drawHeader(doc, opts, logo, pageW);
  }
  drawFooter(doc, pageW, pageH, data.summary.legacyWorkingCopy === true);

  return doc;
}

export function downloadPdf(doc: jsPDF, fileName: string) {
  doc.save(fileName);
}
