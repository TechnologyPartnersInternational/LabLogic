import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import type { Database } from '@/integrations/supabase/types';
import type { DepartmentTemplate } from '@/data/labTemplates';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { decodeDepartmentGroups, departmentAdminIdentity } from '@/lib/departmentIntegrity';

export interface Department {
  id: string;
  name: string;
  slug: string;
  icon: string;
  analyte_groups: Array<{ key: string; label: string }>;
  sort_order: number;
  is_active: boolean;
  created_at: string;
  created_by: string | null;
}

type DepartmentRow = Database['public']['Tables']['departments']['Row'];
type DepartmentFields = Pick<Department, 'name' | 'slug' | 'icon' | 'analyte_groups' | 'sort_order'>;
type DepartmentChanges = Partial<DepartmentFields & Pick<Department, 'is_active'>>;

function fromRow(row: DepartmentRow, orgId: string): Department {
  if (row.organization_id !== orgId) throw new Error('Department laboratory mismatch');
  return { ...row, analyte_groups: decodeDepartmentGroups(row.analyte_groups) };
}

function useDepartmentScope() {
  const { user, profile, roles, loading, isAdmin } = useAuth();
  return { ...analyticalReadScope(user?.id, profile, roles, loading), userId: user?.id, isAdmin };
}

async function requireAdmin(scope: ReturnType<typeof useDepartmentScope>) {
  const identity = departmentAdminIdentity(scope);
  const { data, error } = await supabase.auth.getUser();
  if (error || data.user?.id !== identity.userId) throw new Error('Laboratory session changed');
  return identity;
}

function useDepartmentList(includeInactive: boolean) {
  const scope = useDepartmentScope();
  return useQuery({
    queryKey: [includeInactive ? 'departments-all' : 'departments', ...scope.key],
    enabled: scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      const rows = await readReportPages((from, to) => {
        let query = supabase.from('departments').select('*', { count: 'exact' }).eq('organization_id', orgId);
        if (!includeInactive) query = query.eq('is_active', true);
        return query.order('sort_order').order('id').range(from, to);
      });
      return rows.map(row => fromRow(row, orgId));
    },
  });
}

export function useDepartments() { return useDepartmentList(false); }
export function useAllDepartments() { return useDepartmentList(true); }

function useInvalidateDepartments() {
  const qc = useQueryClient();
  return () => {
    void qc.invalidateQueries({ queryKey: ['departments'] });
    void qc.invalidateQueries({ queryKey: ['departments-all'] });
  };
}

export function useCreateDepartment() {
  const scope = useDepartmentScope();
  const invalidate = useInvalidateDepartments();
  return useMutation({
    mutationFn: async (dept: DepartmentFields) => {
      const { orgId, userId } = await requireAdmin(scope);
      const { data, error } = await supabase.from('departments').insert({
        name: dept.name, slug: dept.slug, icon: dept.icon, sort_order: dept.sort_order,
        analyte_groups: decodeDepartmentGroups(dept.analyte_groups),
        organization_id: orgId, created_by: userId,
      }).select().single();
      if (error || !data) throw error ?? new Error('Department creation failed');
      return fromRow(data, orgId);
    },
    onSuccess: invalidate,
  });
}

export function useUpdateDepartment() {
  const scope = useDepartmentScope();
  const invalidate = useInvalidateDepartments();
  return useMutation({
    mutationFn: async ({ id, ...updates }: DepartmentChanges & { id: string }) => {
      const { orgId } = await requireAdmin(scope);
      // Only editable configuration fields can be sent; never change identity or laboratory.
      const { name, slug, icon, sort_order, is_active, analyte_groups } = updates;
      const { data, error } = await supabase.from('departments').update({
        name, slug, icon, sort_order, is_active,
        analyte_groups: analyte_groups === undefined ? undefined : decodeDepartmentGroups(analyte_groups),
      }).eq('id', id).eq('organization_id', orgId).select().single();
      if (error || !data) throw error ?? new Error('Department update failed');
      return fromRow(data, orgId);
    },
    onSuccess: invalidate,
  });
}

// The previous hard-delete path could detach historical analytical and staff
// assignments through foreign-key actions. Preserve the API shape, fail closed.
export function useDeleteDepartment() {
  return useMutation({
    mutationFn: async (_id: string): Promise<never> => {
      throw new Error('Hard deletion is disabled; deactivate the department instead');
    },
  });
}

export function useApplyTemplate() {
  const scope = useDepartmentScope();
  const invalidate = useInvalidateDepartments();
  return useMutation({
    mutationFn: async (departments: DepartmentTemplate[]) => {
      const { orgId, userId } = await requireAdmin(scope);
      if (!departments.length) return;
      const { data: existing, error: orderError } = await supabase.from('departments')
        .select('sort_order').eq('organization_id', orgId).order('sort_order', { ascending: false }).limit(1);
      if (orderError || !existing) throw orderError ?? new Error('Department sort order unavailable');
      const startOrder = (existing[0]?.sort_order ?? 0) + 1;
      const rows = departments.map((dept, i) => ({
        name: dept.name, slug: dept.slug, icon: dept.icon,
        analyte_groups: decodeDepartmentGroups(dept.analyteGroups),
        sort_order: startOrder + i, organization_id: orgId, created_by: userId,
      }));
      const { error } = await supabase.from('departments').insert(rows);
      if (error) throw error;
    },
    onSuccess: invalidate,
  });
}

// Never clear all department assignments or delete a laboratory's catalogue
// in sequential browser requests. Additive template application remains available.
export function useReplaceWithTemplate() {
  return useMutation({
    mutationFn: async (_departments: DepartmentTemplate[]): Promise<never> => {
      throw new Error('Destructive template replacement is disabled; use additive templates or deactivate departments');
    },
  });
}

// Map department slug to the legacy lab_section value for backward compatibility
export function slugToLabSection(slug: string): string {
  return slug.replace(/-/g, '_');
}
