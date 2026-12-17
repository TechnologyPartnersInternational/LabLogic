import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Database } from '@/integrations/supabase/types';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { projectDateIssue } from '@/lib/projectIntegrity';

type ProjectInsert = Database['public']['Tables']['projects']['Insert'];
type ProjectUpdate = Database['public']['Tables']['projects']['Update'];

export interface Project {
  id: string;
  code: string;
  title: string;
  status: string;
  location: string | null;
  notes: string | null;
  client_id: string;
  sample_collection_date: string | null;
  sample_receipt_date: string | null;
  tat?: string | null;
  analysis_start_date: string | null;
  analysis_end_date: string | null;
  results_issued_date: string | null;
  created_at: string;
  updated_at: string;
  client?: {
    id: string;
    name: string;
    contact_name: string | null;
    email: string | null;
    phone: string | null;
  };
}

export function useProjects() {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['projects', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      const data = await readReportPages((from, to) => supabase.from('projects')
        .select('*, client:clients(id, name, contact_name, email, phone)', { count: 'exact' })
        .eq('organization_id', orgId).order('created_at', { ascending: false })
        .order('id').range(from, to));
      return data as Project[];
    },
  });
}

export function useProject(id: string) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['project', id, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const { data, error } = await supabase
        .from('projects')
        .select(`
          *,
          client:clients(id, name, contact_name, email, phone, address)
        `)
        .eq('organization_id', scope.orgId).eq('id', id)
        .single();

      if (error) throw error;
      return data as Project;
    },
    enabled: !!id && scope.enabled,
  });
}

export function useProjectSamples(projectId: string) {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useQuery({
    queryKey: ['project-samples', projectId, ...scope.key],
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      return readReportPages((from, to) => supabase.from('samples').select('*', { count: 'exact' })
        .eq('organization_id', orgId).eq('project_id', projectId)
        .order('sample_id').order('id').range(from, to));
    },
    enabled: !!projectId && scope.enabled,
  });
}

export function useCreateProject() {
  const scope = useCommercialScope();
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: async (project: Omit<ProjectInsert, 'organization_id' | 'created_by'>) => {
      const { orgId, userId } = await requireCommercialIdentity(scope);
      const issue = projectDateIssue(project);
      if (issue) throw new Error(issue.message);
      
      const { data, error } = await supabase
        .from('projects')
        .insert({ ...project, organization_id: orgId, created_by: userId })
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['projects'] });
    },
  });
}

export function useUpdateProject() {
  const scope = useCommercialScope();
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: async ({ id, ...updates }: { id: string } & ProjectUpdate) => {
      const { orgId } = await requireCommercialIdentity(scope);
      delete updates.organization_id;
      delete updates.created_by;
      delete updates.created_at;
      const issue = projectDateIssue(updates);
      if (issue) throw new Error(issue.message);
      const { data, error } = await supabase
        .from('projects')
        .update(updates)
        .eq('organization_id', orgId).eq('id', id)
        .select()
        .single();
      
      if (error) throw error;
      return data;
    },
    onSuccess: (_, variables) => {
      queryClient.invalidateQueries({ queryKey: ['projects'] });
      queryClient.invalidateQueries({ queryKey: ['project', variables.id] });
    },
  });
}

export function useDeleteProject() {
  const scope = useCommercialScope();
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: async (id: string) => {
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase.from('projects').delete()
        .eq('organization_id', orgId).eq('id', id).select('id');
      if (error?.code === '23503') throw new Error('This project has associated records and cannot be deleted.');
      if (error) throw error;
      if (data?.length !== 1) throw new Error('Project was not deleted. Check access and current status.');
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['projects'] });
    },
  });
}
