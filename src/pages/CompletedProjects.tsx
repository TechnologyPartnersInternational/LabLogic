import { useLayoutEffect, useRef, useState } from 'react';
import { toast } from 'sonner';
import { Link } from 'react-router-dom';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { readReportPages } from '@/lib/reportIntegrity';
import { verifyArchiveContents } from '@/lib/archiveScope';

import { PagedArchiveDialog } from '@/components/reports/PagedArchiveDialog';
import { IssuedCertificateDialog } from '@/components/reports/IssuedCertificateDialog';
import { COAExportDialog } from '@/components/reports/COAExportDialog';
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
  Search,
  Archive,
  Loader2,
  Calendar,
  Building2,
  Eye,
  FileSpreadsheet,
  CheckCircle,
} from 'lucide-react';

export default function CompletedProjects() {
  const { user, profile, roles } = useAuth();
  const key = JSON.stringify([user?.id, profile?.id, profile?.organization_id, roles.map(r => [r.role,r.department_id]).sort()]);
  return <CompletedProjectsContent key={key} />;
}

function CompletedProjectsContent() {
  const [searchTerm, setSearchTerm] = useState('');
  const [exportingId, setExportingId] = useState<string | null>(null);
  const active = useRef(false), running = useRef(false);
  useLayoutEffect(() => { active.current = true; return () => { active.current = false; }; }, []);

  const { user, profile, roles, isAdmin, isLabSupervisor, isQaOfficer } = useAuth();
  const orgId = profile?.id === user?.id ? profile?.organization_id : null;
  const roleKey = roles.map(r => `${r.role}:${r.department_id ?? ''}`).sort().join('|');
  const canRead = isAdmin || isLabSupervisor || isQaOfficer;
  const { data, isLoading, isError, refetch } = useQuery({
    queryKey: ['completed-projects', orgId, user?.id, roleKey],
    enabled: !!orgId && !!user?.id && canRead,
    queryFn: async () => {
      if (!orgId || !user?.id || !canRead) throw new Error('Laboratory reporting access required');
      const rows = await readReportPages((from, to) => supabase
        .from('projects')
        .select('id, code, title, status, location, sample_collection_date, sample_receipt_date, results_issued_date, released_at, released_by, released_by_name, release_notes, client:clients(name)', { count: 'exact' })
        .eq('organization_id', orgId)
        .eq('status', 'completed')
        .order('results_issued_date', { ascending: false }).order('id').range(from, to));
      const projectsWithCounts = [];
      for (const project of rows) {
        const { count, error } = await supabase
          .from('samples').select('id', { count: 'exact', head: true })
          .eq('organization_id', orgId).eq('project_id', project.id);
        if (error || count === null) throw new Error('Sample count unavailable');
        projectsWithCounts.push({ ...project, sampleCount: count });
      }
      return projectsWithCounts;
    },
  });
  const projects = isError ? undefined : data;

  const verifyArchiveSession = async (actorId: string, expectedLab: string) => {
    if (!active.current) throw new Error('Archive session ended');
    const { data, error } = await supabase.auth.getUser();
    if (error || data.user?.id !== actorId) throw new Error('Session changed');
    const profile = await supabase.from('profiles').select('organization_id').eq('id', actorId).single();
    if (profile.error || profile.data?.organization_id !== expectedLab) throw new Error('Laboratory changed');
    const grant = await supabase.from('user_roles').select('role').eq('user_id',actorId)
      .eq('organization_id',expectedLab).eq('role','admin').limit(1).maybeSingle();
    if (grant.error || grant.data?.role !== 'admin' || !active.current) throw new Error('Archive authorization changed');
  };

  const exportReleasedRecords = async (projectId: string, projectCode: string) => {
    if (!isAdmin || !orgId || !user?.id || exportingId || running.current || !active.current) return;
    running.current = true;
    const actorId = user.id;
    setExportingId(projectId);
    try {
      await verifyArchiveSession(actorId, orgId);
      const { data: archive, error } = await supabase.rpc('export_released_project_records', { _project_id: projectId });
      if (error || typeof archive !== 'string' || !archive) throw new Error('Archive could not be retrieved');
      // Do not download a response after the authenticated account has changed.
      await verifyArchiveContents(archive, actorId, orgId, projectId);
      await verifyArchiveSession(actorId, orgId);
      // Save the server's JSON text verbatim, preserving decimal precision.
      const revoke = URL.revokeObjectURL.bind(URL);
      const url = URL.createObjectURL(new Blob([archive], { type: 'application/json;charset=utf-8' }));
      try {
        const link = document.createElement('a');
        link.href = url;
        link.download = `RELEASED_RECORDS_${projectCode.replace(/[^a-zA-Z0-9_-]/g, '_')}_${projectId}.json`;
        link.click();
      } finally {
        setTimeout(() => revoke(url), 1000);
      }
      toast.success('Released project records exported. Store this file securely.');
    } catch {
      if (active.current) toast.error('Released records could not be exported. Verify access and release status; contact support for large archives.');
    } finally {
      running.current = false;
      if (active.current) setExportingId(null);
    }
  };

  const exportLaboratoryRecords = async () => {
    if (!isAdmin || !orgId || !user?.id || exportingId || running.current || !active.current) return;
    running.current = true;
    const actorId = user.id;
    setExportingId('laboratory');
    try {
      await verifyArchiveSession(actorId, orgId);
      const { data: archive, error } = await supabase.rpc('export_laboratory_records');
      if (error || typeof archive !== 'string' || !archive) throw new Error('Archive unavailable');
      await verifyArchiveContents(archive, actorId, orgId);
      await verifyArchiveSession(actorId, orgId);
      const revoke = URL.revokeObjectURL.bind(URL);
      const url = URL.createObjectURL(new Blob([archive], { type: 'application/json;charset=utf-8' }));
      try {
        const link = document.createElement('a');
        link.href = url;
        link.download = `LABORATORY_RECORDS_${orgId}.json`;
        link.click();
      } finally {
        setTimeout(() => revoke(url), 1000);
      }
      toast.success('Laboratory records exported. Store this confidential file securely.');
    } catch {
      if (active.current) toast.error('Laboratory archive unavailable. Verify administrator access; contact support for oversized archives.');
    } finally {
      running.current = false;
      if (active.current) setExportingId(null);
    }
  };

  const filteredProjects = projects?.filter(p =>
    p.code.toLowerCase().includes(searchTerm.toLowerCase()) ||
    p.title.toLowerCase().includes(searchTerm.toLowerCase()) ||
    p.client?.name?.toLowerCase().includes(searchTerm.toLowerCase())
  );

  return (
    <>
      <div className="space-y-6">
        {/* Summary */}
        <div className="lab-section-card p-4">
          <div className="flex items-center gap-3">
            <div className="p-3 rounded-lg bg-emerald-500/10">
              <Archive className="w-6 h-6 text-emerald-500" />
            </div>
            <div>
              <p className="text-2xl font-bold">{isLoading || isError ? '—' : projects?.length || 0}</p>
              <p className="text-sm text-muted-foreground">Completed & Released Projects</p>
            </div>
          </div>
        </div>

        {/* Search */}
        <div className="relative max-w-sm">
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-muted-foreground" />
          <Input
            placeholder="Search completed projects..."
            value={searchTerm}
            onChange={(e) => setSearchTerm(e.target.value)}
            className="pl-9"
          />
        </div>

        {isAdmin && <div className="space-y-2">
          <Button variant="outline" disabled={!orgId || !!exportingId} onClick={() => void exportLaboratoryRecords()}>
            {exportingId === 'laboratory' ? 'Exporting…' : 'Export laboratory records (JSON)'}
          </Button>
          <PagedArchiveDialog />
          <p className="text-sm text-muted-foreground">Confidential administrator export: all retained operational records, including active and released projects, configuration, and available analytical evidence. Authentication, invitations, notifications and binary files other than stored certificate PDFs are excluded. This is not a complete database backup. Larger collections can be downloaded in numbered pages; a coordinated offline backup is needed for a cross-collection point-in-time snapshot.</p>
          <p className="text-sm text-muted-foreground">Archive JSON on a project exports only that released project's records.</p>
        </div>}
        {/* Projects Table */}
        <div className="lab-section-card">
          <div className="lab-section-header">
            <h2 className="font-semibold text-foreground flex items-center gap-2">
              <CheckCircle className="w-5 h-5 text-emerald-500" />
              Released Projects
            </h2>
          </div>

          {isLoading ? (
            <div className="flex items-center justify-center py-12">
              <Loader2 className="w-8 h-8 animate-spin text-muted-foreground" />
            </div>
          ) : isError ? (
            <div role="alert" className="p-6 text-center space-y-3">
              <p className="text-sm text-destructive">Released projects could not be loaded.</p>
              <Button variant="outline" onClick={() => void refetch()}>Retry</Button>
            </div>
          ) : filteredProjects && filteredProjects.length > 0 ? (
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Project Code</TableHead>
                  <TableHead>Title</TableHead>
                  <TableHead>Client</TableHead>
                  <TableHead>Samples</TableHead>
                  <TableHead>Released (WAT)</TableHead>
                  <TableHead>Release record</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredProjects.map((project) => (
                  <TableRow key={project.id}>
                    <TableCell>
                      <Link 
                        to={`/projects/${project.id}`}
                        className="font-medium text-primary hover:underline"
                      >
                        {project.code}
                      </Link>
                    </TableCell>
                    <TableCell className="max-w-[200px] truncate">{project.title}</TableCell>
                    <TableCell>
                      <span className="flex items-center gap-1 text-sm">
                        <Building2 className="w-3 h-3 text-muted-foreground" />
                        {project.client?.name || 'N/A'}
                      </span>
                    </TableCell>
                    <TableCell>{project.sampleCount}</TableCell>
                    <TableCell>
                      <span className="flex items-center gap-1 text-sm">
                        <Calendar className="w-3 h-3 text-muted-foreground" />
                        {project.results_issued_date 
                          ? new Date(project.results_issued_date + 'T00:00:00Z').toLocaleDateString('en-NG', { timeZone: 'Africa/Lagos' })
                          : 'N/A'}
                      </span>
                    </TableCell>
                    <TableCell className="max-w-[260px]">
                      {project.released_by ? (
                        <div className="space-y-1 text-sm">
                          <p title={project.released_by} className="break-words">{project.released_by_name || project.released_by}</p>
                          {project.released_at && <p className="text-muted-foreground">{new Date(project.released_at).toLocaleString('en-NG', { timeZone: 'Africa/Lagos' })}</p>}
                          {project.release_notes && <p className="whitespace-pre-wrap break-words">{project.release_notes}</p>}
                        </div>
                      ) : <span className="text-sm text-muted-foreground">Legacy release — actor not recorded</span>}
                    </TableCell>
                    <TableCell>
                      <div className="flex items-center justify-end gap-2">
                        <Button variant="ghost" size="sm" asChild>
                          <Link to={`/projects/${project.id}`}>
                            <Eye className="w-4 h-4" />
                          </Link>
                        </Button>
                        <IssuedCertificateDialog projectId={project.id} />
                        <COAExportDialog
                          projectId={project.id}
                          projectCode={project.code}
                        />
                        {isAdmin && (project.results_issued_date || project.released_at) && (
                          <Button variant="outline" size="sm" disabled={!!exportingId}
                            onClick={() => void exportReleasedRecords(project.id, project.code)}>
                            {exportingId === project.id ? 'Exporting…' : 'Archive JSON'}
                          </Button>
                        )}
                      </div>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          ) : (
            <div className="p-12 text-center text-muted-foreground">
              <Archive className="w-12 h-12 mx-auto mb-4 opacity-50" />
              <p className="font-medium">No completed projects</p>
              <p className="text-sm">
                Projects will appear here after they have been released to clients
              </p>
            </div>
          )}
        </div>
      </div>
    </>
  );
}
