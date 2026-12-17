import { ReactNode } from 'react';
import { Navigate, Link, useLocation } from 'react-router-dom';
import { useAuth } from '@/hooks/useAuth';
import { Loader2 } from 'lucide-react';
import { canAccessRoute } from '@/lib/accessPolicy';

export function ProtectedRoute({ children }: { children: ReactNode }) {
  const { user, loading, profile, signOut, isAdmin, isLabSupervisor, isQaOfficer } = useAuth();
  const { pathname } = useLocation();
  if (loading) return (
    <div className="min-h-screen flex items-center justify-center bg-background">
      <div className="flex flex-col items-center gap-4">
        <Loader2 className="w-8 h-8 animate-spin text-primary" />
        <p className="text-muted-foreground">Loading...</p>
      </div>
    </div>
  );
  if (!user) return <Navigate to="/auth" replace />;
  if (profile?.deactivated_at) return (
    <div className="min-h-screen flex items-center justify-center bg-background p-6">
      <div className="text-center">
        <h1 className="text-2xl font-bold text-foreground mb-2">Laboratory access deactivated</h1>
        <p className="text-muted-foreground">This account no longer has access to the laboratory workspace.</p>
        <button type="button" onClick={() => void signOut()} className="inline-block mt-4 text-primary underline">Sign out</button>
      </div>
    </div>
  );
  if (!canAccessRoute(pathname, { isAdmin, isLabSupervisor, isQaOfficer })) return (
    <div className="min-h-screen flex items-center justify-center bg-background p-6">
      <div className="text-center">
        <h1 className="text-2xl font-bold text-destructive mb-2">Access Denied</h1>
        <p className="text-muted-foreground">Your assigned role does not permit access to this page. Contact your laboratory administrator if you need access.</p>
        <Link to="/" className="inline-block mt-4 text-primary underline">Return to dashboard</Link>
      </div>
    </div>
  );
  return <>{children}</>;
}
