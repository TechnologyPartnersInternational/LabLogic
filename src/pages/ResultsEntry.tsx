import { AnalyticalAmendmentWork } from '@/components/results/AnalyticalAmendmentWork';
import {DraftHandoverButton} from '@/components/results/DraftHandoverButton';
import { WorkspaceHeading } from '@/components/workspace/Workspace';
import React, { useState, useMemo, useEffect, useLayoutEffect } from 'react';
import { useLocation, useNavigate, useSearchParams, useParams } from 'react-router-dom';

import { ResultsEntryGrid } from '@/components/results/ResultsEntryGrid';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { useEntryExitGuard } from '@/hooks/useEntryExitGuard';
import type { EntryActivity } from '@/lib/entryExitGuard';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { ShieldAlert } from 'lucide-react';
import { useProjects } from '@/hooks/useProjects';
import { useSample } from '@/hooks/useSamples';
import { StartAnalysisButton } from '@/components/results/StartAnalysisButton';
import { WorkOrderDialog } from '@/components/results/WorkOrderDialog';
import { SubmitForReviewButton } from '@/components/results/SubmitForReviewButton';
import { BulkUploadDialog } from '@/components/results/BulkUploadDialog';
import { ProjectProgressSummary } from '@/components/results/SampleProgressIndicator';
import { useProjectSamplesProgress } from '@/hooks/useSampleProgress';
import { useResultsByProject } from '@/hooks/useResults';
import { useAuth } from '@/hooks/useAuth';
import { canAccessDepartment, matchesDepartment } from '@/lib/accessPolicy';
import { orderedEntryGroups } from '@/lib/entryGroups';
import { Link } from 'react-router-dom';
import { useDepartments, slugToLabSection, type Department } from '@/hooks/useDepartments';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { 
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  FlaskConical, Beaker, Activity, Microscope, Package, Gauge, Pill,
  Wheat, Eye, Fuel, Droplets, Droplet, Flame, Mountain, Settings, Leaf,
} from 'lucide-react';

const iconMap: Record<string, React.ElementType> = {
  beaker: Beaker, 'flask-conical': FlaskConical, activity: Activity,
  microscope: Microscope, package: Package, gauge: Gauge, pill: Pill,
  wheat: Wheat, eye: Eye, fuel: Fuel, droplets: Droplets, droplet: Droplet,
  flame: Flame, mountain: Mountain, settings: Settings, leaf: Leaf,
};

export default function ResultsEntry() {
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  if(!scope.enabled)return <p role="status" className="p-8 text-muted-foreground">Laboratory entry session unavailable.</p>;
  return <ResultsEntrySession key={JSON.stringify(scope.key)}/>;
}

function ResultsEntrySession() {
  const { departmentSlug } = useParams<{ departmentSlug: string }>();
  const location = useLocation();
  const navigate = useNavigate();
  const [searchParams] = useSearchParams();
  const { user, profile, isAdmin, isLabSupervisor, isQaOfficer, roles } = useAuth();
  
  const sampleIdFromUrl = searchParams.get('sample');
  const projectIdFromUrl = searchParams.get('project');
  const { data: sampleFromUrl } = useSample(sampleIdFromUrl || '');
  const { data: departments, isLoading: deptsLoading } = useDepartments();
  
  // Determine which departments user can access
  const userDepartments = useMemo(() => {
    if (!departments) return [];
    return departments.filter(d => canAccessDepartment(d.id, { isAdmin, isLabSupervisor, isQaOfficer }, roles));
  }, [isAdmin, isLabSupervisor, isQaOfficer, roles, departments]);

  // Active department from URL
  const activeDepartment = useMemo<Department | null>(() => {
    if (!userDepartments.length) return null;
    if (departmentSlug) {
      const found = userDepartments.find(d => d.slug === departmentSlug);
      return found ?? null;
    }
    return userDepartments[0];
  }, [departmentSlug, userDepartments]);

  const [activeGroup, setActiveGroup] = useState<Record<string, string>>({});
  const [selectedProjectId, setSelectedProjectId] = useState<string>('');
  const [entryActivity,setEntryActivity]=useState<EntryActivity>({dirty:false,saving:false});
  const {requestChange,dialog}=useEntryExitGuard(entryActivity);
  const entryBusy=entryActivity.dirty||entryActivity.saving;
  const handleProjectChange=(project:string)=>{
    if(project!==selectedProjectId)requestChange(()=>setSelectedProjectId(project));
  };

  // Auto-select project from URL
  useEffect(() => {
    if (sampleFromUrl?.project_id && !selectedProjectId) {
      setSelectedProjectId(sampleFromUrl.project_id);
    }
  }, [sampleFromUrl?.project_id, selectedProjectId]);
  
  // Redirect to correct URL
  useEffect(() => {
    if (activeDepartment && userDepartments.length > 0) {
      const expectedPath = `/results/${activeDepartment.slug}`;
      if (location.pathname !== expectedPath) {
        navigate(`${expectedPath}${location.search}`, { replace: true });
      }
    }
  }, [activeDepartment, userDepartments, location.pathname, location.search, navigate]);
  
  const { data: projects, isLoading: projectsLoading, isError: projectsError } = useProjects();
  useEffect(() => {
    if (!sampleIdFromUrl && projectIdFromUrl && !selectedProjectId && !projectsError && projects?.some(p => p.id === projectIdFromUrl)) {
      setSelectedProjectId(projectIdFromUrl);
    }
  }, [sampleIdFromUrl, projectIdFromUrl, selectedProjectId, projects, projectsError]);
  const progressQuery = useProjectSamplesProgress(selectedProjectId);
  const samplesProgress = progressQuery.isError ? undefined : progressQuery.data;
  const { data: allResults } = useResultsByProject(selectedProjectId);

  // Dynamically extract analyte groups from actual results for this department
  const dynamicGroups = useMemo(() => {
    if (!allResults || !activeDepartment) return [];
    
    const groups = new Set<string>();
    allResults.forEach(result => {
      const config = result.parameter_config?.parameter;
      if (!config) return;
      
      const isDeptMatch = matchesDepartment(config, activeDepartment.id, slugToLabSection(activeDepartment.slug));
      
      if (isDeptMatch) {
        groups.add(config.analyte_group || 'Other');
      }
    });
    
    return orderedEntryGroups(Array.from(groups), activeDepartment.analyte_groups);
  }, [allResults, activeDepartment]);

  // Fallback to template groups if no dynamic groups, but use generic matching
  const currentGroups = dynamicGroups.length > 0 ? dynamicGroups : (activeDepartment?.analyte_groups || []);
  const departmentKey=activeDepartment?.id;
  const rememberedGroup=departmentKey?activeGroup[departmentKey]:undefined;
  // A catalogue refetch must not unmount dirty entry state by silently
  // selecting a different analyte group.
  const currentGroupKey=rememberedGroup&&(entryBusy||currentGroups.some(g=>g.key===rememberedGroup))
    ?rememberedGroup:currentGroups[0]?.key||'';
  useLayoutEffect(()=>{
    if(departmentKey&&currentGroupKey&&rememberedGroup!==currentGroupKey)
      setActiveGroup(prev=>({...prev,[departmentKey]:currentGroupKey}));
  },[departmentKey,currentGroupKey,rememberedGroup]);
  const groupUnavailable=!!currentGroupKey&&!currentGroups.some(g=>g.key===currentGroupKey);
  const displayGroups=groupUnavailable?[...currentGroups,{key:currentGroupKey,label:'Selected group (unavailable)'}]:currentGroups;
  const handleGroupChange=(group:string)=>{
    if(departmentKey&&group!==currentGroupKey&&currentGroups.some(g=>g.key===group))
      requestChange(()=>setActiveGroup(prev=>({...prev,[departmentKey]:group})));
  };

  if (deptsLoading) {
    return <div className="flex items-center justify-center p-8"><p className="text-muted-foreground">Loading...</p></div>;
  }

  if (userDepartments.length === 0) {
    return (
      <Alert variant="destructive">
        <ShieldAlert className="h-4 w-4" />
        <AlertTitle>Access Restricted</AlertTitle>
        <AlertDescription>
          You do not have permission to access any laboratory departments. 
          Please contact your administrator to be assigned to a department. <Link to="/" className="underline">Return to dashboard</Link>.
        </AlertDescription>
      </Alert>
    );
  }

  if (!activeDepartment) {
    return <Alert variant="destructive"><ShieldAlert className="h-4 w-4" /><AlertTitle>Department access restricted</AlertTitle><AlertDescription>This department is unavailable or not assigned to you. <Link to="/results" className="underline">Open your assigned departments</Link>.</AlertDescription></Alert>;
  }

  const DeptIcon = iconMap[activeDepartment.icon] || FlaskConical;
  const labSection = slugToLabSection(activeDepartment.slug);

  return (
    <div className="lab-workspace">
      <WorkspaceHeading title="Results Entry" description="Enter analytical data by project, department and parameter group." />
      {dialog}
      {/* Project Selector and Actions */}
      <div className="lab-section-card workspace-context">
        <div className="flex flex-col gap-1 min-w-0 w-full sm:w-auto">
          <label className="text-sm font-medium text-muted-foreground">Project</label>
          <Select value={selectedProjectId} onValueChange={handleProjectChange}>
            <SelectTrigger aria-label="Project" className="w-full sm:w-[min(400px,55vw)]">
              <SelectValue placeholder="Select a project to enter results" />
            </SelectTrigger>
            <SelectContent>
              {!projects || projects.length === 0 ? (
                <div className="py-6 text-center text-sm text-muted-foreground">
                  No projects yet. Create a project first.
                </div>
              ) : (
                projects.map((project) => (
                  <SelectItem key={project.id} value={project.id}>
                    {project.code} - {project.title}
                  </SelectItem>
                ))
              )}
            </SelectContent>
          </Select>
        </div>
        
        <div className="flex items-center gap-2 flex-wrap">
          {entryBusy?<p role="status" className="text-sm text-muted-foreground">Save or discard pending entry changes before starting analysis, bulk upload or submission.</p>:<>
          <BulkUploadDialog
            projectId={selectedProjectId}
            projectCode={projects?.find(p => p.id === selectedProjectId)?.code}
            labSection={labSection}
            labLabel={activeDepartment.name}
            departmentId={activeDepartment.id}
            analyteGroups={currentGroups.map(g => g.key)}
          />
          {(isAdmin || isLabSupervisor) && <StartAnalysisButton
            projectId={selectedProjectId}
            labSection={labSection}
            departmentId={activeDepartment.id}
            labLabel={activeDepartment.name}
          />}
          {(isAdmin || isLabSupervisor) && <DraftHandoverButton projectId={selectedProjectId} departmentId={activeDepartment.id} labSection={labSection}/>}
          <SubmitForReviewButton
            projectId={selectedProjectId}
            labSection={labSection}
            departmentId={activeDepartment.id}
            labLabel={activeDepartment.name}
          />
          </>}
          <WorkOrderDialog 
            projectId={selectedProjectId} 
            labSection={labSection}
            departmentId={activeDepartment.id}
            labLabel={activeDepartment.name}
          />
        </div>
      </div>

      <div className="lab-section-card">
        <div className="flex items-center gap-2 px-4 py-3 border-b">
          <DeptIcon className="w-4 h-4 text-primary" /><h3 className="font-semibold">{activeDepartment.name}</h3>
        </div>
        {groupUnavailable&&<p role="alert" className="text-sm text-destructive">The selected analyte group is no longer available. Review or discard any unsaved edits before selecting a different group.</p>}
        <Tabs value={currentGroupKey} onValueChange={handleGroupChange}>
          {displayGroups.length>1&&<TabsList className="workspace-tabs flex w-full">
            {displayGroups.map(group=><TabsTrigger key={group.key} value={group.key}>{group.label}</TabsTrigger>)}
          </TabsList>}
          <TabsContent value={currentGroupKey} className="mt-0">
            <ResultsEntryGrid
              key={JSON.stringify([selectedProjectId,activeDepartment.id,currentGroupKey])}
              labSection={labSection}
              departmentId={activeDepartment.id}
              analyteGroups={currentGroupKey?[currentGroupKey]:[]}
              projectId={selectedProjectId}
              onActivityChange={setEntryActivity}
            />
          </TabsContent>
        </Tabs>
      </div>
      {!entryBusy&&user?.id&&profile?.organization_id&&projects?.some(p=>p.id===selectedProjectId&&p.status==='completed')&&
        roles.some(r=>['wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst'].includes(r.role))&&
        <AnalyticalAmendmentWork key={JSON.stringify([user.id,profile.organization_id,selectedProjectId,activeDepartment.id])}
          actor={user.id} lab={profile.organization_id} projectId={selectedProjectId} departmentId={activeDepartment.id}/>}
      {selectedProjectId && <details className="lab-section-card">
        <summary className="cursor-pointer px-4 py-3 text-sm font-semibold">Sample status and visible approval progress</summary>
        {progressQuery.isError ? <p role="alert" className="p-4 text-destructive">Progress unavailable. <button type="button" className="underline" onClick={() => void progressQuery.refetch()}>Retry</button></p>
          : !samplesProgress ? <p role="status" className="p-4 text-muted-foreground">Loading progress…</p>
          : !samplesProgress.length ? <p className="p-4 text-muted-foreground">No visible samples.</p>
          : <ProjectProgressSummary samplesProgress={samplesProgress} />}
      </details>}
    </div>
  );
}
