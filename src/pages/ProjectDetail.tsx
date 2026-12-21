import { isSampleFinished } from '@/lib/sampleProgress';
import { formatLabDate } from '@/lib/labDates';
import { TurnaroundIndicator,useTurnaroundToday } from '@/components/projects/TurnaroundIndicator';
import { useState } from 'react';
import { SampleMap } from '@/components/samples/SampleMap';
import { useParams, Link } from 'react-router-dom';
import { matrixLabel } from '@/constants/matrices';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import { useProject, useProjectSamples } from '@/hooks/useProjects';
import { Badge } from '@/components/ui/badge';
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from '@/components/ui/tooltip';
import { Button } from '@/components/ui/button';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { 
  ArrowLeft, 
  Calendar, 
  MapPin, 
  Building2, 
  Beaker,
  FileText,
  Clock,
  CheckCircle,
  XCircle,
  FileEdit,
  Plus,
  AlertTriangle,
} from 'lucide-react';
import { AddParametersDialog } from '@/components/samples/AddParametersDialog';
import { RemoveUnusedTestsDialog } from '@/components/samples/RemoveUnusedTestsDialog';
import { cn } from '@/lib/utils';
import { Skeleton } from '@/components/ui/skeleton';

const statusStyles = {
  active: 'status-pending',
  completed: 'status-approved',
  archived: 'status-draft',
};

const sampleStatusStyles: Record<string, string> = {
  received: 'status-draft',
  in_progress: 'status-pending',
  completed: 'status-approved',
  released: 'bg-emerald-100 text-emerald-800 dark:bg-emerald-900/30 dark:text-emerald-400',
  on_hold: 'status-rejected',
};

const sampleStatusIcons: Record<string, React.ElementType> = {
  received: FileEdit,
  in_progress: Clock,
  completed: CheckCircle,
  released: CheckCircle,
  on_hold: XCircle,
};



export default function ProjectDetail() {
  const {labels:matrixLabels}=useMatrixRegistry();
  const [mapOpen, setMapOpen] = useState(false);
  const today=useTurnaroundToday();
  const { id } = useParams<{ id: string }>();
  const { data: project, isLoading: projectLoading, error } = useProject(id || '', true);
  const samplesQuery = useProjectSamples(id || '');
  const samples = samplesQuery.isError ? undefined : samplesQuery.data;
  const samplesLoading = samplesQuery.isLoading;
  const sampleCount = samples ? samples.length : null;
  const finished = samples?.filter(s => isSampleFinished(s.status)).length;

  if (projectLoading) {
    return (
      <div className="space-y-6">
        <Skeleton className="h-8 w-64" />
        <Skeleton className="h-48 w-full" />
      </div>
    );
  }

  if (error || !project) {
    return (
      <div className="text-center py-12">
        <p className="text-muted-foreground mb-4">The requested project could not be found.</p>
        <Button asChild>
          <Link to="/projects">
            <ArrowLeft className="w-4 h-4 mr-2" />
            Back to Projects
          </Link>
        </Button>
      </div>
    );
  }

  return (
    <>
      <div className="space-y-6">
        {/* Back Button */}
        <Button variant="ghost" size="sm" asChild>
          <Link to="/projects">
            <ArrowLeft className="w-4 h-4 mr-2" />
            Back to Projects
          </Link>
        </Button>

        {/* Keep the actual project identity visible after opening a register row or deep link. */}
        <section aria-label="Selected project" className="min-w-0 space-y-1">
          <h2 className="text-xl font-semibold text-foreground [overflow-wrap:anywhere]">{project.title}</h2>
          <p className="text-sm font-mono text-muted-foreground [overflow-wrap:anywhere]">{project.code}</p>
        </section>

        {/* Project Info Card */}
        <div className="lab-section-card">
          <div className="lab-section-header">
            <h2 className="font-semibold text-foreground">Project Details</h2>
            <Badge 
              variant="outline" 
              className={cn('status-badge', statusStyles[project.status as keyof typeof statusStyles])}
            >
              {project.status}
            </Badge>
          </div>
          
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6 p-4">
            <div className="space-y-4">
              <div>
                <p className="text-sm text-muted-foreground">Client</p>
                <p className="font-medium flex items-center gap-2">
                  <Building2 className="w-4 h-4 text-muted-foreground" />
                  {project.client?.name || 'N/A'}
                </p>
              </div>
              
              {project.location && (
                <div>
                  <p className="text-sm text-muted-foreground">Location</p>
                  <p className="font-medium flex items-center gap-2">
                    <MapPin className="w-4 h-4 text-muted-foreground" />
                    {project.location}
                  </p>
                </div>
              )}
            </div>
            
            <div className="space-y-4">
              {project.sample_collection_date && (
                <div>
                  <p className="text-sm text-muted-foreground">Sample Collection Date</p>
                  <p className="font-medium flex items-center gap-2">
                    <Calendar className="w-4 h-4 text-muted-foreground" />
                    {formatLabDate(project.sample_collection_date)}
                  </p>
                </div>
              )}
              
              <div>
                <p className="text-sm text-muted-foreground">Turnaround</p>
                <TurnaroundIndicator project={project} today={today}/>
              </div>
              {project.sample_receipt_date && (
                <div>
                  <p className="text-sm text-muted-foreground">Sample Receipt Date</p>
                  <p className="font-medium flex items-center gap-2">
                    <Calendar className="w-4 h-4 text-muted-foreground" />
                    {formatLabDate(project.sample_receipt_date)}
                  </p>
                </div>
              )}
            </div>
            
            <div className="space-y-4">
              <div>
                <p className="text-sm text-muted-foreground">Visible samples</p>
                <p className="font-medium flex items-center gap-2">
                  <Beaker className="w-4 h-4 text-muted-foreground" />
                  {sampleCount ?? (samplesLoading ? 'Loading…' : 'Unavailable')}
                </p>
                {samples && <p className="text-xs text-muted-foreground">{finished}/{sampleCount} completed / released (recorded sample status)</p>}
              </div>
              
              {project.notes && (
                <div>
                  <p className="text-sm text-muted-foreground">Notes</p>
                  <p className="font-medium flex items-center gap-2">
                    <FileText className="w-4 h-4 text-muted-foreground" />
                    {project.notes}
                  </p>
                </div>
              )}
            </div>
          </div>
        </div>

        {/* Samples Table */}
        <div className="lab-section-card">
          <div className="lab-section-header">
            <h2 className="font-semibold text-foreground">
              Project Samples ({sampleCount ?? '—'})
            </h2>
            {samples && samples.length > 0 && (
              <div className="flex flex-wrap gap-2">
              <Button size="sm" variant="outline" aria-pressed={mapOpen} onClick={() => setMapOpen(!mapOpen)}>
                {mapOpen ? 'Sample table' : 'Sample map'}
              </Button>
              <AddParametersDialog projectId={id!} samples={samples}>
                <Button size="sm" variant="outline">
                  <Plus className="w-4 h-4 mr-1" />
                  Add Parameters
                </Button>
              </AddParametersDialog>
              {project.status === 'active' && <RemoveUnusedTestsDialog projectId={id!} samples={samples}/>}
              </div>
            )}
          </div>
          
          {samplesQuery.isError ? (
            <p role="alert" className="p-4 text-destructive">Sample status unavailable. <button type="button" className="underline" onClick={() => void samplesQuery.refetch()}>Retry</button></p>
          ) : samplesLoading ? (
            <div className="p-4 space-y-2">
              <Skeleton className="h-10 w-full" />
              <Skeleton className="h-10 w-full" />
              <Skeleton className="h-10 w-full" />
            </div>
          ) : samples && samples.length > 0 ? (
            mapOpen ? <SampleMap projectId={id!} /> : <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Sample ID</TableHead>
                  <TableHead>Field ID</TableHead>
                  <TableHead>Matrix</TableHead>
                  <TableHead>Location</TableHead>
                  <TableHead>Collection Date</TableHead>
                  <TableHead>Condition</TableHead>
                  <TableHead>Status</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {samples.map((sample) => {
                  const StatusIcon = sampleStatusIcons[sample.status] || FileEdit;
                  
                  return (
                    <TableRow key={sample.id}>
                      <TableCell>
                        <span className="flex items-center gap-2 font-medium">
                          <Beaker className="w-4 h-4 text-muted-foreground" />
                          {sample.sample_id}
                        </span>
                      </TableCell>
                      <TableCell className="text-muted-foreground">
                        {sample.field_id || '-'}
                      </TableCell>
                      <TableCell>
                        <Badge variant="outline">
                          {matrixLabels[sample.matrix] || matrixLabel(sample.matrix)}
                        </Badge>
                      </TableCell>
                      <TableCell className="text-muted-foreground">
                        {sample.location || '-'}
                        {sample.depth && (
                          <span className="block text-xs">{sample.depth}</span>
                        )}
                      </TableCell>
                      <TableCell className="text-sm">
                        {formatLabDate(sample.collection_date)}
                        {sample.collection_time && (
                          <span className="text-muted-foreground ml-1">
                            {sample.collection_time}
                          </span>
                        )}
                      </TableCell>
                      <TableCell>
                        {(() => {
                          const condition = sample.sample_condition;
                          let parsed: Record<string, string> = {};
                          if (typeof condition === 'string') {
                            try { parsed = JSON.parse(condition); } catch { parsed = condition ? { general: condition } : {}; }
                          } else if (condition && typeof condition === 'object') {
                            parsed = condition as Record<string, string>;
                          }
                          const damaged = Object.entries(parsed).filter(([_, v]) => v !== 'intact');
                          if (damaged.length === 0) {
                            return <span className="text-xs text-muted-foreground">All intact</span>;
                          }
                          return (
                            <TooltipProvider>
                              <Tooltip>
                                <TooltipTrigger asChild>
                                  <span className="inline-flex items-center gap-1 text-xs text-amber-600 dark:text-amber-400 cursor-help">
                                    <AlertTriangle className="w-3 h-3" />
                                    {damaged.length} issue{damaged.length > 1 ? 's' : ''}
                                  </span>
                                </TooltipTrigger>
                                <TooltipContent>
                                  <div className="space-y-1">
                                    {damaged.map(([container, cond]) => (
                                      <p key={container} className="text-xs capitalize">
                                        {container}: {(cond as string).replace('_', ' ')}
                                      </p>
                                    ))}
                                  </div>
                                </TooltipContent>
                              </Tooltip>
                            </TooltipProvider>
                          );
                        })()}
                      </TableCell>
                      <TableCell>
                        <Badge 
                          variant="outline" 
                          className={cn('status-badge gap-1', sampleStatusStyles[sample.status])}
                        >
                          <StatusIcon className="w-3 h-3" />
                          {sample.status.replace('_', ' ')}
                        </Badge>
                      </TableCell>
                    </TableRow>
                  );
                })}
              </TableBody>
            </Table>
          ) : (
            <div className="p-8 text-center text-muted-foreground">
              No samples found for this project.
            </div>
          )}
        </div>
      </div>
    </>
  );
}
