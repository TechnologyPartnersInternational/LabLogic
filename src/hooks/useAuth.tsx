import { newPasswordError } from '@/lib/newPasswordPolicy';
import { Fragment, createContext, useCallback, useContext, useEffect, useRef, useState, ReactNode } from 'react';
import { User, Session } from '@supabase/supabase-js';
import { supabase } from '@/integrations/supabase/client';
import type { Database } from '@/integrations/supabase/types';
import { toast } from 'sonner';

type LabRole = Database['public']['Enums']['lab_role'];
type LabSection = Database['public']['Enums']['lab_section'];

interface UserRole {
  role: LabRole;
  lab_section: LabSection | null;
  department_id: string | null;
}

interface Profile {
  id: string;
  email: string;
  full_name: string | null;
  avatar_url: string | null;
  organization_id: string | null;
  has_completed_tour: boolean;
  deactivated_at?: string | null;
}

interface AuthContextType {
  user: User | null;
  session: Session | null;
  profile: Profile | null;
  roles: UserRole[];
  loading: boolean;
  isAdmin: boolean;
  isLabSupervisor: boolean;
  isQaOfficer: boolean;
  isAnalyst: boolean;
  getLabSections: () => LabSection[];
  getDepartmentIds: () => string[];
  canEnterResults: (labSection: LabSection) => boolean;
  canEnterResultsForDepartment: (departmentId: string) => boolean;
  canReviewResults: () => boolean;
  canApproveResults: () => boolean;
  signIn: (email: string, password: string) => Promise<{ error: Error | null }>;
  signUp: (email: string, password: string, fullName?: string) => Promise<{ error: Error | null }>;
  signOut: () => Promise<void>;
  refreshProfile: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

const fetchProfile = async (userId: string): Promise<Profile | null> => {
  const { data, error } = await supabase
    .from('profiles')
    .select('*')
    .eq('id', userId)
    .maybeSingle();

  if (error) {
    console.error('Failed to fetch profile:', error);
    return null;
  }

  return (data as Profile | null) ?? null;
};

type ScopedRole = UserRole & { organization_id: string | null };
const fetchRoles = async (userId: string): Promise<ScopedRole[]> => {
  const { data, error } = await supabase
    .from('user_roles')
    .select('role, lab_section, department_id, organization_id')
    .eq('user_id', userId);

  if (error) {
    console.error('Failed to fetch user roles:', error);
    return [];
  }

  return data ?? [];
};

const hydrateUserState = async (userId: string) => {
  const [nextProfile, nextRoles] = await Promise.all([
    fetchProfile(userId),
    fetchRoles(userId),
  ]);

  // A previously issued JWT can remain valid until expiry. Even if a
  // stale role response arrives, a suspended profile must lose local scope.
  if (nextProfile?.id === userId && nextProfile.deactivated_at) {
    return { profile: { ...nextProfile, organization_id: null }, roles: [] };
  }
  const organizationId = nextProfile?.id === userId ? nextProfile.organization_id : null;
  return {
    profile: nextProfile?.id === userId ? nextProfile : null,
    roles: organizationId ? nextRoles.filter(role => role.organization_id === organizationId) : [],
  };
};


export function AuthProvider({ children, clearSessionCache }: { children: ReactNode; clearSessionCache?: () => void }) {
  const [user, setUser] = useState<User | null>(null);
  const [session, setSession] = useState<Session | null>(null);
  // Bind profile and roles to the session that fetched them. An earlier user
  // must never retain access while another identity is being hydrated.
  const [identity, setIdentity] = useState<{userId: string; profile: Profile | null; roles: UserRole[]} | null>(null);
  const [loading, setLoading] = useState(true);
  const [accessEpoch, setAccessEpoch] = useState(0);
  const lastAccess = useRef<{ key: string; lab: string | null } | null>(null);
  const activeUserId = useRef<string | null>(null);
  const revision = useRef(0);
  const hydrating = useRef(false);
  const mounted = useRef(false);
  const profile = identity && identity.userId === user?.id ? identity.profile : null;
  const roles = identity && identity.userId === user?.id && profile?.organization_id ? identity.roles : [];

  // Derived permissions
  const isAdmin = roles.some(r => r.role === 'admin');
  const isLabSupervisor = roles.some(r => r.role === 'lab_supervisor');
  const isQaOfficer = roles.some(r => r.role === 'qa_officer');
  const isAnalyst = roles.some(r => 
    ['wet_chemistry_analyst', 'instrumentation_analyst', 'microbiology_analyst'].includes(r.role)
  );

  const getLabSections = (): LabSection[] => {
    return roles
      .filter(r => r.lab_section !== null)
      .map(r => r.lab_section as LabSection);
  };

  const getDepartmentIds = (): string[] => {
    return roles
      .filter(r => r.department_id !== null)
      .map(r => r.department_id as string);
  };

  const canEnterResults = (labSection: LabSection): boolean => {
    if (isAdmin) return true;
    return roles.some(r => r.lab_section === labSection);
  };

  const canEnterResultsForDepartment = (departmentId: string): boolean => {
    if (isAdmin) return true;
    return roles.some(r => r.department_id === departmentId);
  };

  const canReviewResults = (): boolean => {
    return isAdmin || isLabSupervisor;
  };

  const canApproveResults = (): boolean => {
    return isAdmin || isQaOfficer;
  };

  const hydrate = useCallback(async (userId: string, ticket: number) => {
    const isCurrent = () => mounted.current && activeUserId.current === userId && revision.current === ticket;
    if (!isCurrent()) return;
    const publish = (next: { profile: Profile | null; roles: UserRole[] } | null) => {
      if (!isCurrent()) return;
      const lab = next?.profile?.organization_id ?? null;
      // The same account can lose a role or a department without changing its
      // authentication session. Compare the effective grants, not array order.
      const grants = [...new Set((next?.roles ?? []).map(r =>
        JSON.stringify([r.role, r.department_id, r.lab_section])))].sort();
      const key = JSON.stringify([lab, grants]);
      const previous = lastAccess.current;
      if (previous && previous.key !== key) {
        clearSessionCache?.();
        // Clearing query storage alone does not erase a mounted observer's
        // previous data or a component's locally held analytical records.
        // Reset that workspace when an established laboratory scope changes.
        if (previous.lab) setAccessEpoch(epoch => epoch + 1);
      }
      lastAccess.current = {key, lab};
      setIdentity(next ? {userId, ...next} : null);
    };
    try {
      const next = await hydrateUserState(userId);
      publish(next);
    } catch {
      // Fail closed on unexpected network or hydration failures, including
      // disposal of data obtained with the previous grants.
      publish(null);
    } finally {
      if (isCurrent()) {
        hydrating.current = false;
        setLoading(false);
      }
    }
  }, [clearSessionCache]);

  useEffect(() => {
    mounted.current = true;
    let subscribed = true;
    let receivedEvent = false;
    let timer: ReturnType<typeof setTimeout> | undefined;

    // Existing sessions must periodically re-read role assignments (including revocations)
    // instead of relying on roles cached at sign-in. A background refresh never
    // supersedes initial hydration; database authorization remains authoritative.
    const queueBackgroundRefresh = () => {
      const id = activeUserId.current;
      if (!subscribed || !id || hydrating.current) return;
      hydrating.current = true;
      const ticket = ++revision.current;
      if (timer !== undefined) clearTimeout(timer);
      timer = setTimeout(() => { void hydrate(id, ticket); }, 0);
    };

    const refreshVisible = () => {
      if (document.visibilityState !== 'hidden') queueBackgroundRefresh();
    };
    const refreshInterval = setInterval(refreshVisible, 60_000);
    window.addEventListener('focus', queueBackgroundRefresh);
    document.addEventListener('visibilitychange', refreshVisible);

    const applySession = (event: string, nextSession: Session | null) => {
      if (!subscribed) return;
      const nextId = nextSession?.user.id ?? null;
      const changed = activeUserId.current !== nextId;
      // Discard the previous identity's cached laboratory data and pending queries
      // before publishing a different session (including sign-out in another tab).
      if (changed) {
        lastAccess.current = null;
        clearSessionCache?.();
      }
      setSession(nextSession);
      setUser(nextSession?.user ?? null);
      // A same-user refresh must not cancel hydration already in flight.
      if (event === 'TOKEN_REFRESHED' && nextId && !changed) {
        queueBackgroundRefresh();
        return;
      }
      activeUserId.current = nextId;
      const ticket = ++revision.current;
      if (timer !== undefined) clearTimeout(timer);
      setIdentity(null);
      setLoading(Boolean(nextId));
      hydrating.current = Boolean(nextId);
      if (!nextId) return;
      // Do not issue another Supabase request inside its auth callback lock.
      timer = setTimeout(() => { void hydrate(nextId, ticket); }, 0);
    };

    const { data: { subscription } } = supabase.auth.onAuthStateChange((event, nextSession) => {
      receivedEvent = true;
      applySession(event, nextSession);
    });

    void supabase.auth.getSession().then(({ data: { session } }) => {
      // The subscription is authoritative if an event arrived during this read.
      if (!receivedEvent) applySession('INITIAL_SESSION', session);
    }).catch(() => {
      if (!receivedEvent) applySession('INITIAL_SESSION', null);
    });

    return () => {
      subscribed = false;
      mounted.current = false;
      activeUserId.current = null;
      hydrating.current = false;
      ++revision.current;
      if (timer !== undefined) clearTimeout(timer);
      clearInterval(refreshInterval);
      window.removeEventListener('focus', queueBackgroundRefresh);
      document.removeEventListener('visibilitychange', refreshVisible);
      subscription.unsubscribe();
    };
  }, [hydrate, clearSessionCache]);

  const signIn = async (email: string, password: string) => {
    const { error } = await supabase.auth.signInWithPassword({
      email,
      password,
    });
    return { error };
  };

  const signUp = async (email: string, password: string, fullName?: string) => {
    const passwordError = newPasswordError(password);
    if (passwordError) return { error: new Error(passwordError) };
    const redirectUrl = `${window.location.origin}/`;
    
    const { error } = await supabase.auth.signUp({
      email,
      password,
      options: {
        emailRedirectTo: redirectUrl,
        data: {
          full_name: fullName,
        },
      },
    });
    return { error };
  };

  const signOut = async () => {
    const leavingId = activeUserId.current;
    const ticket = revision.current;
    try {
      const { error } = await supabase.auth.signOut();
      if (error) throw error;
    } catch {
      // A failed provider sign-out is not a successful logout. Do not pretend
      // the session ended or navigate away from the current workspace.
      if (mounted.current && activeUserId.current === leavingId) {
        toast.error('Sign-out could not be confirmed. Check your connection and try again.');
      }
      return;
    }
    // An old sign-out completion must not clear a newer signed-in identity.
    if (mounted.current && activeUserId.current === leavingId && revision.current === ticket) {
      clearSessionCache?.();
      activeUserId.current = null;
      lastAccess.current = null;
      hydrating.current = false;
      ++revision.current;
      setSession(null);
      setUser(null);
      setIdentity(null);
      setLoading(false);
    }
  };

  const refreshProfile = async () => {
    const id = activeUserId.current;
    if (!id || id !== user?.id || !mounted.current) return;
    const ticket = ++revision.current;
    hydrating.current = true;
    setIdentity(null);
    setLoading(true);
    await hydrate(id, ticket);
  };

  return (
    <AuthContext.Provider
      value={{
        user,
        session,
        profile,
        roles,
        loading,
        isAdmin,
        isLabSupervisor,
        isQaOfficer,
        isAnalyst,
        getLabSections,
        getDepartmentIds,
        canEnterResults,
        canEnterResultsForDepartment,
        canReviewResults,
        canApproveResults,
        signIn,
        signUp,
        signOut,
        refreshProfile,
      }}
    >
      <Fragment key={accessEpoch}>{children}</Fragment>
    </AuthContext.Provider>
  );
}

export function useAuth() {
  const context = useContext(AuthContext);
  if (context === undefined) {
    throw new Error('useAuth must be used within an AuthProvider');
  }
  return context;
}

