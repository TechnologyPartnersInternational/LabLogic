import { useLayoutEffect, useRef, useState } from 'react';
import { useAuth } from '@/hooks/useAuth';
import { supabase } from '@/integrations/supabase/client';
import { useProjectReportData } from '@/hooks/useReportData';
import { useLabSettings } from '@/hooks/useLabSettings';
import { useOrganization } from '@/hooks/useOrganization';
import { buildCOAWorkbook } from '@/lib/coaExcelBuilder';
import { buildCOAPdf } from '@/lib/coaPdfBuilder';
import { assertWorkingCopyGrant, prepareWorkingCopy, workingCopyRoleKey } from '@/lib/workingCopyDelivery';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@/components/ui/dialog';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Checkbox } from '@/components/ui/checkbox';
import { Label } from '@/components/ui/label';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { 
  FileSpreadsheet, 
  Download, 
  Loader2, 
  AlertTriangle,
  CheckCircle,
  FileText,
} from 'lucide-react';
import { toast } from 'sonner';
import { workingCopyCSV } from '@/lib/workingCopyTables';

interface COAExportDialogProps {
  projectId: string;
  projectCode: string;
}

type ExportFormat = 'excel' | 'pdf' | 'csv';

export function COAExportDialog(props: COAExportDialogProps) {
  const {user, profile, roles, loading, isAdmin, isLabSupervisor, isQaOfficer} = useAuth();
  const orgId = !loading && profile?.id === user?.id ? profile?.organization_id : null;
  if (!orgId || !user || !(isAdmin || isLabSupervisor || isQaOfficer)) return null;
  const grant = workingCopyRoleKey(roles);
  return <SessionCOAExport key={JSON.stringify([user.id,orgId,props.projectId,grant])}
    {...props} actorId={user.id} orgId={orgId} grant={grant}/>;
}

function SessionCOAExport({projectId, projectCode, actorId, orgId, grant}: COAExportDialogProps & {
  actorId: string; orgId: string; grant: string;
}) {
  const [open, setOpen] = useState(false);
  const [format, setFormat] = useState<ExportFormat>('excel');
  const [includeMethodInfo, setIncludeMethodInfo] = useState(true);
  const [includeMDLs, setIncludeMDLs] = useState(true);
  const [groupByLabSection, setGroupByLabSection] = useState(true);
  const [isExporting, setIsExporting] = useState(false);

  const { data: reportData, isLoading, isFetching, error, refetch } = useProjectReportData(projectId);
  const canExport = reportData?.summary.allApproved === true || reportData?.summary.legacyWorkingCopy === true;
  const { refetch: refetchSettings } = useLabSettings();
  const { organization } = useOrganization();
  const active = useRef(false);
  const running = useRef(false);
  useLayoutEffect(() => { active.current = true; return () => { active.current = false; }; }, []);

  const handleExport = async () => {
    if (!active.current || running.current || organization?.id !== orgId || !reportData ||
        !canExport || error || isFetching) return;
    running.current = true;
    setIsExporting(true);
    let fileName = '';
    const assertSession = async () => {
      const session = await supabase.auth.getUser();
      if (session.error || session.data.user?.id !== actorId || !active.current) throw new Error('Report session changed');
      const profile = await supabase.from('profiles').select('organization_id').eq('id', actorId).single();
      if (profile.error || profile.data?.organization_id !== orgId || !active.current) throw new Error('Report laboratory changed');
      const current = await supabase.from('user_roles').select('role,department_id,lab_section', {count:'exact'})
        .eq('user_id', actorId).eq('organization_id', orgId);
      if (current.error || !current.data || current.count !== current.data.length || !active.current)
        throw new Error('Report access could not be verified');
      assertWorkingCopyGrant(grant, current.data);
    };
    try {
      const blob = await prepareWorkingCopy({
        active: () => active.current,
        authorize: assertSession,
        read: async () => {
          const [refreshed, refreshedSettings, currentOrg] = await Promise.all([
            refetch(), refetchSettings(), supabase.from('organizations')
              .select('id,name,accreditation,logo_url').eq('id',orgId).single(),
          ]);
          const fresh = refreshed.data;
          if (refreshed.isError || fresh?.project.id !== projectId || (!fresh.summary.allApproved && fresh.summary.legacyWorkingCopy !== true))
            throw new Error('Approved report data could not be verified; retry before exporting.');
          if (refreshedSettings.isError || !refreshedSettings.data || currentOrg.error || currentOrg.data?.id !== orgId)
            throw new Error('Laboratory branding could not be verified.');
          const labSettings = {...refreshedSettings.data, lab_name: currentOrg.data.name, lab_accreditation: currentOrg.data.accreditation ?? refreshedSettings.data.lab_accreditation};
          return {fresh, labSettings, organization: currentOrg.data};
        },
        build: async ({fresh, labSettings, organization}) => {
          const dateStr = fresh.project.results_issued_date || 'unreleased';
          const prefix = fresh.results.some(r => r.approval_metadata_source !== 'snapshot')
            ? 'UNVERIFIED_LEGACY_WORKING_COPY' : 'WORKING_COPY';
          const sanitizedCode = fresh.project.code.replace(/[^a-zA-Z0-9-_]/g, '_');
          const exportOptions = {includeMethodInfo, includeMDLs, groupByLabSection, labSettings};
          if (format === 'excel') {
            const workbook = await buildCOAWorkbook(fresh, exportOptions);
            fileName = prefix + '_' + sanitizedCode + '_' + dateStr + '.xlsx';
            return new Blob([await workbook.xlsx.writeBuffer()], {type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'});
          }
          if (format === 'pdf') {
            const pdf = await buildCOAPdf(fresh, {...exportOptions, organization});
            fileName = prefix + '_' + sanitizedCode + '_' + dateStr + '.pdf';
            return pdf.output('blob');
          }
          fileName = prefix + '_' + sanitizedCode + '_' + dateStr + '.csv';
          return new Blob([workingCopyCSV(fresh.samples, fresh.results, {projectCode:fresh.project.code,includeMethodInfo,includeMDLs,legacyWorkingCopy:fresh.summary.legacyWorkingCopy})],
            {type:'text/csv;charset=utf-8;'});
        },
      });
      // The asynchronous builder and final fresh authorization have completed.
      if (!active.current) return;
      const revoke = URL.revokeObjectURL.bind(URL);
      const url = URL.createObjectURL(blob);
      try {
        const link = document.createElement('a');
        link.href = url; link.download = fileName; link.click();
      } finally { setTimeout(() => revoke(url), 1000); }
      toast.success('Analytical working copy exported.');
      setOpen(false);
    } catch {
      if (active.current) toast.error('Export not completed. Verify your access and refresh the report before retrying.');
    } finally {
      running.current = false;
      if (active.current) setIsExporting(false);
    }
  };

  return (
    <Dialog open={open} onOpenChange={v => { if (!running.current) setOpen(v); }}>
      <DialogTrigger asChild>
        <Button variant="outline" className="gap-2">
          <FileSpreadsheet className="w-4 h-4" />
          Export Results
        </Button>
      </DialogTrigger>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2">
            <FileText className="w-5 h-5" />
            Export analytical working copy
          </DialogTitle>
          <DialogDescription>
            Export approved results for project {projectCode}. This is not an issued certificate.
          </DialogDescription>
        </DialogHeader>

        {isLoading ? (
          <div className="flex items-center justify-center py-8">
            <Loader2 className="w-6 h-6 animate-spin text-muted-foreground" />
          </div>
        ) : error ? (
          <div className="p-4 rounded-md bg-destructive/10 text-destructive text-sm">
            Error loading report data
          </div>
        ) : reportData ? (
          <div className="space-y-6">
            {/* Summary */}
            <div className="p-4 rounded-lg bg-muted/50 space-y-2">
              <div className="flex items-center justify-between">
                <span className="text-sm text-muted-foreground">Status</span>
                {reportData.summary.allApproved ? (
                  <Badge className="gap-1 bg-emerald-500">
                    <CheckCircle className="w-3 h-3" />
                    All Approved
                  </Badge>
                ) : reportData.summary.legacyWorkingCopy ? (
                  <Badge variant="secondary" className="gap-1">Unverified historical working copy</Badge>
                ) : (
                  <Badge variant="secondary" className="gap-1">
                    <AlertTriangle className="w-3 h-3" />
                    Incomplete{reportData.summary.pendingResults > 0 ? ` (${reportData.summary.pendingResults} pending)` : ' — approval evidence incomplete'}
                  </Badge>
                )}
              </div>
              <div className="flex items-center justify-between">
                <span className="text-sm text-muted-foreground">Total Samples</span>
                <span className="font-medium">{reportData.summary.totalSamples}</span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-sm text-muted-foreground">Approved Results</span>
                <span className="font-medium">{reportData.summary.approvedResults}</span>
              </div>
            </div>

            {!canExport && (
              <p role="alert" className="text-sm text-destructive">Complete current approval evidence is required. For historical records that cannot be verified, retrieve the stored certificate or authorized archive instead.</p>
            )}

            {reportData.results.some(r => r.approval_metadata_source !== 'snapshot') && (
              <p role="alert" className="text-sm text-amber-700">Some historical approvals have no approval-time metadata snapshot. A permitted legacy working copy uses current configuration and is not a verified historical report or issued certificate.</p>
            )}

            {/* Export Options */}
            <div className="space-y-4">
              <div>
                <Label>Export Format</Label>
                <Select value={format} onValueChange={(v) => setFormat(v as ExportFormat)}>
                  <SelectTrigger className="mt-1">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="excel">Excel (.xlsx) - Styled</SelectItem>
                    <SelectItem value="pdf">PDF (.pdf) - Working copy</SelectItem>
                    <SelectItem value="csv">CSV (.csv) - One row per result</SelectItem>
                  </SelectContent>
                </Select>
              </div>

              <div className="space-y-3">
                <div className="flex items-center gap-2">
                  <Checkbox
                    id="includeMethodInfo"
                    checked={includeMethodInfo}
                    onCheckedChange={(c) => setIncludeMethodInfo(c === true)}
                  />
                  <Label htmlFor="includeMethodInfo" className="font-normal">
                    Include analytical method codes
                  </Label>
                </div>

                <div className="flex items-center gap-2">
                  <Checkbox
                    id="includeMDLs"
                    checked={includeMDLs}
                    onCheckedChange={(c) => setIncludeMDLs(c === true)}
                  />
                  <Label htmlFor="includeMDLs" className="font-normal">
                    Include MDL/LOQ values
                  </Label>
                </div>

                <div className="flex items-center gap-2">
                  <Checkbox
                    id="groupByLabSection"
                    checked={groupByLabSection}
                    onCheckedChange={(c) => setGroupByLabSection(c === true)}
                    disabled={format === 'csv'}
                  />
                  <Label htmlFor="groupByLabSection" className="font-normal">
                    Separate by laboratory section (Excel/PDF)
                  </Label>
                </div>
              </div>
            </div>

            {/* Actions */}
            <div className="flex justify-end gap-2">
              <Button variant="outline" disabled={isExporting} onClick={() => { if (!running.current) setOpen(false); }}>
                Cancel
              </Button>
              <Button
                onClick={handleExport}
                disabled={!orgId || organization?.id !== orgId || !canExport || isFetching || !!error || isExporting}
                className="gap-2"
              >
                {isExporting ? (
                  <Loader2 className="w-4 h-4 animate-spin" />
                ) : (
                  <Download className="w-4 h-4" />
                )}
                Export Report
              </Button>
            </div>
          </div>
        ) : null}
      </DialogContent>
    </Dialog>
  );
}
