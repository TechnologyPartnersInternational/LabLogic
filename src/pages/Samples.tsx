import { WorkspaceHeading, MetricStrip, RegisterHeader, CountProgress } from '@/components/workspace/Workspace';
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from '@/components/ui/dialog';
import { formatLabDate } from '@/lib/labDates';
import { useEffect, useState } from 'react';
import { matrixLabel } from '@/constants/matrices';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import { Link, useSearchParams } from 'react-router-dom';

import { useSamples } from '@/hooks/useSamples';
import { useProjects } from '@/hooks/useProjects';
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
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { Search, Clock, CheckCircle, FileEdit, Plus, ChevronRight } from 'lucide-react';
import { cn } from '@/lib/utils';
import { Skeleton } from '@/components/ui/skeleton';
import { RegisterSamplesDialog } from '@/components/samples/RegisterSamplesDialog';
import { useResultsBySample } from '@/hooks/useResults';
import { QcPairDialog } from '@/components/samples/QcPairDialog';
import { isQcSampleType, isBlankQcSampleType } from '@/lib/qcSampleTypes';
import { BlankQcDialog } from '@/components/samples/BlankQcDialog';
import type { Sample } from '@/hooks/useSamples';
import { CorrectSampleLabels } from '@/components/samples/CorrectSampleLabels';
import { SampleCustody } from '@/components/samples/SampleCustody';
import { SampleCancellation } from '@/components/samples/SampleCancellation';

export default function Samples() {
  const {labels:matrixLabels}=useMatrixRegistry();
  const [searchParams, setSearchParams] = useSearchParams();
  const urlQuery = searchParams.get('q') ?? '';
  const [searchQuery, setSearchQuery] = useState(urlQuery);
  const [page, setPage] = useState(0);
  useEffect(() => setSearchQuery(urlQuery), [urlQuery]);
  const [statusFilter, setStatusFilter] = useState<string>('all');
  // The selected project belongs to the URL so shortcuts, refresh and browser
  // navigation all use the same project for the rows and status counts.
  const projectFilter = searchParams.get('project') || 'all';
  const setProjectFilter = (value: string) => {
    const next = new URLSearchParams(searchParams);
    if (value === 'all') next.delete('project'); else next.set('project', value);
    setSearchParams(next);
  };
  const [matrixFilter, setMatrixFilter] = useState('all');
  const [qcFilter, setQcFilter] = useState('all');
  const { data: samples, isLoading, error } = useSamples(true);
  const { data: projects, isError: projectsError } = useProjects(true);

  const statusStyles: Record<string, string> = {
    received: 'status-draft',
    in_progress: 'status-pending',
    completed: 'status-approved',
    released: 'status-approved',
    cancelled: 'status-draft',
  };

  const statusIcons: Record<string, React.ElementType> = {
    received: FileEdit,
    in_progress: Clock,
    completed: CheckCircle,
    released: CheckCircle,
    cancelled: FileEdit,
  };

  

  const filteredSamples = samples?.filter(sample => {
    const matchesSearch = 
      sample.sample_id.toLowerCase().includes(searchQuery.toLowerCase()) ||
      sample.field_id?.toLowerCase().includes(searchQuery.toLowerCase()) ||
      sample.location?.toLowerCase().includes(searchQuery.toLowerCase()) || sample.project?.code?.toLowerCase().includes(searchQuery.toLowerCase());
    const matchesStatus = statusFilter === 'all' || sample.status === statusFilter;
    const matchesProject = projectFilter === 'all' || sample.project_id === projectFilter;
    return matchesSearch && matchesStatus && matchesProject && (matrixFilter === 'all' || sample.matrix === matrixFilter)
      && (qcFilter === 'all' || (qcFilter === 'qc' ? isQcSampleType(sample.sample_type) : !isQcSampleType(sample.sample_type)));
  }) || [];

  const pageSize = 50;
  const pageCount = Math.max(1, Math.ceil(filteredSamples.length / pageSize));
  const currentPage = Math.min(page, pageCount - 1);
  const visibleSamples = filteredSamples.slice(currentPage * pageSize, (currentPage + 1) * pageSize);
  useEffect(() => setPage(0), [searchQuery, statusFilter, projectFilter, matrixFilter, qcFilter]);

  const projectSamples = (samples ?? []).filter(s => projectFilter === 'all' || s.project_id === projectFilter);
  const matrixOptions = [...new Set((samples ?? []).map(s => s.matrix))].sort();
  const statusOptions = [['all', 'All samples'], ['received', 'Received'], ['in_progress', 'In progress'], ['completed', 'Completed'], ['released', 'Released'], ['cancelled', 'Cancelled']];
  if (error) {
    return (
      <div className="p-8 text-center text-destructive">
        Error loading samples. Please try again.
      </div>
    );
  }

  return (
    <>
      <div className="lab-workspace">
        <WorkspaceHeading title="Samples" description="Track registration, testing and release with project traceability." actions={
          <RegisterSamplesDialog><Button><Plus className="w-4 h-4 mr-2" />Register Samples</Button></RegisterSamplesDialog>
        } />
        <MetricStrip label="Sample status in selected projects" metrics={statusOptions.map(([status, label]) => ({
          label, value: isLoading ? '—' : projectSamples.filter(s => status === 'all' || s.status === status).length,
          active: statusFilter === status, onSelect: () => setStatusFilter(status),
        }))}/>
        <div className="lab-section-card">
          <RegisterHeader title="Sample register" count={isLoading ? undefined : `${filteredSamples.length} samples`}>
            <div className="relative flex-1 min-w-[170px] max-w-xs">
              <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-muted-foreground"/>
              <Input aria-label="Search samples" placeholder="Search sample ID or station" value={searchQuery} onChange={e => setSearchQuery(e.target.value)} className="pl-9"/>
            </div>
            <Select value={projectFilter} onValueChange={setProjectFilter}>
              <SelectTrigger aria-label="Project" className="w-[160px]"><SelectValue placeholder="All projects"/></SelectTrigger>
              <SelectContent><SelectItem value="all">All projects</SelectItem>{projectsError ? <div className="p-2 text-sm text-destructive">Projects unavailable</div> : projects?.map(p => <SelectItem key={p.id} value={p.id}>{p.code} · {p.title}</SelectItem>)}</SelectContent>
            </Select>
            <Select value={matrixFilter} onValueChange={setMatrixFilter}>
              <SelectTrigger aria-label="Matrix" className="w-[140px]"><SelectValue/></SelectTrigger>
              <SelectContent><SelectItem value="all">All matrices</SelectItem>{matrixOptions.map(matrix => <SelectItem value={matrix} key={matrix}>{matrixLabels[matrix] || matrixLabel(matrix)}</SelectItem>)}</SelectContent>
            </Select>
            <Select value={qcFilter} onValueChange={setQcFilter}>
              <SelectTrigger aria-label="QC type" className="w-[132px]"><SelectValue/></SelectTrigger>
              <SelectContent><SelectItem value="all">All QC types</SelectItem><SelectItem value="qc">QC samples</SelectItem><SelectItem value="routine">Routine samples</SelectItem></SelectContent>
            </Select>
            <Select value={statusFilter} onValueChange={setStatusFilter}>
              <SelectTrigger aria-label="Status" className="w-[132px]"><SelectValue/></SelectTrigger>
              <SelectContent>{statusOptions.map(([v,l]) => <SelectItem key={v} value={v}>{v === 'all' ? 'All statuses' : l}</SelectItem>)}</SelectContent>
            </Select>
            <Button variant="ghost" size="sm" onClick={() => { setSearchQuery(''); setStatusFilter('all'); setMatrixFilter('all'); setQcFilter('all'); const next = new URLSearchParams(searchParams); next.delete('project'); next.delete('q'); setSearchParams(next); }}>Clear filters</Button>
          </RegisterHeader>
          {isLoading ? (
            <div className="p-4 space-y-2">
              <Skeleton className="h-10 w-full" />
              <Skeleton className="h-10 w-full" />
              <Skeleton className="h-10 w-full" />
              <Skeleton className="h-10 w-full" />
              <Skeleton className="h-10 w-full" />
            </div>
          ) : (
            <Table className="workspace-register-table">
              <TableHeader>
                <TableRow>
                  <TableHead>Sample ID</TableHead>
                  <TableHead>Project</TableHead>
                  <TableHead>Matrix / station</TableHead>
                  <TableHead>Collection Date</TableHead>
                  <TableHead>Visible results entered</TableHead>
                  <TableHead>Visible results approved</TableHead>
                  <TableHead>Status</TableHead><TableHead className="sr-only">Details</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredSamples.length === 0 ? (
                  <TableRow>
                    <TableCell colSpan={8} className="text-center py-8 text-muted-foreground">
                      {searchQuery || statusFilter !== 'all' || projectFilter !== 'all' || matrixFilter !== 'all' || qcFilter !== 'all'
                        ? 'No samples match your filters.' 
                        : 'No samples found.'}
                    </TableCell>
                  </TableRow>
                ) : (
                  visibleSamples.map((sample) => (
                    <SampleTableRow 
                      key={sample.id} 
                      sample={sample} 
                      allSamples={samples ?? []}
                      statusStyles={statusStyles}
                      statusIcons={statusIcons}
                      matrixLabels={matrixLabels}
                    />
                  ))
                )}
              </TableBody>
            </Table>
          )}
          {!isLoading && filteredSamples.length > 0 && (
            <div className="flex flex-wrap items-center justify-between gap-2 border-t p-3 text-sm">
              <span>Showing {currentPage * pageSize + 1}–{Math.min((currentPage + 1) * pageSize, filteredSamples.length)} of {filteredSamples.length} samples</span>
              <div className="flex items-center gap-2">
                <Button variant="outline" size="sm" disabled={currentPage === 0} onClick={() => setPage(currentPage - 1)}>Previous</Button>
                <span>Page {currentPage + 1} of {pageCount}</span>
                <Button variant="outline" size="sm" disabled={currentPage + 1 >= pageCount} onClick={() => setPage(currentPage + 1)}>Next</Button>
              </div>
            </div>
          )}
        </div>
      </div>
    </>
  );
}

// Extracted row component to handle per-sample progress loading
interface SampleTableRowProps {
  sample: ReturnType<typeof useSamples>['data'] extends (infer T)[] | undefined ? T : never;
  allSamples: readonly Sample[];
  statusStyles: Record<string, string>;
  statusIcons: Record<string, React.ElementType>;
  matrixLabels: Record<string, string>;
}

function SampleTableRow({ sample, allSamples, statusStyles, statusIcons, matrixLabels }: SampleTableRowProps) {
  const { data: results, isLoading: resultsLoading, isError: resultsError } = useResultsBySample(sample.id);
  const StatusIcon = statusIcons[sample.status] || FileEdit;
  
  // Calculate progress
  const totalResults = results?.length || 0;
  const approvedResults = results?.filter(r => r.status === 'approved').length || 0;
  const enteredResults = results?.filter(r => r.entered_value !== null && r.entered_value !== '').length || 0;
  const [detailsOpen, setDetailsOpen] = useState(false);
  const resultProgress = (kind: 'entered' | 'approved') => resultsError ? <span role="alert" className="text-xs text-destructive">Unavailable</span> : resultsLoading || !results ? <Skeleton className="h-3 w-16"/> : totalResults ? <CountProgress value={kind === 'entered' ? enteredResults : approvedResults} total={totalResults} kind={kind}/> : <span className="text-xs text-muted-foreground">No visible tests</span>;

  return (
    <TableRow>
      <TableCell>
        <button type="button" className="workspace-identity text-left" onClick={() => setDetailsOpen(true)}>{sample.sample_id}</button>
        {isQcSampleType(sample.sample_type) && <Badge variant="outline" className="mt-1">QC: {sample.sample_type}</Badge>}
        {sample.status !== 'cancelled' && (sample.sample_type === 'DUP' || sample.sample_type === 'MS') && <QcPairDialog sample={sample} allSamples={allSamples.filter(s=>s.status!=='cancelled')} />}
        {sample.status !== 'cancelled' && isBlankQcSampleType(sample.sample_type) && <BlankQcDialog sample={sample} />}
        {sample.field_id && (
          <span className="text-xs text-muted-foreground block">
            Field: {sample.field_id}
          </span>
        )}
      </TableCell>
      <TableCell>
        <Link 
          to={`/projects/${sample.project?.id}`}
          className="font-mono text-sm text-primary hover:underline"
        >
          {sample.project?.code || 'Unknown'}
        </Link>
      </TableCell>
      <TableCell>
        <span className="font-medium">{matrixLabels[sample.matrix] || matrixLabel(sample.matrix)}</span>
        <span className="workspace-secondary">{sample.location || '—'}{sample.depth ? ` · ${sample.depth}` : ''}</span>
      </TableCell>
      <TableCell className="whitespace-nowrap">{formatLabDate(sample.collection_date)}{sample.collection_time && <span className="workspace-secondary">{sample.collection_time}</span>}</TableCell>
      <TableCell>{sample.status==='cancelled'?'Excluded':resultProgress('entered')}</TableCell>
      <TableCell>{sample.status==='cancelled'?'Excluded':resultProgress('approved')}</TableCell>
      <TableCell>
        <Badge 
          variant="outline" 
          className={cn('status-badge gap-1', statusStyles[sample.status])}
        >
          <StatusIcon className="w-3 h-3" />
          {sample.status[0].toUpperCase() + sample.status.slice(1).replace('_', ' ')}
        </Badge>
      </TableCell>
      <TableCell><Button variant="ghost" size="icon" aria-label={`Details for ${sample.sample_id}`} onClick={() => setDetailsOpen(true)}><ChevronRight className="w-4 h-4"/></Button>
        <Dialog open={detailsOpen} onOpenChange={setDetailsOpen}><DialogContent className="max-h-[90vh] overflow-y-auto">
          <DialogHeader><DialogTitle>{sample.sample_id}</DialogTitle><DialogDescription>{sample.field_id || 'No field ID'} · {sample.status.replace('_', ' ')}</DialogDescription></DialogHeader>
          <dl className="grid grid-cols-2 gap-3 text-sm">
            {Object.entries({Project: sample.project?.code ?? '—', Matrix: matrixLabels[sample.matrix] || matrixLabel(sample.matrix), Station: sample.location || '—', Depth: sample.depth || '—', Collected: formatLabDate(sample.collection_date), 'Sample type': sample.sample_type}).map(([label,value]) => <div key={label}><dt className="text-muted-foreground">{label}</dt><dd>{value}</dd></div>)}
            <div><dt className="text-muted-foreground">Visible results entered</dt><dd>{resultProgress('entered')}</dd></div><div><dt className="text-muted-foreground">Visible results approved</dt><dd>{resultProgress('approved')}</dd></div>
          </dl>
          {sample.status!=='cancelled'&&<CorrectSampleLabels sample={sample}/>}
          <SampleCancellation sample={sample}/>
          <SampleCustody sample={sample}/>
          <div className="flex justify-end gap-2"><Button variant="outline" asChild><Link to={`/projects/${sample.project_id}`}>View project</Link></Button>{sample.status!=='cancelled'&&<Button asChild><Link to={`/results?sample=${sample.id}`}>Open results</Link></Button>}</div>
        </DialogContent></Dialog>
      </TableCell>
    </TableRow>
  );
}
