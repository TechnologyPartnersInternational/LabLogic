import { WorkspaceHeading, MetricStrip, RegisterHeader, CountProgress } from '@/components/workspace/Workspace';
import { useState } from 'react';
import { useAuth } from '@/hooks/useAuth';
import { canReleaseFromReports } from '@/lib/accessPolicy';

import { useReleasableProjects } from '@/hooks/useReportData';
import { partitionReleaseProjects } from '@/lib/releaseRegister';
import { ScopedReportDialog } from '@/components/reports/ScopedReportDialog';
import { COAExportDialog } from '@/components/reports/COAExportDialog';
import { ReleaseProjectDialog } from '@/components/reports/ReleaseProjectDialog';
import { ReportLiveRefresh } from '@/components/reports/SampleStatusSyncManager';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Input } from '@/components/ui/input';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import {
  Tabs,
  TabsContent,
  TabsList,
  TabsTrigger,
} from '@/components/ui/tabs';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  FileText,
  Search,
  CheckCircle,
  Clock,
  Send,
  Archive,
  Loader2,
  FolderKanban,
} from 'lucide-react';
import { cn } from '@/lib/utils';

export default function Reports() {
  const { isAdmin, isLabSupervisor, isQaOfficer } = useAuth();
  const canRelease = canReleaseFromReports({ isAdmin, isLabSupervisor, isQaOfficer });
  const [searchTerm, setSearchTerm] = useState('');
  const [statusFilter, setStatusFilter] = useState<'all' | 'ready' | 'pending'>('all');
  const { data, isLoading, isError, refetch } = useReleasableProjects();
  const register = partitionReleaseProjects(isError ? undefined : data);
  const selectedProjects = register?.[statusFilter];
  const search = searchTerm.toLowerCase();
  const filteredProjects = selectedProjects?.filter(p =>
    p.code.toLowerCase().includes(search) ||
    p.title.toLowerCase().includes(search) ||
    p.client?.name?.toLowerCase().includes(search)
  );
  const readyCount = register?.ready.length ?? 0;
  const pendingCount = register?.pending.length ?? 0;

  return (
    <>
      <ReportLiveRefresh />
      <div className="lab-workspace">
        <WorkspaceHeading title="Reports & Release" description="Review project readiness and issue certificates through the existing release process."/>
        {!canRelease && <p className="text-sm text-muted-foreground">QA reporting view. Release and draft certificate export are restricted to existing release roles.</p>}
        <MetricStrip label="Release readiness" metrics={[
          {label:'All unreleased projects', value:isError || isLoading ? '—' : readyCount + pendingCount, active: statusFilter === 'all', onSelect: () => setStatusFilter('all')},
          {label:'Ready for release', value:isError || isLoading ? '—' : readyCount, active: statusFilter === 'ready', onSelect: () => setStatusFilter('ready')},
          {label:'Pending approval', value:isError || isLoading ? '—' : pendingCount, active: statusFilter === 'pending', onSelect: () => setStatusFilter('pending')},
        ]}/>
        <div className="lab-section-card">
          <RegisterHeader title="Project release register" count={isError || isLoading ? undefined : `${filteredProjects?.length ?? 0} projects`}>
            <div className="relative flex-1 min-w-[170px] max-w-sm"><Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-muted-foreground"/><Input aria-label="Search projects" placeholder="Search projects..." value={searchTerm} onChange={e => setSearchTerm(e.target.value)} className="pl-9"/></div>
            <Select value={statusFilter} onValueChange={v => setStatusFilter(v as typeof statusFilter)}>
              <SelectTrigger aria-label="Release status" className="w-[180px]"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="all">All unreleased</SelectItem><SelectItem value="ready">Ready for release</SelectItem><SelectItem value="pending">Pending approval</SelectItem></SelectContent>
            </Select>
          </RegisterHeader>
          {isLoading ? (
            <div className="flex items-center justify-center py-12">
              <Loader2 className="w-8 h-8 animate-spin text-muted-foreground" />
            </div>
          ) : isError ? (
            <div role="alert" className="p-6 text-center space-y-3">
              <p className="text-sm text-destructive">Project readiness could not be verified. Release actions are unavailable.</p>
              <Button variant="outline" onClick={() => void refetch()}>Retry</Button>
            </div>
          ) : filteredProjects && filteredProjects.length > 0 ? (
            <Table className="workspace-register-table">
              <TableHeader>
                <TableRow>
                  <TableHead>Project</TableHead>
                  <TableHead>Client</TableHead>
                  <TableHead>Samples</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredProjects.map((project) => (
                  <TableRow key={project.id}>
                    <TableCell><span className="font-medium">{project.title}</span><span className="workspace-secondary">{project.code}</span></TableCell>
                    <TableCell>{project.client?.name || 'N/A'}</TableCell>
                    <TableCell>
                      <CountProgress value={project.completedSamples} total={project.totalSamples}/>
                    </TableCell>
                    <TableCell>
                      {project.isReadyForRelease ? (
                        <Badge variant="outline" className="status-badge status-approved gap-1">
                          <CheckCircle className="w-3 h-3" />
                          Ready
                        </Badge>
                      ) : (
                        <Badge variant="secondary" className="gap-1">
                          <Clock className="w-3 h-3" />
                          {project.chronologyValid === false ? 'Check project dates' : project.totalResults > 0 && project.approvedResults === project.totalResults ? 'Approval evidence incomplete' : 'Pending'}
                        </Badge>
                      )}
                      {project.chronologyValid === false && <p className="mt-1 text-xs text-muted-foreground">Check the collection, receipt and analysis dates. The issue date cannot precede analysis.</p>}
                      {!project.isReadyForRelease && project.chronologyValid !== false && project.totalResults > 0 && project.approvedResults === project.totalResults &&
                        <p className="mt-1 text-xs text-muted-foreground">QA should verify current approval records and use controlled reapproval where required.</p>}
                    </TableCell>
                    <TableCell>
                      <div className="flex items-center justify-end gap-2">
                        {(isQaOfficer || isAdmin) && <ScopedReportDialog projectId={project.id}/>}
                        {canRelease && <COAExportDialog
                          projectId={project.id}
                          projectCode={project.code}
                        />}
                        {canRelease && <ReleaseProjectDialog
                          projectId={project.id}
                          projectCode={project.code}
                          isReadyForRelease={project.isReadyForRelease}
                        />}
                      </div>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          ) : (
            <div className="p-12 text-center text-muted-foreground">
              <FileText className="w-12 h-12 mx-auto mb-4 opacity-50" />
              <p className="font-medium">No projects found</p>
              <p className="text-sm">
                {searchTerm 
                  ? 'Try adjusting your search criteria'
                  : 'Projects with approved results will appear here'}
              </p>
            </div>
          )}
        </div>
      </div>
    </>
  );
}
