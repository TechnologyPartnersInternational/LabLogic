import { providerErrorMessage } from '@/lib/errorMessage';
import { WorkspaceHeading, MetricStrip, RegisterHeader } from '@/components/workspace/Workspace';
import { useState } from 'react';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { readReportPages } from '@/lib/reportIntegrity';
import { legacyLabSection, isLastAdminRole, availableRoleDepartments, canAssignStaffRole, isAvailableStaffAssignment } from '@/lib/staffRoleAssignments';
import { useDepartments } from '@/hooks/useDepartments';

import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Label } from '@/components/ui/label';
import { Input } from '@/components/ui/input';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { 
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { 
  Table, 
  TableBody, 
  TableCell, 
  TableHead, 
  TableHeader, 
  TableRow 
} from '@/components/ui/table';
import { 
  Users, 
  UserPlus, 
  Shield, 
  Beaker, 
  Microscope,
  FlaskConical,
  CheckCircle,
  Trash2,
  Loader2,
  Mail,
  Activity,
  Clock,
  Send
} from 'lucide-react';
import { toast } from 'sonner';
import { format } from 'date-fns';
import type { Database } from '@/integrations/supabase/types';
import { LabSettingsCard } from '@/components/admin/LabSettingsCard';
import { ComplianceDocumentsCard } from '@/components/admin/ComplianceDocumentsCard';

type LabRole = Database['public']['Enums']['lab_role'];

// Simplified role types for the new department-based model
type SimpleRole = 'analyst' | 'lab_supervisor' | 'qa_officer' | 'admin';

interface UserWithRoles {
  id: string;
  email: string;
  full_name: string | null;
  created_at: string;
  deactivated_at?: string | null;
  roles: Array<{
    id: string;
    role: LabRole;
    lab_section: string | null;
    department_id: string | null;
  }>;
}

interface PendingInvitation {
  id: string;
  email: string;
  roles: Array<{ role: string; lab_section?: string; department_id?: string }>;
  expires_at: string;
  created_at: string;
}

const roleLabels: Record<string, string> = {
  wet_chemistry_analyst: 'Analyst',
  instrumentation_analyst: 'Analyst',
  microbiology_analyst: 'Analyst',
  analyst: 'Analyst',
  lab_supervisor: 'Lab Supervisor',
  qa_officer: 'QA Officer',
  admin: 'Administrator',
};

const simpleRoleOptions: { value: SimpleRole; label: string }[] = [
  { value: 'analyst', label: 'Analyst' },
  { value: 'lab_supervisor', label: 'Lab Supervisor' },
  { value: 'qa_officer', label: 'QA Officer' },
  { value: 'admin', label: 'Administrator' },
];

// Roles that require department assignment
const rolesRequiringDepartment: SimpleRole[] = ['analyst', 'lab_supervisor'];

export default function UserManagement() {
  const { isAdmin, refreshProfile } = useAuth();
  const scope = useCommercialScope();
  const queryClient = useQueryClient();
  const { data: departments } = useDepartments();
  const [staffSearch, setStaffSearch] = useState('');
  const [staffFilter, setStaffFilter] = useState('all');
  const [showAddRoleDialog, setShowAddRoleDialog] = useState(false);
  const [deactivationTargetId, setDeactivationTargetId] = useState<string | null>(null);
  const [deactivationReason, setDeactivationReason] = useState('');
  const [showInviteDialog, setShowInviteDialog] = useState(false);
  const [inviteIdentity, setInviteIdentity] = useState<{ userId: string; orgId: string } | null>(null);
  const [selectedUserId, setSelectedUserId] = useState<string | null>(null);
  const [selectedRole, setSelectedRole] = useState<SimpleRole | ''>('');
  const [selectedDepartmentId, setSelectedDepartmentId] = useState('');
  const [inviteEmail, setInviteEmail] = useState('');
  const [inviteRoles, setInviteRoles] = useState<Array<{ role: SimpleRole; department_id?: string }>>([]);
  const [tempRole, setTempRole] = useState<SimpleRole | ''>('');
  const [tempDepartmentId, setTempDepartmentId] = useState('');
  const inviteScopeCurrent = !!inviteIdentity && scope.enabled && isAdmin &&
    inviteIdentity.userId === scope.userId && inviteIdentity.orgId === scope.orgId;
  const openInvitationDialog = () => {
    if (!isAdmin || !scope.enabled || !scope.orgId || !scope.userId) return;
    setInviteIdentity({ userId: scope.userId, orgId: scope.orgId });
    setInviteEmail(''); setInviteRoles([]); setTempRole(''); setTempDepartmentId('');
    setShowInviteDialog(true);
  };

  const { data: users, isLoading, isFetching: usersFetching, isError: usersError } = useQuery({
    queryKey: ['users-with-roles', ...scope.key],
    enabled: isAdmin && scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      const [profiles, allRoles] = await Promise.all([
        readReportPages((from, to) => supabase.from('profiles')
          .select('id, email, full_name, created_at, deactivated_at', { count: 'exact' })
          .eq('organization_id', orgId).order('created_at', { ascending: false }).order('id').range(from, to)),
        readReportPages((from, to) => supabase.from('user_roles')
          .select('id, user_id, role, lab_section, department_id', { count: 'exact' })
          .eq('organization_id', orgId).order('id').range(from, to)),
      ]);

      const usersWithRoles: UserWithRoles[] = profiles.map(profile => ({
        ...profile,
        roles: allRoles
          .filter(r => r.user_id === profile.id)
          .map(r => ({ id: r.id, role: r.role, lab_section: r.lab_section, department_id: r.department_id })),
      }));

      return usersWithRoles;
    },
  });

  const selectedUser = !usersError ? users?.find(u => u.id === selectedUserId && !u.deactivated_at) : undefined;
  const canDeactivateStaff = (target: UserWithRoles) => isAdmin && !usersError &&
    !!scope.userId && target.id !== scope.userId && !target.deactivated_at &&
    (!target.roles.some(role => role.role === 'admin') ||
      !!users?.some(other => other.id !== target.id && !other.deactivated_at && other.roles.some(role => role.role === 'admin')));
  const deactivationTarget = users?.find(u => u.id === deactivationTargetId);
  const assignmentOptions = selectedUser ? simpleRoleOptions.filter(opt => canAssignStaffRole(selectedUser.roles, opt.value, departments ?? [])) : [];
  const assignmentDepartments = selectedUser && selectedRole ? availableRoleDepartments(selectedUser.roles, selectedRole, departments ?? []) : [];
  const assignmentReady = !!selectedUser && !!selectedRole && !usersFetching && isAvailableStaffAssignment(selectedUser.roles, selectedRole, selectedDepartmentId || null, departments ?? []);

  const { data: pendingInvitations, isLoading: invitationsLoading, isError: invitationsError } = useQuery({
    queryKey: ['pending-invitations', ...scope.key],
    enabled: isAdmin && scope.enabled,
    queryFn: async () => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      const now = new Date().toISOString();
      const data = await readReportPages((from, to) => supabase.from('pending_invitations')
        .select('id, email, roles, expires_at, created_at', { count: 'exact' })
        .eq('organization_id', orgId).is('accepted_at', null).gt('expires_at', now)
        .order('created_at', { ascending: false }).order('id').range(from, to));
      return data as PendingInvitation[];
    },
  });

  // Map simple role + department to the legacy lab_role enum value
  const mapToLabRole = (role: SimpleRole, departmentSlug?: string): LabRole => {
    if (role === 'analyst' && departmentSlug) {
      // Map to legacy analyst roles based on department slug for backward compat
      const slugToAnalystRole: Record<string, LabRole> = {
        'wet-chemistry': 'wet_chemistry_analyst',
        'instrumentation': 'instrumentation_analyst',
        'microbiology': 'microbiology_analyst',
      };
      return slugToAnalystRole[departmentSlug] || 'wet_chemistry_analyst';
    }
    return role as LabRole;
  };

  const getDepartmentName = (departmentId: string | null | undefined): string | null => {
    if (!departmentId || !departments) return null;
    const dept = departments.find(d => d.id === departmentId);
    return dept?.name || null;
  };

  const getDepartmentSlug = (departmentId: string): string | undefined => {
    if (!departments) return undefined;
    return departments.find(d => d.id === departmentId)?.slug;
  };

  const requiresDepartment = (role: SimpleRole) => rolesRequiringDepartment.includes(role);

  const addRoleMutation = useMutation({
    mutationFn: async ({ 
      userId, 
      role, 
      departmentId 
    }: { 
      userId: string; 
      role: LabRole; 
      departmentId: string | null;
    }) => {
      if (!isAdmin) throw new Error('Administrator access required');
      const { orgId, userId: actorId } = await requireCommercialIdentity(scope);
      // Only standard departments have a valid legacy enum; custom departments use their UUID.
      const dept = departments?.find(d => d.id === departmentId);
      if (departmentId && (!dept || !dept.is_active)) throw new Error('Select an active department.');
      const labSection = legacyLabSection(dept?.slug);
      
      const { error } = await supabase
        .from('user_roles')
        .insert({
          user_id: userId,
          role: role,
          department_id: departmentId,
          lab_section: labSection,
          organization_id: orgId,
          assigned_by: actorId,
        });

      if (error) throw error;
    },
    onSuccess: (_, variables) => {
      queryClient.invalidateQueries({ queryKey: ['users-with-roles'] });
      if (variables.userId === scope.userId) void refreshProfile();
      toast.success('Role assigned successfully');
      setShowAddRoleDialog(false);
      setSelectedRole('');
      setSelectedDepartmentId('');
    },
    onError: (error) => {
      toast.error(providerErrorMessage(error, 'Role could not be assigned. Check the current user and department assignments.'));
    },
  });

  const removeRoleMutation = useMutation({
    mutationFn: async ({ roleId, targetUserId }: { roleId: string; targetUserId: string }) => {
      if (!isAdmin) throw new Error('Administrator access required');
      const { orgId } = await requireCommercialIdentity(scope);
      if (isLastAdminRole(users ?? [], roleId)) throw new Error('The laboratory must retain an administrator.');
      const { data, error } = await supabase.from('user_roles').delete()
        .eq('organization_id', orgId).eq('user_id', targetUserId).eq('id', roleId).select('id');
      if (error) throw error;
      if (data?.length !== 1) throw new Error('Role was not removed. Check your access and current assignments.');
    },
    onSuccess: (_, variables) => {
      queryClient.invalidateQueries({ queryKey: ['users-with-roles'] });
      if (variables.targetUserId === scope.userId) void refreshProfile();
      toast.success('Role removed');
    },
    onError: (error) => {
      toast.error(providerErrorMessage(error, 'Role could not be removed. The laboratory must retain an administrator; refresh assignments and retry.'));
    },
  });

  const deactivateStaffMutation = useMutation({
    mutationFn: async ({ staffId, reason }: { staffId: string; reason: string }) => {
      const target = users?.find(u => u.id === staffId);
      if (!target || !canDeactivateStaff(target) || usersFetching) throw new Error('Refresh current staff assignments.');
      const { orgId, userId: actorId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase.rpc('deactivate_laboratory_staff', {
        _expected_actor: actorId, _expected_lab: orgId, _staff_id: staffId, _reason: reason.trim(),
      });
      if (error) throw error;
      if (typeof data !== 'string' || !Number.isFinite(Date.parse(data))) throw new Error('Deactivation could not be confirmed.');
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['users-with-roles'] });
      queryClient.invalidateQueries({ queryKey: ['audit-history'] });
      toast.success('Staff access deactivated. Historical entries and approvals are retained.');
      setDeactivationTargetId(null);
      setDeactivationReason('');
    },
    onError: (error) => {
      queryClient.invalidateQueries({ queryKey: ['users-with-roles'] });
      toast.error(providerErrorMessage(error, 'Staff deactivation could not be confirmed. Refresh the staff register before retrying.'));
    },
  });

  const sendInvitationMutation = useMutation({
    mutationFn: async ({ email, roles, expectedIdentity }: { email: string; roles: Array<{ role: string; lab_section?: string; department_id?: string }>; expectedIdentity: { userId: string; orgId: string } }) => {
      if (!isAdmin) throw new Error('Administrator access required');
      const { userId, orgId } = await requireCommercialIdentity(scope);
      if (expectedIdentity.userId !== userId || expectedIdentity.orgId !== orgId)
        throw new Error('Laboratory session changed. Reopen the invitation form.');
      const { data, error } = await supabase.functions.invoke('send-invitation', {
        body: { email, roles, expected_actor: expectedIdentity.userId, expected_lab: expectedIdentity.orgId },
      });

      if (error) throw error;
      if (data?.success !== true || typeof data.invitation_id !== 'string' || !data.invitation_id || data.error)
        throw new Error('Invitation delivery was not confirmed.');
      return data;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['pending-invitations'] });
      toast.success('Invitation submitted for email delivery');
      setShowInviteDialog(false);
      setInviteEmail('');
      setInviteRoles([]);
    },
    onError: (error) => {
      toast.error(providerErrorMessage(error, 'Invitation could not be sent. Check the address and role selections, then refresh the invitation list before retrying.'));
    },
  });

  const cancelInvitationMutation = useMutation({
    mutationFn: async (invitationId: string) => {
      if (!isAdmin) throw new Error('Administrator access required');
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase.from('pending_invitations').delete()
        .eq('organization_id', orgId).eq('id', invitationId).is('accepted_at', null).select('id');
      if (error) throw error;
      if (data?.length !== 1) throw new Error('Invitation was not cancelled. It may already have been accepted.');
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['pending-invitations'] });
      toast.success('Invitation cancelled');
    },
    onError: (error) => {
      toast.error(providerErrorMessage(error, 'Invitation could not be cancelled. Refresh the list to check whether it has already been accepted.'));
    },
  });

  const handleAddRole = () => {
    if (!selectedUser || !selectedRole || !assignmentReady || addRoleMutation.isPending || removeRoleMutation.isPending || deactivateStaffMutation.isPending) return;
    const departmentId = requiresDepartment(selectedRole) ? selectedDepartmentId : null;
    const deptSlug = departmentId ? getDepartmentSlug(departmentId) : undefined;
    const labRole = mapToLabRole(selectedRole, deptSlug);

    addRoleMutation.mutate({
      userId: selectedUser.id,
      role: labRole,
      departmentId,
    });
  };

  const handleAddRoleToInvite = () => {
    if (!tempRole) return;

    if (requiresDepartment(tempRole) && !tempDepartmentId) {
      toast.error('Please select a department for this role');
      return;
    }

    // Check for duplicate
    const isDuplicate = inviteRoles.some(
      r => r.role === tempRole && r.department_id === (tempDepartmentId || undefined)
    );
    
    if (isDuplicate) {
      toast.error('This role has already been added');
      return;
    }

    const newRole: { role: SimpleRole; department_id?: string } = { role: tempRole };
    if (requiresDepartment(tempRole) && tempDepartmentId) {
      newRole.department_id = tempDepartmentId;
    }

    setInviteRoles([...inviteRoles, newRole]);
    setTempRole('');
    setTempDepartmentId('');
  };

  const handleRemoveRoleFromInvite = (index: number) => {
    setInviteRoles(inviteRoles.filter((_, i) => i !== index));
  };

  const handleSendInvitation = () => {
    if (!inviteScopeCurrent || !inviteIdentity) {
      toast.error('Laboratory session changed. Reopen the invitation form.');
      return;
    }
    if (!inviteEmail) {
      toast.error('Email is required');
      return;
    }
    if (inviteRoles.length === 0) {
      toast.error('At least one role is required');
      return;
    }

    if (inviteRoles.some(r => requiresDepartment(r.role) && !departments?.some(d => d.id === r.department_id && d.is_active))) {
      toast.error('A selected department is unavailable. Refresh and update the invitation roles.');
      return;
    }

    // Map to the format the edge function expects
    const mappedRoles = inviteRoles.map(r => {
      const deptSlug = r.department_id ? getDepartmentSlug(r.department_id) : undefined;
      const labRole = mapToLabRole(r.role, deptSlug);
      const dept = departments?.find(d => d.id === r.department_id);
      const labSection = legacyLabSection(dept?.slug) ?? undefined;
      return {
        role: labRole,
        lab_section: labSection,
        department_id: r.department_id,
      };
    });

    sendInvitationMutation.mutate({
      email: inviteEmail,
      roles: mappedRoles,
      expectedIdentity: { ...inviteIdentity },
    });
  };

  // Helper to display a role badge label
  const getRoleBadgeLabel = (role: LabRole, departmentId: string | null | undefined): string => {
    const baseLabel = roleLabels[role] || role;
    const deptName = getDepartmentName(departmentId);
    if (deptName) return `${baseLabel} (${deptName})`;
    return baseLabel;
  };

  const getInviteRoleBadgeLabel = (role: SimpleRole, departmentId?: string): string => {
    const baseLabel = simpleRoleOptions.find(o => o.value === role)?.label || role;
    const deptName = getDepartmentName(departmentId || null);
    if (deptName) return `${baseLabel} (${deptName})`;
    return baseLabel;
  };

  if (isLoading) {
    return (
      <div className="flex items-center justify-center h-64">
        <Loader2 className="w-8 h-8 animate-spin text-primary" />
      </div>
    );
  }

  const filteredUsers = (users ?? []).filter(u => (staffFilter === 'all' ||
    (staffFilter === 'deactivated' ? !!u.deactivated_at : !u.deactivated_at && (staffFilter === 'assigned') === (u.roles.length > 0)))
    && [u.full_name, u.email, ...u.roles.map(r => getRoleBadgeLabel(r.role, r.department_id))].some(value => value?.toLowerCase().includes(staffSearch.toLowerCase())));

  return (
    <>
      <div className="lab-workspace">
        <WorkspaceHeading title="User Management" description="Invite laboratory staff and manage role and department assignments." actions={<Button onClick={openInvitationDialog}><Mail className="w-4 h-4 mr-2"/>Invite User</Button>}/>
        <MetricStrip label="Staff access" metrics={[
          {label:'All staff',value:usersError?'—':users?.length ?? 0,active:staffFilter==='all',onSelect:()=>setStaffFilter('all')},
          {label:'Role assigned',value:usersError?'—':users?.filter(u=>!u.deactivated_at && u.roles.length>0).length ?? 0,active:staffFilter==='assigned',onSelect:()=>setStaffFilter('assigned')},
          {label:'No role assigned',value:usersError?'—':users?.filter(u=>!u.deactivated_at && !u.roles.length).length ?? 0,active:staffFilter==='unassigned',onSelect:()=>setStaffFilter('unassigned')},
          {label:'Deactivated',value:usersError?'—':users?.filter(u=>!!u.deactivated_at).length ?? 0,active:staffFilter==='deactivated',onSelect:()=>setStaffFilter('deactivated')},
          {label:'Pending invitations',value:invitationsError || invitationsLoading?'—':pendingInvitations?.length ?? 0},
        ]}/>
        {usersError && <p role="alert" className="text-destructive">Staff records could not be loaded.</p>}
        {invitationsError && <p role="alert" className="text-destructive">Pending invitations could not be loaded.</p>}

        <div className="lab-section-card">
          <RegisterHeader title="Lab staff" count={usersError ? undefined : `${filteredUsers.length} staff`}>
            <Input aria-label="Search staff" placeholder="Search name, email or role" className="max-w-sm" value={staffSearch} onChange={e=>setStaffSearch(e.target.value)}/>
            <Button variant="ghost" size="sm" onClick={()=>{setStaffSearch('');setStaffFilter('all');}}>Clear filters</Button>
          </RegisterHeader>
            <Table className="workspace-register-table">
              <TableHeader>
                <TableRow>
                  <TableHead>Staff member</TableHead>
                  <TableHead>Roles</TableHead>
                  <TableHead>Joined</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {!usersError && filteredUsers.map((u) => (
                  <TableRow key={u.id}>
                    <TableCell className="font-medium">
                      {u.full_name || 'Not set'}<span className="workspace-secondary">{u.email}</span>
                      {u.deactivated_at && <Badge variant="outline" className="mt-1">Deactivated</Badge>}
                    </TableCell>
                    <TableCell>
                      <div className="flex flex-wrap gap-1">
                        {u.deactivated_at ? <span className="text-muted-foreground text-sm">Access removed</span> : u.roles.length > 0 ? (
                          u.roles.map((role) => (
                            <Badge
                              key={role.id}
                              variant="secondary"
                              className="gap-1"
                            >
                              {getRoleBadgeLabel(role.role, role.department_id)}
                              <button type="button"
                                className="inline-flex p-1 text-destructive disabled:opacity-40 disabled:cursor-not-allowed"
                                aria-label={`Remove ${getRoleBadgeLabel(role.role, role.department_id)} from ${u.full_name || u.email}`}
                                title={isLastAdminRole(users ?? [], role.id) ? 'Last administrator cannot be removed' : 'Remove this role'}
                                disabled={usersFetching || isLastAdminRole(users ?? [], role.id) || removeRoleMutation.isPending || addRoleMutation.isPending || deactivateStaffMutation.isPending}
                                onClick={() => {
                                  if (confirm(`Remove ${getRoleBadgeLabel(role.role, role.department_id)} from ${u.full_name || u.email}?`))
                                    removeRoleMutation.mutate({ roleId: role.id, targetUserId: u.id });
                                }}>
                                <Trash2 className="w-3 h-3" />
                              </button>
                            </Badge>
                          ))
                        ) : (
                          <span className="text-muted-foreground text-sm">No roles assigned</span>
                        )}
                      </div>
                    </TableCell>
                    <TableCell>
                      {format(new Date(u.created_at), 'MMM d, yyyy')}
                    </TableCell>
                    <TableCell className="text-right">
                      {!u.deactivated_at && <div className="flex flex-wrap justify-end gap-2">
                      <Button
                        variant="outline"
                        size="sm"
                        disabled={usersFetching || addRoleMutation.isPending || removeRoleMutation.isPending || deactivateStaffMutation.isPending}
                        onClick={() => {
                          setSelectedUserId(u.id);
                          setSelectedRole('');
                          setSelectedDepartmentId('');
                          setShowAddRoleDialog(true);
                        }}
                      >
                        <UserPlus className="w-4 h-4 mr-1" />
                        Add Role
                      </Button>
                      <Button variant="outline" size="sm"
                        aria-label={`Deactivate ${u.full_name || u.email}`}
                        disabled={!canDeactivateStaff(u) || usersFetching || addRoleMutation.isPending || removeRoleMutation.isPending || deactivateStaffMutation.isPending}
                        title={u.id === scope.userId ? 'Ask another administrator to deactivate your account' : 'Deactivate staff access'}
                        onClick={() => {setDeactivationTargetId(u.id);setDeactivationReason('');}}>
                        Deactivate
                      </Button>
                      </div>}
                    </TableCell>
                  </TableRow>
                ))}
                {!usersError && !filteredUsers.length && <TableRow><TableCell colSpan={4} className="text-center text-muted-foreground">No staff match these filters.</TableCell></TableRow>}
              </TableBody>
            </Table>
        </div>

        <Dialog open={!!deactivationTargetId} onOpenChange={open => {if (!open && !deactivateStaffMutation.isPending) {setDeactivationTargetId(null);setDeactivationReason('');}}}>
          <DialogContent>
            <DialogHeader>
              <DialogTitle>Deactivate staff access</DialogTitle>
              <DialogDescription>
                {deactivationTarget?.full_name || deactivationTarget?.email || 'Selected staff member'} will lose laboratory access. Existing analytical entries, approvals and their identity are retained. This action cannot be reversed from User Management.
              </DialogDescription>
            </DialogHeader>
            <div className="space-y-2">
              <Label htmlFor="staff-deactivation-reason">Reason for deactivation</Label>
              <Input id="staff-deactivation-reason" value={deactivationReason} maxLength={500}
                onChange={e=>setDeactivationReason(e.target.value)} disabled={deactivateStaffMutation.isPending} />
            </div>
            <DialogFooter>
              <Button variant="outline" disabled={deactivateStaffMutation.isPending} onClick={()=>{setDeactivationTargetId(null);setDeactivationReason('');}}>Cancel</Button>
              <Button variant="destructive" disabled={!deactivationTarget || !canDeactivateStaff(deactivationTarget) || !deactivationReason.trim() || usersFetching || deactivateStaffMutation.isPending}
                onClick={()=>{if(deactivationTarget) deactivateStaffMutation.mutate({staffId:deactivationTarget.id,reason:deactivationReason.trim()});}}>
                Confirm deactivation
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>

        {/* Pending Invitations */}
        {!invitationsError && pendingInvitations && pendingInvitations.length > 0 && (
          <Card>
            <CardHeader>
              <CardTitle className="flex items-center gap-2">
                <Clock className="w-5 h-5" />
                Pending Invitations
              </CardTitle>
              <CardDescription>
                {pendingInvitations.length} pending invitation(s)
              </CardDescription>
            </CardHeader>
            <CardContent>
              <Table className="workspace-register-table">
                <TableHeader>
                  <TableRow>
                    <TableHead>Email</TableHead>
                    <TableHead>Assigned Roles</TableHead>
                    <TableHead>Sent</TableHead>
                    <TableHead>Expires</TableHead>
                    <TableHead className="text-right">Actions</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {pendingInvitations.map((invitation) => (
                    <TableRow key={invitation.id}>
                      <TableCell className="font-medium">{invitation.email}</TableCell>
                      <TableCell>
                        <div className="flex flex-wrap gap-1">
                          {invitation.roles.map((role, idx) => (
                            <Badge key={idx} variant="outline" className="text-xs">
                              {roleLabels[role.role] || role.role}
                              {role.department_id && ` (${getDepartmentName(role.department_id) || role.lab_section || ''})`}
                              {!role.department_id && role.lab_section && ` (${role.lab_section.replace(/_/g, ' ')})`}
                            </Badge>
                          ))}
                        </div>
                      </TableCell>
                      <TableCell>{format(new Date(invitation.created_at), 'MMM d, yyyy')}</TableCell>
                      <TableCell>{format(new Date(invitation.expires_at), 'MMM d, yyyy')}</TableCell>
                      <TableCell className="text-right">
                        <Button
                          variant="ghost"
                          size="sm"
                          aria-label={`Cancel invitation for ${invitation.email}`}
                          disabled={cancelInvitationMutation.isPending}
                          onClick={() => {
                            if (confirm('Cancel this invitation?')) {
                              cancelInvitationMutation.mutate(invitation.id);
                            }
                          }}
                        >
                          <Trash2 className="w-4 h-4 text-destructive" />
                        </Button>
                      </TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </CardContent>
          </Card>
        )}

        {/* Role Descriptions */}
        <details className="lab-section-card">
          <summary className="cursor-pointer px-4 py-3 font-semibold text-sm">Role descriptions</summary>
          <div className="p-4 border-t">
            <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-4">
              <div className="p-4 rounded-lg bg-muted/50">
                <div className="flex items-center gap-2 mb-2">
                  <FlaskConical className="w-5 h-5 text-primary" />
                  <h3 className="font-medium">Analyst</h3>
                </div>
                <p className="text-sm text-muted-foreground">
                  Enter results for their assigned department. Department is selected when assigning the role.
                </p>
              </div>
              <div className="p-4 rounded-lg bg-muted/50">
                <div className="flex items-center gap-2 mb-2">
                  <CheckCircle className="w-5 h-5 text-info" />
                  <h3 className="font-medium">Lab Supervisor</h3>
                </div>
                <p className="text-sm text-muted-foreground">
                  Review and validate analyst entries for their assigned department before QA approval
                </p>
              </div>
              <div className="p-4 rounded-lg bg-muted/50">
                <div className="flex items-center gap-2 mb-2">
                  <Shield className="w-5 h-5 text-success" />
                  <h3 className="font-medium">QA Officer</h3>
                </div>
                <p className="text-sm text-muted-foreground">
                  Final QA approval of results; release is governed by separate release permissions.
                </p>
              </div>
              <div className="p-4 rounded-lg bg-muted/50">
                <div className="flex items-center gap-2 mb-2"><Shield className="w-5 h-5 text-primary" /><h3 className="font-medium">Administrator</h3></div>
                <p className="text-sm text-muted-foreground">Manage laboratory settings, staff, assignments and configuration. Analytical review and approval require the separately assigned authorized roles.</p>
              </div>
            </div>
          </div>
        </details>

        {/* Lab Settings */}
        <LabSettingsCard />

        {/* Compliance Documents */}
        <ComplianceDocumentsCard />

        {/* Add Role Dialog */}
        <Dialog open={showAddRoleDialog} onOpenChange={setShowAddRoleDialog}>
          <DialogContent>
            <DialogHeader>
              <DialogTitle>Assign Role</DialogTitle>
              <DialogDescription>
                Assign a role to {selectedUser?.full_name || selectedUser?.email}
              </DialogDescription>
            </DialogHeader>
            
            <div className="space-y-4">
              <div className="space-y-2">
                <Label htmlFor="staff-role-select">Role</Label>
                <Select disabled={!selectedUser || usersFetching || addRoleMutation.isPending} value={selectedRole} onValueChange={(v) => { setSelectedRole(v as SimpleRole); setSelectedDepartmentId(''); }}>
                  <SelectTrigger id="staff-role-select" aria-label="Role to assign">
                    <SelectValue placeholder="Select role" />
                  </SelectTrigger>
                  <SelectContent>
                    {assignmentOptions.map(opt => (
                      <SelectItem key={opt.value} value={opt.value}>{opt.label}</SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </div>

              {!selectedUser && <p role="alert" className="text-sm text-destructive">Staff record unavailable. Close this dialog and refresh the staff list.</p>}
              {selectedUser && !assignmentOptions.length && <p role="status" className="text-sm text-muted-foreground">No additional roles are available for this staff member in the active departments.</p>}
              {selectedRole && requiresDepartment(selectedRole) && (
                <div className="space-y-2">
                  <Label htmlFor="staff-department-select">Department <span className="text-destructive">*</span></Label>
                  <Select disabled={usersFetching || addRoleMutation.isPending} value={selectedDepartmentId} onValueChange={setSelectedDepartmentId}>
                    <SelectTrigger id="staff-department-select" aria-label="Department to assign">
                      <SelectValue placeholder="Select department" />
                    </SelectTrigger>
                    <SelectContent>
                      {!assignmentDepartments.length ? (
                        <div className="py-4 text-center text-sm text-muted-foreground">
                          No unassigned active departments for this role.
                        </div>
                      ) : (
                        assignmentDepartments.map(dept => (
                          <SelectItem key={dept.id} value={dept.id}>{dept.name}</SelectItem>
                        ))
                      )}
                    </SelectContent>
                  </Select>
                  {selectedRole === 'lab_supervisor' && (
                    <p className="text-xs text-muted-foreground">
                      Lab Supervisors can only review results from their assigned department.
                    </p>
                  )}
                </div>
              )}
            </div>

            <DialogFooter>
              <Button variant="outline" onClick={() => setShowAddRoleDialog(false)}>
                Cancel
              </Button>
              <Button 
                onClick={handleAddRole}
                disabled={!assignmentReady || addRoleMutation.isPending || removeRoleMutation.isPending || deactivateStaffMutation.isPending}
              >
                {addRoleMutation.isPending && (
                  <Loader2 className="w-4 h-4 mr-2 animate-spin" />
                )}
                Assign Role
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>

        {/* Invite User Dialog */}
        <Dialog open={showInviteDialog} onOpenChange={setShowInviteDialog}>
          <DialogContent className="max-w-lg">
            <DialogHeader>
              <DialogTitle className="flex items-center gap-2">
                <Mail className="w-5 h-5" />
                Invite New User
              </DialogTitle>
              <DialogDescription>
                Send an invitation email with pre-assigned roles. The user will create their own password when they sign up.
              </DialogDescription>
            </DialogHeader>
            
            <div className="space-y-4">
              <div className="space-y-2">
                <Label>Email Address <span className="text-destructive">*</span></Label>
                <Input
                  type="email"
                  placeholder="user@example.com"
                  value={inviteEmail}
                  onChange={(e) => setInviteEmail(e.target.value)}
                />
              </div>

              {/* Assigned Roles List */}
              {inviteRoles.length > 0 && (
                <div className="space-y-2">
                  <Label>Assigned Roles</Label>
                  <div className="flex flex-wrap gap-2">
                    {inviteRoles.map((role, index) => (
                      <Badge 
                        key={index} 
                        variant="secondary" 
                        className="gap-1 cursor-pointer group"
                        onClick={() => handleRemoveRoleFromInvite(index)}
                      >
                        {getInviteRoleBadgeLabel(role.role, role.department_id)}
                        <Trash2 className="w-3 h-3 ml-1 opacity-0 group-hover:opacity-100 text-destructive" />
                      </Badge>
                    ))}
                  </div>
                </div>
              )}

              {/* Add Role Section */}
              <div className="p-4 rounded-lg bg-muted/50 space-y-3">
                <Label className="text-sm font-medium">Add Role</Label>
                <div className="grid grid-cols-2 gap-2">
                  <Select value={tempRole} onValueChange={(v) => { setTempRole(v as SimpleRole); setTempDepartmentId(''); }}>
                    <SelectTrigger>
                      <SelectValue placeholder="Select role" />
                    </SelectTrigger>
                    <SelectContent>
                      {simpleRoleOptions.map(opt => (
                        <SelectItem key={opt.value} value={opt.value}>{opt.label}</SelectItem>
                      ))}
                    </SelectContent>
                  </Select>

                  {tempRole && requiresDepartment(tempRole) ? (
                    <Select value={tempDepartmentId} onValueChange={setTempDepartmentId}>
                      <SelectTrigger>
                        <SelectValue placeholder="Select department" />
                      </SelectTrigger>
                      <SelectContent>
                        {departments?.filter(dept => dept.is_active).map(dept => (
                          <SelectItem key={dept.id} value={dept.id}>{dept.name}</SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  ) : (
                    <div />
                  )}
                </div>
                <Button 
                  type="button" 
                  variant="outline" 
                  size="sm" 
                  onClick={handleAddRoleToInvite}
                  disabled={!tempRole || (requiresDepartment(tempRole) && !tempDepartmentId)}
                  className="w-full"
                >
                  <UserPlus className="w-4 h-4 mr-2" />
                  Add Role to Invitation
                </Button>
              </div>
            </div>

            <DialogFooter>
              <Button variant="outline" onClick={() => {
                setShowInviteDialog(false);
                setInviteEmail('');
                setInviteRoles([]);
                setTempRole('');
                setTempDepartmentId('');
              }}>
                Cancel
              </Button>
              <Button 
                onClick={handleSendInvitation}
                disabled={!inviteScopeCurrent || !inviteEmail || inviteRoles.length === 0 || sendInvitationMutation.isPending}
              >
                {sendInvitationMutation.isPending ? (
                  <Loader2 className="w-4 h-4 mr-2 animate-spin" />
                ) : (
                  <Send className="w-4 h-4 mr-2" />
                )}
                Send Invitation
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      </div>
    </>
  );
}

