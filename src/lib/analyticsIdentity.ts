import {supabase} from '@/integrations/supabase/client';
import {requireCommercialIdentity,type useCommercialScope} from '@/hooks/useCommercialScope';
import {analyticalReadScope} from '@/lib/analyticalReadScope';

type Scope = ReturnType<typeof useCommercialScope>;

/** The auth user ID alone cannot authorize cached analytical or commercial
 * data after a same-account role revocation, lab change or suspension. */
export async function requireAnalyticsIdentity(scope: Scope) {
  const identity=await requireCommercialIdentity(scope);
  const {userId,orgId}=identity;
  const [profile,roles]=await Promise.all([
    supabase.from('profiles').select('id,organization_id,deactivated_at').eq('id',userId).maybeSingle(),
    supabase.from('user_roles').select('role,department_id,lab_section,organization_id',{count:'exact'})
      .eq('user_id',userId).eq('organization_id',orgId),
  ]);
  if(profile.error||roles.error||!profile.data||profile.data.deactivated_at||!roles.data||
     roles.count!==roles.data.length||roles.data.some(r=>r.organization_id!==orgId)) {
    throw new Error('Analytics access changed or could not be verified.');
  }
  const current=analyticalReadScope(userId,profile.data,roles.data,false);
  if(!current.enabled||JSON.stringify(current.key)!==JSON.stringify(scope.key)) {
    throw new Error('Analytics access changed or could not be verified.');
  }
  await requireCommercialIdentity(scope);
  return identity;
}

/** Recheck authorization after asynchronous file generation, immediately
 * before exposing the bytes to the browser. No download on an unmounted scope. */
export async function completeAnalyticsExport(scope:Scope,active:()=>boolean,download:()=>void) {
  if(!active())return;
  await requireAnalyticsIdentity(scope);
  if(active())download();
}
