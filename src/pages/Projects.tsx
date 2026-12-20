import { WorkspaceHeading, MetricStrip, RegisterHeader, CountProgress } from '@/components/workspace/Workspace';
import { useSamples } from '@/hooks/useSamples';
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from '@/components/ui/dialog';
import { formatLabDate } from '@/lib/labDates';
import { TurnaroundIndicator,useTurnaroundToday } from '@/components/projects/TurnaroundIndicator';
import { providerErrorMessage } from '@/lib/errorMessage';
import { useEffect, useRef, useState } from 'react';
import { useAuth } from '@/hooks/useAuth';
import { Link, useNavigate, useSearchParams } from 'react-router-dom';

import { useProjects, useDeleteProject } from '@/hooks/useProjects';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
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
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from '@/components/ui/alert-dialog';
import { Plus, Search, ExternalLink, Trash2, ChevronRight } from 'lucide-react';
import { cn } from '@/lib/utils';
import { Skeleton } from '@/components/ui/skeleton';
import { toast } from 'sonner';

export default function Projects() {
  const navigate = useNavigate();
  const today=useTurnaroundToday();
  const { isAdmin, user, profile } = useAuth();
  const deleteScope = `${user?.id ?? ''}:${profile?.organization_id ?? ''}`;
  const [searchParams] = useSearchParams();
  const urlQuery = searchParams.get('q') ?? '';
  const [searchQuery, setSearchQuery] = useState(urlQuery);
  const [statusFilter, setStatusFilter] = useState('all');
  const [quickSelection, setQuickSelection] = useState<{id: string; scope: string} | null>(null);
  const samplesQuery = useSamples(true);
  const [page, setPage] = useState(0);
  useEffect(() => setSearchQuery(urlQuery), [urlQuery]);
  const [projectToDelete, setProjectToDelete] = useState<{ id: string; code: string; scope: string } | null>(null);
  const [deleteError, setDeleteError] = useState<string | null>(null);
  const deleteLock = useRef(false);
  const { data: projects, isLoading, error } = useProjects(true);
  const deleteProject = useDeleteProject();
  // Resolve from the current authorized register, never from a captured record.
  const quickProject = !error && !isLoading && quickSelection?.scope === deleteScope
    ? projects?.find(project => project.id === quickSelection.id) : undefined;
  useEffect(() => { setQuickSelection(null); }, [deleteScope]);
  useEffect(() => {
    if (quickSelection && !isLoading && (error || !quickProject)) setQuickSelection(null);
  }, [quickSelection, isLoading, error, quickProject]);

  const statusStyles: Record<string, string> = {
    active: 'status-pending',
    completed: 'status-approved',
    archived: 'status-draft',
  };

  const filteredProjects = (projects ?? []).filter(project =>
    (statusFilter === 'all' || project.status === statusFilter) &&
    [project.title, project.code, project.client?.name, project.location].some(value => value?.toLowerCase().includes(searchQuery.toLowerCase()))
  );
  const progressByProject = new Map<string, { total: number; completed: number }>();
  for (const sample of samplesQuery.data ?? []) {
    const progress = progressByProject.get(sample.project_id) ?? { total: 0, completed: 0 };
    progress.total++;
    if (sample.status === 'completed' || sample.status === 'released') progress.completed++;
    progressByProject.set(sample.project_id, progress);
  }

  const pageSize = 50;
  const pageCount = Math.max(1, Math.ceil(filteredProjects.length / pageSize));
  const currentPage = Math.min(page, pageCount - 1);
  const visibleProjects = filteredProjects.slice(currentPage * pageSize, (currentPage + 1) * pageSize);
  useEffect(() => setPage(0), [searchQuery, statusFilter]);

  const selectedProject = projects?.find(project => project.id === projectToDelete?.id);
  const deletionBlocked = !projectToDelete ? null
    : !isAdmin || projectToDelete.scope !== deleteScope ? 'Administrator access is required.'
    : !selectedProject ? 'Project is no longer available. Refresh the register.'
    : selectedProject.status === 'completed' || selectedProject.results_issued_date ? 'Completed or issued projects cannot be deleted.'
    : samplesQuery.isLoading || samplesQuery.isError || !samplesQuery.data ? 'Sample records are unavailable. Refresh before deleting a project.'
    : (progressByProject.get(selectedProject.id)?.total ?? 0) > 0 ? 'This project has associated samples and cannot be deleted.'
    : null;

  const handleDeleteProject = async () => {
    if (!projectToDelete || deletionBlocked || deleteLock.current) return;
    deleteLock.current = true;
    setDeleteError(null);
    try {
      await deleteProject.mutateAsync(projectToDelete.id);
      toast.success(`Project ${projectToDelete.code} deleted successfully`);
      setProjectToDelete(null);
    } catch (err: unknown) {
      // Preserve only fixed, intentional workflow messages. A rejected
      // transport Error may contain a private backend payload.
      const known = err instanceof Error && [
        'This project has associated records and cannot be deleted.',
        'Project was not deleted. Check access and current status.',
      ].includes(err.message);
      setDeleteError(known && err instanceof Error ? err.message : providerErrorMessage(err,
        'Project deletion could not be confirmed. Refresh the project register before retrying.'));
    } finally {
      deleteLock.current = false;
    }
  };

  if (error) {
    return (
      <div className="p-8 text-center text-destructive">
        Error loading projects. Please try again.
      </div>
    );
  }

  return (
    <>
      <div className="lab-workspace">
        <WorkspaceHeading title="Projects" description="Manage project records and follow sample progress across the laboratory." actions={
          <Button id="new-project-link" onClick={() => navigate('/projects/new')}><Plus className="w-4 h-4 mr-2" />New Project</Button>
        } />
        <MetricStrip label="Project status" metrics={[
          { label: 'All projects', value: isLoading ? '—' : projects?.length ?? 0, active: statusFilter === 'all', onSelect: () => setStatusFilter('all') },
          ...['active', 'completed', 'archived'].map(status => ({
            label: status[0].toUpperCase() + status.slice(1), value: isLoading ? '—' : projects?.filter(p => p.status === status).length ?? 0,
            active: statusFilter === status, onSelect: () => setStatusFilter(status),
          })),
        ]} />
        <div className="lab-section-card">
          <RegisterHeader title="Project register" count={isLoading ? undefined : `${filteredProjects.length} projects`}>
            <div className="relative flex-1 min-w-[170px] max-w-sm">
              <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-muted-foreground" />
              <Input aria-label="Search projects" placeholder="Search project, client or location" value={searchQuery}
                onChange={e => setSearchQuery(e.target.value)} className="pl-9" />
            </div>
            <select aria-label="Project status" className="h-9 rounded-md border bg-card px-2 text-sm" value={statusFilter} onChange={e => setStatusFilter(e.target.value)}>
              <option value="all">All statuses</option><option value="active">Active</option><option value="completed">Completed</option><option value="archived">Archived</option>
            </select>
            {(searchQuery || statusFilter !== 'all') && <Button variant="ghost" size="sm" onClick={() => { setSearchQuery(''); setStatusFilter('all'); }}>Clear filters</Button>}
          </RegisterHeader>
          {isLoading ? (
            <div className="p-4 space-y-2">
              <Skeleton className="h-10 w-full" />
              <Skeleton className="h-10 w-full" />
              <Skeleton className="h-10 w-full" />
            </div>
          ) : (
            <Table className="workspace-register-table">
              <TableHeader>
                <TableRow>
                  <TableHead>Project</TableHead>
                  <TableHead>Client / location</TableHead>
                  <TableHead>Receipt date</TableHead>
                  <TableHead>Turnaround</TableHead>
                  <TableHead>Visible samples completed / released</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead className="w-[100px] text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredProjects.length === 0 ? (
                  <TableRow>
                    <TableCell colSpan={7} className="text-center py-8 text-muted-foreground">
                      {(searchQuery || statusFilter !== 'all') ? 'No projects match your filters.' : 'No projects found.'}
                    </TableCell>
                  </TableRow>
                ) : (
                  visibleProjects.map((project) => (
                    <TableRow key={project.id}>
                      <TableCell>
                        <Link to={`/projects/${project.id}`} className="workspace-identity">{project.title}</Link>
                        <span className="workspace-secondary">{project.code}</span>
                      </TableCell>
                      <TableCell><span>{project.client?.name || 'N/A'}</span><span className="workspace-secondary">{project.location || '—'}</span></TableCell>
                      <TableCell className="whitespace-nowrap">{project.sample_receipt_date ? formatLabDate(project.sample_receipt_date) : '—'}</TableCell>
                      <TableCell><TurnaroundIndicator project={project} today={today}/></TableCell>
                      <TableCell>
                        {samplesQuery.isError ? <span className="text-xs text-destructive">Unavailable</span> : samplesQuery.isLoading || !samplesQuery.data ? <Skeleton className="h-3 w-20" /> :
                          <CountProgress value={progressByProject.get(project.id)?.completed ?? 0} total={progressByProject.get(project.id)?.total ?? 0}/>}
                      </TableCell>
                      <TableCell>
                        <Badge 
                          variant="outline" 
                          className={cn('status-badge', statusStyles[project.status])}
                        >
                          {project.status[0].toUpperCase() + project.status.slice(1)}
                        </Badge>
                      </TableCell>
                      <TableCell>
                        <div className="flex items-center justify-end gap-1">
                          <Button variant="ghost" size="icon" asChild aria-label={`Open project ${project.code}`}>
                            <Link to={`/projects/${project.id}`}>
                              <ExternalLink className="w-4 h-4" />
                            </Link>
                          </Button>
                          <Button variant="ghost" size="icon" aria-label={`Quick view ${project.code}`} onClick={() => setQuickSelection({id:project.id,scope:deleteScope})}><ChevronRight className="w-4 h-4" /></Button>
                          {isAdmin && <Button
                            variant="ghost"
                            size="icon"
                            aria-label={`Delete project ${project.code}`} className="text-destructive hover:text-destructive hover:bg-destructive/10"
                            onClick={() => { setDeleteError(null); setProjectToDelete({ id: project.id, code: project.code, scope: deleteScope }); }}
                          >
                            <Trash2 className="w-4 h-4" />
                          </Button>}
                        </div>
                      </TableCell>
                    </TableRow>
                  ))
                )}
              </TableBody>
            </Table>
          )}
          {!isLoading && filteredProjects.length > 0 && (
            <div className="flex flex-wrap items-center justify-between gap-2 border-t p-3 text-sm">
              <span>Showing {currentPage * pageSize + 1}–{Math.min((currentPage + 1) * pageSize, filteredProjects.length)} of {filteredProjects.length} projects</span>
              <div className="flex items-center gap-2">
                <Button variant="outline" size="sm" disabled={currentPage === 0} onClick={() => setPage(currentPage - 1)}>Previous</Button>
                <span>Page {currentPage + 1} of {pageCount}</span>
                <Button variant="outline" size="sm" disabled={currentPage + 1 >= pageCount} onClick={() => setPage(currentPage + 1)}>Next</Button>
              </div>
            </div>
          )}
        </div>
      </div>

      <Dialog open={!!quickProject} onOpenChange={open => !open && setQuickSelection(null)}>
        {quickProject && <DialogContent><DialogHeader><DialogTitle>{quickProject.title}</DialogTitle><DialogDescription>{quickProject.code} · {quickProject.status}</DialogDescription></DialogHeader>
          <dl className="grid grid-cols-2 gap-4 text-sm">
            <div><dt className="text-muted-foreground">Client</dt><dd>{quickProject.client?.name || '—'}</dd></div>
            <div><dt className="text-muted-foreground">Location</dt><dd>{quickProject.location || '—'}</dd></div>
            <div><dt className="text-muted-foreground">Date received</dt><dd>{quickProject.sample_receipt_date ? formatLabDate(quickProject.sample_receipt_date) : '—'}</dd></div>
            <div><dt className="text-muted-foreground">Turnaround</dt><dd><TurnaroundIndicator project={quickProject} today={today}/></dd></div>
            <div><dt className="text-muted-foreground">Samples completed / released</dt><dd>{samplesQuery.isError || !samplesQuery.data ? 'Unavailable' : <CountProgress value={progressByProject.get(quickProject.id)?.completed ?? 0} total={progressByProject.get(quickProject.id)?.total ?? 0}/>}</dd></div>
          </dl>
          <div className="flex flex-wrap justify-end gap-2"><Button variant="outline" asChild><Link to={`/samples?project=${quickProject.id}`}>View samples</Link></Button>
          <Button variant="outline" asChild><Link to={`/results?project=${quickProject.id}`}>Results Entry</Link></Button><Button asChild><Link to={`/projects/${quickProject.id}`}>Open project</Link></Button></div>
        </DialogContent>}
      </Dialog>

      {/* Delete Confirmation Dialog */}
      <AlertDialog open={!!projectToDelete && isAdmin && projectToDelete.scope === deleteScope} onOpenChange={(open) => { if (!open && !deleteLock.current) setProjectToDelete(null); }}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Delete Project</AlertDialogTitle>
            <AlertDialogDescription>
              {deletionBlocked || <>Permanently delete empty project <strong>{projectToDelete?.code}</strong>? Projects with associated records cannot be deleted. This action cannot be undone.</>}
            </AlertDialogDescription>
          </AlertDialogHeader>
          {deleteError && <p role="alert" className="text-sm text-destructive">{deleteError}</p>}
          <AlertDialogFooter>
            <AlertDialogCancel disabled={deleteProject.isPending}>Cancel</AlertDialogCancel>
            <AlertDialogAction
              onClick={(event) => { event.preventDefault(); void handleDeleteProject(); }}
              className="bg-destructive text-destructive-foreground hover:bg-destructive/90"
              disabled={deleteProject.isPending || !!deletionBlocked}
            >
              {deleteProject.isPending ? 'Deleting...' : 'Delete'}
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </>
  );
}
