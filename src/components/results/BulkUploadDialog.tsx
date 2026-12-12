import { useState, useRef } from 'react';
import { parseResultEntry } from '@/lib/resultEntryParser';
import { matchesDepartment } from '@/lib/accessPolicy';
import { analyticalGridIssue } from '@/lib/analyticalReadScope';
import { bulkColumnHeader, resolveBulkColumn, bulkHeadersValid } from '@/lib/bulkColumns';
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

export function BulkUploadDialog({ projectId, projectCode, labSection, departmentId, labLabel, analyteGroups: analyteGroupsProp }: BulkUploadDialogProps) {
  const [open, setOpen] = useState(false);
  const [uploadedData, setUploadedData] = useState<Record<string, Record<string, string>> | null>(null);
  const [parseErrors, setParseErrors] = useState<string[]>([]);
  const [isUploading, setIsUploading] = useState(false);
  const fileInputRef = useRef<HTMLInputElement>(null);

  const { user } = useAuth();
  const samplesQuery = useSamplesByProject(projectId);
  const resultsQuery = useResultsByProject(projectId);
  const configsQuery = useParameterConfigs();
  const { data: samples } = samplesQuery;
  const { data: allResults } = resultsQuery;
  const { data: parameterConfigs } = configsQuery;
  const dataUnavailable = !samples || !allResults || !parameterConfigs ||
    samplesQuery.isError || resultsQuery.isError || configsQuery.isError ||
    !!(allResults && parameterConfigs && analyticalGridIssue(allResults, new Set(parameterConfigs.map(c => c.id))));
  const updateResults = useSaveDraftResults(projectId);
  const previewVersions = useRef(new Map<string, string>());

  // Get relevant configs for this lab section
  const getRelevantConfigs = () => {
    if (!allResults || !parameterConfigs) return [];
    
    const analyteGroups = analyteGroupsProp || defaultLabSectionToAnalyteGroups[labSection] || [];
    
    const configIds = new Set<string>();
    allResults.forEach((result) => {
      const resultLabSection = result.parameter_config?.parameter?.lab_section;
      const resultAnalyteGroup = result.parameter_config?.parameter?.analyte_group;
      if ((departmentId ? matchesDepartment(result.parameter_config?.parameter || {}, departmentId, labSection) : resultLabSection === labSection) && analyteGroups.includes(resultAnalyteGroup || '')) {
        configIds.add(result.parameter_config_id);
      }
    });
    
    return parameterConfigs.filter(config => configIds.has(config.id));
  };

  // Get samples with results for this lab section
  const getSamplesWithResults = () => {
    if (!samples || !allResults) return [];
    
    const analyteGroups = analyteGroupsProp || defaultLabSectionToAnalyteGroups[labSection] || [];
    const sampleIds = new Set<string>();
    
    allResults.forEach((result) => {
      const resultLabSection = result.parameter_config?.parameter?.lab_section;
      const resultAnalyteGroup = result.parameter_config?.parameter?.analyte_group;
      if ((departmentId ? matchesDepartment(result.parameter_config?.parameter || {}, departmentId, labSection) : resultLabSection === labSection) && analyteGroups.includes(resultAnalyteGroup || '')) {
        sampleIds.add(result.sample_id);
      }
    });
    
    return samples.filter(s => sampleIds.has(s.id));
  };

  // Build result map for lookup
  const buildResultMap = () => {
    if (!allResults) return new Map<string, Map<string, typeof allResults[0]>>();
    
    const map = new Map<string, Map<string, typeof allResults[0]>>();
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

    // Create workbook using ExcelJS
    const workbook = new ExcelJS.Workbook();
    const worksheet = workbook.addWorksheet(labLabel);

    // Build headers: Sample ID, Field ID, Matrix, then each parameter abbreviation with unit
    const headers = ['Sample ID', 'Field ID', 'Matrix'];
    const subHeaders = ['', '', '']; // For units
    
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
      ...paramColumns.map(() => ({ width: 12 })),
    ];

    // Build data rows
    const resultMap = buildResultMap();
    samplesWithResults.forEach(sample => {
      const row = [sample.sample_id, sample.field_id || '', sample.matrix];
      paramColumns.forEach(config => {
        const result = resultMap.get(sample.id)?.get(config.id);
        row.push(config.matrix === sample.matrix && result?.status === 'draft' && !result.is_calculated ? '' : 'N/A');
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

    // Download with project code in filename
    const filePrefix = projectCode || 'Project';
    const sanitizedPrefix = filePrefix.replace(/[^a-zA-Z0-9-_]/g, '_');
    
    const buffer = await workbook.xlsx.writeBuffer();
    const blob = new Blob([buffer], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `${sanitizedPrefix}_${labLabel}_Template.xlsx`;
    link.click();
    URL.revokeObjectURL(url);
    
    toast.success('Template downloaded');
  };

  const handleFileUpload = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (!file) return;
    if (dataUnavailable) { setUploadedData(null); setParseErrors(['Complete analytical data is required. Retry loading the project.']); event.target.value = ''; return; }
    setUploadedData(null);
    previewVersions.current.clear();
    setParseErrors([]);

    const problem = checkUpload(file, 'bulkUpload');
    if (problem) {
      setParseErrors([problem]);
      setUploadedData(null);
      toast.error(problem);
      event.target.value = '';
      return;
    }

    try {
      const arrayBuffer = await file.arrayBuffer();
      const workbook = new ExcelJS.Workbook();
      await workbook.xlsx.load(arrayBuffer);
      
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
      const headers = readRow(worksheet.getRow(1));
      const units = readRow(worksheet.getRow(2));
      if (!bulkHeadersValid(headers, units)) {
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
      const parsedData: Record<string, Record<string, string>> = {};

      // Get parameter abbreviations from headers (skip Sample ID, Field ID, and Matrix)
      const paramAbbreviations = headers.slice(3);

      const relevantConfigs = getRelevantConfigs();
      const availableSamples = getSamplesWithResults();
      dataRows.forEach(({ row, rowNumber }) => {
        const rowIndex = rowNumber - 3;
        if (row.slice(headers.length).some(v => v !== undefined && v !== null && v !== '')) {
          errors.push('Row ' + rowNumber + ': data outside the template columns'); return;
        }
        if (row.slice(0, 3).some(v => v !== undefined && v !== null && typeof v !== 'string' && typeof v !== 'number')) {
          errors.push('Row ' + rowNumber + ': invalid sample identity cell'); return;
        }
        
        const sampleId = String(row[0] || '').trim();
        // Field ID at index 1 is informational only, skip it
        const matrix = String(row[2] || '').trim().toLowerCase();
        
        if (!sampleId) { if (row.some(v => v !== undefined && v !== null && v !== '')) errors.push(`Row ${rowIndex + 3}: missing sample ID`); return; }

        // Find the sample
        const matchingSamples = availableSamples.filter(s => s.sample_id === sampleId);
        const sample = matchingSamples.length === 1 ? matchingSamples[0] : undefined;
        if (!sample) {
          errors.push(`Row ${rowIndex + 3}: Sample ID "${sampleId}" missing or ambiguous`);
          return;
        }

        if (sample.matrix.toLowerCase() !== matrix) {
          errors.push(`Row ${rowIndex + 3}: Matrix mismatch for ${sampleId} (expected ${sample.matrix}, got ${matrix})`);
        }

        if (sample.matrix.toLowerCase() !== matrix) return;
        if (seenSamples.has(sample.id)) { errors.push(`Row ${rowIndex + 3}: duplicate sample ${sampleId}`); return; }
        seenSamples.add(sample.id);
        parsedData[sample.id] = {};

        // Process each parameter column (offset by 3 for Sample ID, Field ID, Matrix)
        paramAbbreviations.forEach((abbr, colIndex) => {
          const cellValue = row[colIndex + 3];
          if (cellValue === undefined || cellValue === null || cellValue === '' || cellValue === 'N/A') {
            return;
          }

          // Find the config for this parameter and matrix
          const config = resolveBulkColumn(relevantConfigs, abbr, sample.matrix);

          const where = `Row ${rowIndex + 3}, ${abbr}`;
          if (!config?.parameter) { errors.push(where + ': unknown parameter for matrix'); return; }
          if (Object.prototype.hasOwnProperty.call(parsedData[sample.id],config.id)) { errors.push(where + ': duplicate parameter column'); return; }
          if (String(units[colIndex+3] || '').trim() !== '(' + config.canonical_unit + ')') { errors.push(where + ': unit does not match the configured matrix unit'); return; }
          const result = resultMap.get(sample.id)?.get(config.id);
          if (!result || result.status !== 'draft') { errors.push(where + ': result missing or not in draft status'); return; }
          if (typeof cellValue !== 'string' && typeof cellValue !== 'number') { errors.push(where + ': formulas and non-scalar cells are not accepted'); return; }
          const parsed = parseResultEntry(String(cellValue),{type:config.parameter.result_type,mdl:config.mdl,loq:config.loq,min:config.min_value,max:config.max_value});
          if (!parsed.ok) { errors.push(where + ': ' + ('error' in parsed ? parsed.error : 'Invalid value')); return; }
          if (result.is_calculated) { errors.push(where + ': calculated results cannot be imported as measured'); return; }
          previewVersions.current.set(result.id, result.updated_at);
          parsedData[sample.id][config.id] = String(cellValue).trim();
        });
      });

      setParseErrors(errors);
      setUploadedData(errors.length ? null : parsedData);

      // Count valid entries
      let entryCount = 0;
      Object.values(parsedData).forEach(configs => {
        entryCount += Object.keys(configs).length;
      });

      if (errors.length) { toast.error('Correct the file before uploading; no results have been saved.'); }
      else if (entryCount > 0) {
        toast.success(`Parsed ${entryCount} results from ${Object.keys(parsedData).length} samples`);
      } else {
        toast.warning('No valid results found in the file');
      }
    } catch (error) {
      console.error('Error parsing Excel file:', error);
      setParseErrors(['Failed to parse the Excel file. Please check the format.']);
    }
  };

  const handleUploadResults = async () => {
    if (!uploadedData || !user || parseErrors.length || dataUnavailable || isUploading) return;

    setIsUploading(true);
    const resultMap = buildResultMap();
    const updates: Parameters<typeof updateResults.mutateAsync>[0] = [];
    const errors: string[] = [];
    const configMap = new Map(getRelevantConfigs().map(c => [c.id,c]));
    for (const [sampleId, configs] of Object.entries(uploadedData)) {
      for (const [configId,raw] of Object.entries(configs)) {
        const result = resultMap.get(sampleId)?.get(configId);
        const config = configMap.get(configId);
        if (!result || result.status !== 'draft' || result.is_calculated || !config?.parameter) { errors.push(sampleId + ' / ' + configId + ': result not editable'); continue; }
        const parsed = parseResultEntry(raw,{type:config.parameter.result_type,mdl:config.mdl,loq:config.loq,min:config.min_value,max:config.max_value});
        if (!parsed.ok) { errors.push(sampleId + ' / ' + configId + ': ' + ('error' in parsed ? parsed.error : 'Invalid value')); continue; }
        updates.push({id:result.id,expectedUpdatedAt:previewVersions.current.get(result.id) || '',entered_value:parsed.text,entered_unit:config.canonical_unit,
          canonical_unit:config.canonical_unit,canonical_value:parsed.value,qualifier:parsed.qualifier,
          is_below_mdl:parsed.belowMdl});
      }
    }
    if (errors.length) { setParseErrors(errors); setIsUploading(false); toast.error('Results changed or are invalid; upload a corrected file.'); return; }
    if (updates.length === 0) {
      toast.warning('No results to update (results may not be in draft status)');
      setIsUploading(false);
      return;
    }

    try {
      await updateResults.mutateAsync(updates);
      toast.success(`${updates.length} results uploaded successfully`);
      setOpen(false);
      setUploadedData(null);
      setParseErrors([]);
      if (fileInputRef.current) {
        fileInputRef.current.value = '';
      }
    } catch (error) {
      console.error('Error uploading results:', error);
      toast.error(error instanceof Error ? error.message : 'Upload not confirmed. Verify stored values before retrying.');
    } finally {
      setIsUploading(false);
    }
  };

  const handleClose = () => {
    setOpen(false);
    setUploadedData(null);
    setParseErrors([]);
    if (fileInputRef.current) {
      fileInputRef.current.value = '';
    }
  };

  // Count entries in uploaded data
  const uploadedCount = uploadedData 
    ? Object.values(uploadedData).reduce((sum, configs) => sum + Object.keys(configs).length, 0)
    : 0;

  const isDisabled = !projectId || dataUnavailable;

  return (
    <Dialog open={open} onOpenChange={(o) => o ? setOpen(true) : handleClose()}>
      <DialogTrigger asChild>
        <Button variant="outline" disabled={isDisabled}>
          <Upload className="w-4 h-4 mr-2" />
          Bulk Upload
        </Button>
      </DialogTrigger>
      <DialogContent className="max-w-2xl">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2">
            <FileSpreadsheet className="w-5 h-5" />
            Bulk Upload Results - {labLabel}
          </DialogTitle>
          <DialogDescription>
            Download the template, fill in your results, then upload to populate the grid.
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
                accept={UPLOAD_RULES.bulkUpload.accept}
                onChange={handleFileUpload}
                disabled={dataUnavailable || isUploading}
                className="cursor-pointer"
              />
              <p className="text-xs text-muted-foreground mt-2">
                Accepts .xlsx files up to 5 MB
              </p>
            </div>
          </div>

          {/* Parse Errors */}
          {parseErrors.length > 0 && (
            <Alert variant="destructive">
              <AlertTriangle className="h-4 w-4" />
              <AlertDescription>
                <p className="font-medium mb-1">Some issues were found:</p>
                <ul className="list-disc list-inside text-sm space-y-1">
                  {parseErrors.slice(0, 5).map((error, i) => (
                    <li key={i}>{error}</li>
                  ))}
                  {parseErrors.length > 5 && (
                    <li>...and {parseErrors.length - 5} more issues</li>
                  )}
                </ul>
              </AlertDescription>
            </Alert>
          )}

          {/* Preview */}
          {uploadedData && uploadedCount > 0 && (
            <Alert className="border-success/50 bg-success/10">
              <CheckCircle className="h-4 w-4 text-success" />
              <AlertDescription className="flex items-center justify-between">
                <span>
                  Ready to upload <Badge variant="secondary">{uploadedCount}</Badge> results 
                  for <Badge variant="secondary">{Object.keys(uploadedData).length}</Badge> samples
                </span>
              </AlertDescription>
            </Alert>
          )}
        </div>

        <DialogFooter>
          <Button variant="outline" onClick={handleClose}>
            Cancel
          </Button>
          <Button 
            onClick={handleUploadResults} 
            disabled={!uploadedData || uploadedCount === 0 || isUploading || parseErrors.length > 0}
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
