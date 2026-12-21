import { useSyncExternalStore } from 'react';
import { supabase } from '@/integrations/supabase/client';
import { createPasswordRecoveryTracker } from '@/lib/passwordRecovery';

// App imports this before rendering so the provider event is captured even
// when the reset route is lazy-loaded. Never persist the recovery marker.
const recovery = createPasswordRecoveryTracker();
const { data: { subscription } } = supabase.auth.onAuthStateChange((event, session) => {
  recovery.onAuthEvent(event, session);
});
if (import.meta.hot) import.meta.hot.dispose(() => subscription.unsubscribe());

export const usePasswordRecovery = () => useSyncExternalStore(recovery.subscribe, recovery.snapshot);
export const currentPasswordRecovery = recovery.snapshot;
export const consumePasswordRecovery = recovery.consume;
