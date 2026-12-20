import { useState, useRef, useEffect } from 'react';
import { bulkCellAction, bulkPreviewStillCurrent, bulkPreviewPage, type BulkPreviewRow } from '@/lib/bulkPreview';
import { isReservedCalculationTarget } from './PersistHardnessPanel';
import { canEditMeasuredDraft } from '@/lib/analystNoteAccess';
import { entryConfigRevision } from '@/lib/entryConfigRevision';
import { draftSaveErrorMessage, UNCONFIRMED_DRAFT_SAVE } from '@/lib/draftSaveError';
import { DraftSaveRecovery } from './DraftSaveRecovery';
import { parseResultEntry } from '@/lib/resultEntryParser';
import { matchesDepartment } from '@/lib/accessPolicy';
import { analyticalGridIssue } from '@/lib/analyticalReadScope';
import { bulkColumnHeader, resolveBulkColumn, bulkHeadersValid } from '@/lib/bulkColumns';
import { BULK_SCOPE_SHEET, BULK_ID_HEADERS, BULK_MAX_RESULTS, bulkSheetWithinLimits, bulkScopeRows, bulkScopeMatches, bulkSampleIdentity, bulkRowMatches } from '@/lib/bulkTemplate';
import ExcelJS from 'exceljs';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
  DialogFooter,
} from '@/components/ui/dialog';
import { Button } from '@/components/ui/button';
import { requiresSavedDraftReason, validSavedDraftReason } from '@/lib/savedDraftChange';
import { Textarea } from '@/components/ui/textarea';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Badge } from '@/components/ui/badge';
import { Alert, AlertDescription } from '@/components/ui/alert';
import { Upload, Download, FileSpreadsheet, CheckCircle, AlertTriangle, Loader2 } from 'lucide-react';
import { useSamplesByProject } from '@/hooks/useSamples';
import { useResultsByProject, useSaveDraftResults } from '@/hooks/useResults';
import { useParameterConfigs } from '@/hooks/useParameterConfigs';
import { useAuth } from '@/hooks/useAuth';
import { toast } from 'sonner';
import { checkUpload, UPLOAD_RULES } from '@/lib/uploadLimits';

interface BulkUploadDialogProps {
  projectId: string;
  projectCode?: string;
  labSection: string;
  departmentId?: string;
  labLabel: string;
  analyteGroups?: string[];
}

// Default fallback for backward compat
const defaultLabSectionToAnalyteGroups: Record<string, string[]> = {
  wet_chemistry: ['Physico-Chemical', 'Anions', 'Cations'],
  instrumentation: ['Heavy Metals', 'Hydrocarbons'],
  microbiology: ['Microbiology'],
};

export function BulkUploadDialog(props:BulkUploadDialogProps) {
  const {user,profile,roles,loading}=useAuth();
  const org=!loading&&profile?.id===user?.id?profile?.organization_id:null;
  const key=JSON.stringify([user?.id,org,props.projectId,props.departmentId??null,props.labSection,
    [...(props.analyteGroups??[])].sort(),roles.map(r=>JSON.stringify([r.role,r.department_id,r.lab_section])).sort()]);
  if(!org)return <Button variant="outline" disabled><Upload className="w-4 h-4 mr-2"/>Bulk Upload</Button>;
  return <BulkUploadSession key={key} {...props}/>;
}
function BulkUploadSession({ projectId, projectCode, labSection, departmentId, labLabel, analyteGroups: analyteGroupsProp }: BulkUploadDialogProps) {
  const [open, setOpen] = useState(false);
  const [changeReason,setChangeReason]=useState('');
  const [uploadedData, setUploadedData] = useState<BulkPreviewRow[] | null>(null);
  const [page, setPage] = useState(0);
  const [parseErrors, setParseErrors] = useState<string[]>([]);
  const [recovery,setRecovery]=useState<Parameters<typeof updateResults.mutateAsync>[0]|null>(null);
  const [isUploading, setIsUploading] = useState(false);
  const fileInputRef = useRef<HTMLInputElement>(null);

  const { user, profile, roles, loading } = useAuth();
  const organizationId = !loading && profile?.id === user?.id ? profile?.organization_id : null;
  const departmentKey = departmentId ? 'department:' + departmentId : 'legacy:' + labSection;
  const scopeKey = JSON.stringify([user?.id, organizationId, projectId, departmentKey,
    [...(analyteGroupsProp ?? [])].sort(), roles.map(r => JSON.stringify([r.role,r.department_id,r.lab_section])).sort()]);
  const activeScope = useRef(scopeKey);
  activeScope.current = scopeKey;
  const operation = useRef(0);
  const [isParsing, setIsParsing] = useState(false);
  const previewScope = useRef<string[][] | null>(null);
  const previewSamples = useRef(new Map<string,string[]>());
  const saving = useRef(false);
  const samplesQuery = useSamplesByProject(projectId);
  const resultsQuery = useResultsByProject(projectId);
  const configsQuery = useParameterConfigs();
  const { data: samples } = samplesQuery;
  const { data: allResults } = resultsQuery;
  const { data: parameterConfigs } = configsQuery;
  const dataUnavailable = !organizationId || !samples || !allResults || !parameterConfigs ||
    samplesQuery.isError || resultsQuery.isError || configsQuery.isError ||
    !!(allResults && parameterConfigs && analyticalGridIssue(allResults, new Set(parameterConfigs.map(c => c.id))));
  const updateResults = useSaveDraftResults(projectId);
  const editable = (result: NonNullable<typeof allResults>[number] | undefined): boolean =>
    !!result && canEditMeasuredDraft(result,user?.id,roles) && !isReservedCalculationTarget(result);

  // Get relevant configs for this lab section
  const getRelevantConfigs = () => {
    if (!allResults || !parameterConfigs) return [];
    
    const analyteGroups = analyteGroupsProp || defaultLabSectionToAnalyteGroups[labSection] || [];
    
    const configIds = new Set<string>();
    allResults.forEach((result) => {
      const resultLabSection = result.parameter_config?.parameter?.lab_section;
      const resultAnalyteGroup = result.parameter_config?.parameter?.analyte_group;
      if ((departmentId ? matchesDepartment(result.parameter_config?.parameter || {}, departmentId, labSection) : resultLabSection === labSection) && analyteGroups.includes(resultAnalyteGroup || 'Other')) {
        configIds.add(result.parameter_config_id);
      }
    });
    
    return parameterConfigs.filter(config => configIds.has(config.id));
  };

  const expectedScopeRows = () => bulkScopeRows(organizationId ?? '', projectId, departmentKey,
    getRelevantConfigs().map(c => ({ id: c.id, revision: entryConfigRevision(c) })));
  useEffect(() => {
    operation.current++;
    previewSamples.current.clear();
    previewScope.current = null;
    setUploadedData(null);
    setParseErrors([]);
    setRecovery(null);
    setIsParsing(false);
    setOpen(false);
    return () => { operation.current++; };
  }, [scopeKey]);

  // Get samples with results for this lab section
  const getSamplesWithResults = () => {
    if (!samples || !allResults) return [];
    
    const analyteGroups = analyteGroupsProp || defaultLabSectionToAnalyteGroups[labSection] || [];
    const sampleIds = new Set<string>();
    
    allResults.forEach((result) => {
      const resultLabSection = result.parameter_config?.parameter?.lab_section;
      const resultAnalyteGroup = result.parameter_config?.parameter?.analyte_group;
      if ((departmentId ? matchesDepartment(result.parameter_config?.parameter || {}, departmentId, labSection) : resultLabSection === labSection) && analyteGroups.includes(resultAnalyteGroup || 'Other')) {
        sampleIds.add(result.sample_id);
      }
    });
    
    return samples.filter(s => sampleIds.has(s.id));
  };

  // Build result map for lookup
  const buildResultMap = () => {
    type ResultRow = NonNullable<typeof allResults>[number];
    const map = new Map<string, Map<string, ResultRow>>();
    if (!allResults) return map;
    allResults.forEach((result) => {
      if (!map.has(result.sample_id)) {
        map.set(result.sample_id, new Map());
      }
      map.get(result.sample_id)!.set(result.parameter_config_id, result);
    });
    
    return map;
  };

  const handleDownloadTemplate = async () => {
    if (dataUnavailable) { toast.error('Complete analytical data is required. Retry loading the project.'); return; }
    const relevantConfigs = getRelevantConfigs();
    const samplesWithResults = getSamplesWithResults();

    if (samplesWithResults.length === 0 || relevantConfigs.length === 0) {
      toast.error('No samples or parameters available for this lab section');
      return;
    }

    if (!bulkSheetWithinLimits(samplesWithResults.length + 2, relevantConfigs.length + BULK_ID_HEADERS.length)) {
      toast.error('This template is too large. Use the result entry grid or a smaller project.');
      return;
    }
    const startedScope = scopeKey;
    const startedOperation = operation.current;
    try {
    // Create workbook using ExcelJS
    const workbook = new ExcelJS.Workbook();
    const worksheet = workbook.addWorksheet('Results');

    // Build headers: Sample ID, Field ID, Matrix, then each parameter abbreviation with unit
    const headers: string[] = [...BULK_ID_HEADERS];
    const subHeaders = BULK_ID_HEADERS.map(() => ''); // For units
    
    // Separate configurations even when the abbreviation or matrix is identical.
    const paramColumns = relevantConfigs;
    for (const config of paramColumns) {
      headers.push(bulkColumnHeader(config));
      subHeaders.push('(' + config.canonical_unit + ')');
    }

    // Add header rows
    worksheet.addRow(headers);
    worksheet.addRow(subHeaders);

    // Style header rows
    worksheet.getRow(1).font = { bold: true };
    worksheet.getRow(1).fill = {
      type: 'pattern',
      pattern: 'solid',
      fgColor: { argb: 'FFE0E0E0' },
    };
    worksheet.getRow(2).font = { italic: true };

    // Set column widths
    worksheet.columns = [
      { width: 15 }, // Sample ID
      { width: 15 }, // Field ID
      { width: 12 }, // Matrix
      { width: 12 }, // Depth
      { width: 40 }, // Sample record ID
      ...paramColumns.map(() => ({ width: 12 })),
    ];

    // Build data rows
    const resultMap = buildResultMap();
    samplesWithResults.forEach(sample => {
      const row = bulkSampleIdentity(sample);
      paramColumns.forEach(config => {
        const result = resultMap.get(sample.id)?.get(config.id);
        row.push(config.matrix === sample.matrix && editable(result) ? '' : 'N/A');
      });
      worksheet.addRow(row);
    });

    // Create a mapping sheet for reference
    const mappingSheet = workbook.addWorksheet('Parameter Reference');
    mappingSheet.addRow(['Parameter', 'Abbreviation', 'Unit', 'MDL', 'Matrix', 'Config ID']);
    mappingSheet.getRow(1).font = { bold: true };
    
    relevantConfigs.forEach(config => {
      mappingSheet.addRow([
        config.parameter?.name || '',
        config.parameter?.abbreviation || '',
        config.canonical_unit,
        config.mdl.toString(),
        config.matrix,
        config.id,
      ]);
    });

    const scopeSheet = workbook.addWorksheet(BULK_SCOPE_SHEET);
    expectedScopeRows().forEach(row => scopeSheet.addRow(row));

    // Download with project code in filename
    const filePrefix = projectCode || 'Project';
    const sanitizedPrefix = filePrefix.replace(/[^a-zA-Z0-9-_]/g, '_');
    
    const buffer = await workbook.xlsx.writeBuffer();
    if (activeScope.current !== startedScope || operation.current !== startedOperation) return;
    const blob = new Blob([buffer], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `${sanitizedPrefix}_${labLabel}_Template.xlsx`;
    try { link.click(); } finally { URL.revokeObjectURL(url); }
    toast.success('Template downloaded');
    } catch (error) {
      if (activeScope.current !== startedScope || operation.current !== startedOperation) return;
      console.error('Error creating bulk template:', error);
      toast.error('Template could not be created. No results were changed.');
    }
  };

  const handleFileUpload = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (!file || saving.current || recovery) return;
    const startedScope = scopeKey;
    const ticket = ++operation.current;
    const current = () => activeScope.current === startedScope && operation.current === ticket;
    previewScope.current = null;
    previewSamples.current.clear();
    setIsParsing(false);
    if (dataUnavailable) { setUploadedData(null); setParseErrors(['Complete analytical data is required. Retry loading the project.']); event.target.value = ''; return; }
    setUploadedData(null);
    setPage(0);
    setChangeReason('');
    setParseErrors([]);

    const problem = checkUpload(file, 'bulkUpload');
    if (problem) {
      setParseErrors([problem]);
      setUploadedData(null);
      toast.error(problem);
      event.target.value = '';
      return;
    }

    setIsParsing(true);
    event.target.value = '';
    try {
      const arrayBuffer = await file.arrayBuffer();
      if (!current()) return;
      const workbook = new ExcelJS.Workbook();
      await workbook.xlsx.load(arrayBuffer);
      if (!current()) return;
      
      // Get first sheet (the data sheet)
      const worksheet = workbook.worksheets[0];
      if (!worksheet) {
        setParseErrors(['File appears to be empty']);
        return;
      }
      
      // Read the actual first and second rows (do not collapse blank rows).
      const readRow = (row: ExcelJS.Row): unknown[] => {
        const values: unknown[] = [];
        row.eachCell({ includeEmpty: true }, (cell, col) => { values[col - 1] = cell.value; });
        return Array.from(values);
      };
      const scopeSheet = workbook.getWorksheet(BULK_SCOPE_SHEET);
      const expectedScope = expectedScopeRows();
      if (!scopeSheet || scopeSheet.rowCount !== expectedScope.length || scopeSheet.columnCount > 4 ||
          !bulkScopeMatches(expectedScope, Array.from({length: scopeSheet.rowCount}, (_,i) => readRow(scopeSheet.getRow(i+1))))) {
        setParseErrors(['This workbook belongs to another project or department, uses an old template, or its parameter settings changed. Download a fresh template.']);
        return;
      }
      if (!bulkSheetWithinLimits(worksheet.rowCount, worksheet.columnCount)) {
        setParseErrors(['The worksheet is too large. Maximum 10,000 data rows, 500 analytical columns and 250,000 cells.']);
        return;
      }
      const headers = readRow(worksheet.getRow(1));
      const units = readRow(worksheet.getRow(2));
      if (!BULK_ID_HEADERS.every((h,i) => headers[i] === h) ||
          !bulkHeadersValid([...headers.slice(0,3), ...headers.slice(5)], [...units.slice(0,3), ...units.slice(5)])) {
        setParseErrors(['Invalid or duplicate headers. Download a fresh template with units.']);
        return;
      }
      const dataRows: { row: unknown[]; rowNumber: number }[] = [];
      worksheet.eachRow((row, rowNumber) => {
        if (rowNumber > 2) dataRows.push({ row: readRow(row), rowNumber });
      });
      if (!dataRows.length) { setParseErrors(['No data rows found']); return; }
      const seenSamples = new Set<string>();
      const resultMap = buildResultMap();

      // Parse the data
      const errors: string[] = [];
      let errorCount = 0, entryCount = 0;
      const addError = (message: string) => { errorCount++; if (errors.length < 200) errors.push(message); };
      const parsedData: BulkPreviewRow[] = [];

      // Get parameter abbreviations from headers (skip Sample ID, Field ID, and Matrix)
      const paramAbbreviations = headers.slice(5);

      const relevantConfigs = getRelevantConfigs();
      const availableSamples = getSamplesWithResults();
      const samplesById = new Map(availableSamples.map(s => [s.id,s]));
      // Resolve each column once per matrix, not once per cell in a large workbook.
      const configCache = new Map<string, Array<(typeof relevantConfigs)[number] | undefined>>();
      dataRows.forEach(({ row, rowNumber }) => {
        if (row.slice(headers.length).some(v => v !== undefined && v !== null && v !== '')) {
          addError('Row ' + rowNumber + ': data outside the template columns'); return;
        }
        if (!row.some(v => v !== undefined && v !== null && v !== '')) return;
        const sample = typeof row[4] === 'string' ? samplesById.get(row[4]) : undefined;
        if (!sample || !bulkRowMatches(sample,row)) {
          addError('Row ' + rowNumber + ': sample record ID, sample ID, field ID, matrix or depth does not match this project. Download a fresh template.');
          return;
        }
        if (seenSamples.has(sample.id)) { addError(`Row ${rowNumber}: duplicate sample record ${sample.sample_id}`); return; }
        seenSamples.add(sample.id);
        previewSamples.current.set(sample.id,bulkSampleIdentity(sample));
        const seenConfigs = new Set<string>();
        const columns = configCache.get(sample.matrix) ?? paramAbbreviations.map(abbr => resolveBulkColumn(relevantConfigs, abbr, sample.matrix));
        configCache.set(sample.matrix,columns);

        // Process each parameter column (offset by 3 for Sample ID, Field ID, Matrix)
        paramAbbreviations.forEach((abbr, colIndex) => {
          const cellValue = row[colIndex + 5];
          if (cellValue == null || cellValue === '') return;
          const config = columns[colIndex];
          const result = config ? resultMap.get(sample.id)?.get(config.id) : undefined;
          const action = bulkCellAction(cellValue, !!config?.parameter && editable(result));
          if (action === 'skip') return;
          const where = `Row ${rowNumber}, ${String(abbr)}`;
          if (!config?.parameter) { addError(where + ': unknown parameter for matrix'); return; }
          if (seenConfigs.has(config.id)) { addError(where + ': duplicate parameter column'); return; }
          seenConfigs.add(config.id);
          if (String(units[colIndex+5] || '').trim() !== '(' + config.canonical_unit + ')') { addError(where + ': unit does not match the configured matrix unit'); return; }
          if (action === 'reject' || !result || !result.updated_at) {
            addError(where + ': result is missing, locked, calculated, assigned to another analyst or not editable'); return;
          }
          if (typeof cellValue !== 'string' && typeof cellValue !== 'number') { addError(where + ': formulas and non-scalar cells are not accepted'); return; }
          const parsed = parseResultEntry(String(cellValue),{type:config.parameter.result_type,mdl:config.mdl,loq:config.loq,min:config.min_value,max:config.max_value});
          if (!parsed.ok) { addError(where + ': ' + parsed.error); return; }
          if (parsed.text === null) { addError(where + ': whitespace is not a result; leave the cell empty to skip it'); return; }
          entryCount++;
          if (entryCount > BULK_MAX_RESULTS) return;
          parsedData.push({
            rowNumber, sampleId: sample.id, sampleLabel: bulkSampleIdentity(sample).slice(0,4).filter(Boolean).join(' / '),
            configId: config.id, parameter: config.parameter.name, method: config.method?.code ?? config.method_id,
            prior: result.entered_value, priorUnit: result.entered_unit,
            patch: {id:result.id,expectedUpdatedAt:result.updated_at,entered_value:parsed.text,
              entered_unit:config.canonical_unit,canonical_unit:config.canonical_unit,canonical_value:parsed.value,
              qualifier:parsed.qualifier,is_below_mdl:parsed.belowMdl}
          });
        });
      });

      if (!current()) return;

      if (entryCount > BULK_MAX_RESULTS) addError('A single upload may save at most 5000 results. Split the entries into separate files using fresh templates.');
      if (errorCount > errors.length) errors.push(`${errorCount - errors.length} additional errors not displayed; correct the workbook and re-upload. No results were saved.`);
      setParseErrors(errors);
      setUploadedData(errorCount ? null : parsedData);
      previewScope.current = errorCount ? null : expectedScope;
      if (errorCount) { toast.error('Correct the file before uploading; no results have been saved.'); }
      else if (entryCount > 0) {
        toast.success(`Parsed ${entryCount} results from ${new Set(parsedData.map(r => r.sampleId)).size} samples`);
      } else {
        toast.warning('No valid results found in the file');
      }
    } catch (error) {
      if (!current()) return;
      console.error('Error parsing Excel file:', error);
      setParseErrors(['Failed to parse the Excel file. Please check the format.']);
    } finally {
      if (current()) setIsParsing(false);
    }
  };

  const handleUploadResults = async () => {
    if (!uploadedData || !user || recovery || parseErrors.length || dataUnavailable || isUploading || isParsing || saving.current) return;
    if (!previewScope.current || !bulkScopeMatches(expectedScopeRows(),previewScope.current)) {
      setUploadedData(null); setParseErrors(['Parameter settings changed since preview. Download and fill a fresh template.']); return;
    }
    const startedScope = scopeKey;
    const ticket = operation.current;
    const current = () => activeScope.current === startedScope && operation.current === ticket;
    const currentSamples = new Map(getSamplesWithResults().map(s => [s.id,s]));

    setIsUploading(true);
    const resultMap = buildResultMap();
    const updates: Parameters<typeof updateResults.mutateAsync>[0] = [];
    const errors: string[] = [];
    const configMap = new Map(getRelevantConfigs().map(c => [c.id,c]));
    for (const row of uploadedData) {
      const sample = currentSamples.get(row.sampleId);
      const identity = previewSamples.current.get(row.sampleId);
      const result = resultMap.get(row.sampleId)?.get(row.configId);
      const config = configMap.get(row.configId);
      const label = `Row ${row.rowNumber}, ${row.parameter} (${row.method})`;
      if (!sample || !identity || !bulkRowMatches(sample,identity)) {
        errors.push(label + ': sample identity changed; download a fresh template.'); continue;
      }
      if (!config?.parameter || config.matrix !== sample.matrix || !bulkPreviewStillCurrent(row,result,editable(result))) {
        errors.push(label + ': result changed or is no longer editable; download a fresh template.'); continue;
      }
      const requiresReason=!!result&&requiresSavedDraftReason(result,row.patch);
      if(requiresReason&&!validSavedDraftReason(changeReason)){errors.push(label+': explain the change to the saved value.');continue;}
      updates.push({...row.patch,...(requiresReason?{draft_edit_reason:changeReason.trim()}:{})});
    }
    if (errors.length) { setParseErrors(errors); setIsUploading(false); toast.error('Results changed or are invalid; upload a corrected file.'); return; }
    if (updates.length === 0) {
      toast.warning('No results to update (results may not be in draft status)');
      setIsUploading(false);
      return;
    }

    try {
      saving.current = true;
      await updateResults.mutateAsync(updates);
      if (!current()) return;
      toast.success(`${updates.length} results uploaded successfully`);
      setOpen(false);
      setUploadedData(null);
      setParseErrors([]);
      if (fileInputRef.current) {
        fileInputRef.current.value = '';
      }
    } catch (error) {
      if (!current()) return;
      const message=draftSaveErrorMessage(error);
      if(message===UNCONFIRMED_DRAFT_SAVE)setRecovery(updates);
      toast.error(message);
    } finally {
      saving.current = false;
      setIsUploading(false);
    }
  };

  const handleClose = () => {
    if (saving.current) return;
    operation.current++;
    previewScope.current = null;
    previewSamples.current.clear();
    setIsParsing(false);
    setOpen(false);
    setUploadedData(null);
    setParseErrors([]);
    setRecovery(null);
    if (fileInputRef.current) {
      fileInputRef.current.value = '';
    }
  };

  // Count entries in uploaded data
  const savedEditCount=uploadedData?.filter(row=>{
    const result=allResults?.find(r=>r.id===row.patch.id);
    return !!result&&requiresSavedDraftReason(result,row.patch);
  }).length??0;
  const uploadedCount = uploadedData?.length ?? 0;
  const previewPage = bulkPreviewPage(uploadedData ?? [], page);
  const uploadedSampleCount = new Set(uploadedData?.map(row => row.sampleId) ?? []).size;

  const isDisabled = !projectId || dataUnavailable || !roles.some(r => ['wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst'].includes(r.role));

  return (
    <Dialog open={open} onOpenChange={(o) => o ? setOpen(true) : handleClose()}>
      <DialogTrigger asChild>
        <Button variant="outline" disabled={isDisabled}>
          <Upload className="w-4 h-4 mr-2" />
          Bulk Upload
        </Button>
      </DialogTrigger>
      <DialogContent className="max-w-4xl max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2">
            <FileSpreadsheet className="w-5 h-5" />
            Bulk Upload Results - {labLabel}
          </DialogTitle>
          <DialogDescription>
            Download a fresh template, fill in results, review validation messages, then save the entire valid batch.
          </DialogDescription>
        </DialogHeader>

        <div className="space-y-6">
          {/* Step 1: Download Template */}
          <div className="space-y-2">
            <Label className="text-sm font-medium">Step 1: Download Template</Label>
            <div className="flex items-center gap-3 p-4 border rounded-lg bg-muted/30">
              <Download className="w-8 h-8 text-primary" />
              <div className="flex-1">
                <p className="text-sm font-medium">Get the Excel template</p>
                <p className="text-xs text-muted-foreground">
                  Pre-populated with samples and parameters for this project and lab section
                </p>
              </div>
              <Button onClick={handleDownloadTemplate} variant="secondary" disabled={dataUnavailable}>
                <Download className="w-4 h-4 mr-2" />
                Download
              </Button>
            </div>
          </div>

          {/* Step 2: Upload Completed File */}
          <div className="space-y-2">
            <Label className="text-sm font-medium">Step 2: Upload Completed File</Label>
            <div className="p-4 border rounded-lg bg-muted/30">
              <Input
                ref={fileInputRef}
                type="file"
                aria-label="Completed bulk results workbook"
                accept={UPLOAD_RULES.bulkUpload.accept}
                onChange={handleFileUpload}
                disabled={dataUnavailable || isUploading || isParsing || !!recovery}
                className="cursor-pointer"
              />
              <p className="text-xs text-muted-foreground mt-2">
                Accepts fresh project-specific .xlsx templates up to 5 MB. Do not edit the sample identity columns or scope sheet.
              </p>
            </div>
          </div>

          {/* Parse Errors */}
          {parseErrors.length > 0 && (
            <Alert variant="destructive">
              <AlertTriangle className="h-4 w-4" />
              <AlertDescription>
                <p className="font-medium mb-1">Some issues were found:</p>
                <ul className="list-disc list-inside text-sm space-y-1 max-h-48 overflow-auto">
                  {parseErrors.map((error, i) => (
                    <li key={i}>{error}</li>
                  ))}
                </ul>
              </AlertDescription>
            </Alert>
          )}

          {/* Preview */}
          {recovery&&uploadedData&&<DraftSaveRecovery key={scopeKey} attempts={uploadedData.map(row=>({label:row.sampleLabel+' / '+row.parameter+' / '+row.method,patch:recovery.find(p=>p.id===row.patch.id)??row.patch}))} refresh={async()=>{
            const started=scopeKey;
            const ticket=operation.current;
            const response=await resultsQuery.refetch();
            if(activeScope.current!==started||operation.current!==ticket||!response.isSuccess||!response.data)throw new Error('Read unavailable');
            return response.data;
          }} onResume={()=>setRecovery(null)}/>}
          {uploadedData && uploadedCount > 0 && !recovery && (
            <div className="space-y-3">
            <Alert className="border-success/50 bg-success/10">
              <CheckCircle className="h-4 w-4 text-success" />
              <AlertDescription className="flex items-center justify-between">
                <span>
                  Ready to upload <Badge variant="secondary">{uploadedCount}</Badge> results 
                  for <Badge variant="secondary">{uploadedSampleCount}</Badge> samples
                </span>
              </AlertDescription>
            </Alert>
            {savedEditCount>0&&<div className="space-y-2">
              <Label htmlFor="bulk-saved-change-reason">Reason for changing saved results</Label>
              <p className="text-xs text-muted-foreground">Applies to each of the {savedEditCount} changed saved measurements in this upload.</p>
              <Textarea id="bulk-saved-change-reason" value={changeReason} onChange={e=>setChangeReason(e.target.value)} maxLength={2000} disabled={isUploading} required/>
            </div>}
            <p className="text-sm text-muted-foreground">Review the existing and proposed entries. Saving replaces the listed draft values only. Empty cells and N/A placeholders in unavailable cells are excluded.</p>
            <div className="max-h-80 overflow-auto border rounded-md">
              <table aria-label="Bulk import preview" className="w-full text-sm text-left">
                <thead className="sticky top-0 bg-background">
                  <tr>{['Row / Sample','Parameter / Method','Existing entry','Proposed entry','Stored numeric / qualifier'].map(label =>
                    <th key={label} scope="col" className="p-2">{label}</th>)}</tr>
                </thead>
                <tbody>{previewPage.rows.map(row => <tr key={row.patch.id} className="border-t">
                  <td className="p-2">{row.rowNumber} · {row.sampleLabel}</td>
                  <td className="p-2">{row.parameter}<div className="text-muted-foreground">{row.method}</div></td>
                  <td className="p-2">{row.prior == null || row.prior === '' ? '—' : [row.prior,row.priorUnit].filter(Boolean).join(' ')}</td>
                  <td className="p-2">{row.patch.entered_value} {row.patch.entered_unit}</td>
                  <td className="p-2">{row.patch.canonical_value ?? '—'}{row.patch.qualifier ? ' / ' + row.patch.qualifier : ''}</td>
                </tr>)}</tbody>
              </table>
            </div>
            <div className="flex items-center justify-between">
              <Button type="button" variant="outline" disabled={previewPage.index === 0} onClick={() => setPage(previewPage.index - 1)}>Previous</Button>
              <span aria-live="polite">Page {previewPage.index + 1} of {previewPage.pages}</span>
              <Button type="button" variant="outline" disabled={previewPage.index + 1 === previewPage.pages} onClick={() => setPage(previewPage.index + 1)}>Next</Button>
            </div>
            </div>
          )}
        </div>

        <DialogFooter>
          <Button variant="outline" onClick={handleClose}>
            Cancel
          </Button>
          <Button 
            onClick={handleUploadResults} 
            disabled={!uploadedData || uploadedCount === 0 || isUploading || isParsing || isDisabled || !!recovery || parseErrors.length > 0 || (savedEditCount>0&&!validSavedDraftReason(changeReason))}
          >
            {isUploading ? (
              <Loader2 className="w-4 h-4 mr-2 animate-spin" />
            ) : (
              <Upload className="w-4 h-4 mr-2" />
            )}
            Upload Results
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
