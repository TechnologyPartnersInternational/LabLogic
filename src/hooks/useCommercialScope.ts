import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { commercialIdentity } from '@/lib/projectIntegrity';
import { supabase } from '@/integrations/supabase/client';

export function useCommercialScope() {
  const { user, profile, roles, loading } = useAuth();
  return { ...analyticalReadScope(user?.id, profile, roles, loading), userId: user?.id };
}
export async function requireCommercialIdentity(scope: ReturnType<typeof useCommercialScope>) {
  const { data, error } = await supabase.auth.getUser();
  if (error) throw new Error('Laboratory session unavailable; sign in again.');
  return commercialIdentity(scope, data.user?.id);
}
