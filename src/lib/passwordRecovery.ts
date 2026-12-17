/** In-memory recovery authorization is derived only from the auth provider's
 * PASSWORD_RECOVERY event, not a URL flag or an ordinary stored session. */
export function createPasswordRecoveryTracker() {
  let actor: string | null = null;
  const listeners = new Set<() => void>();
  function publish(next: string | null) {
    if (actor === next) return;
    actor = next;
    for (const listener of listeners) listener();
  }
  return {
    onAuthEvent(event: string, session: { user: { id: string } } | null) {
      const id = session?.user.id ?? null;
      if (event === 'PASSWORD_RECOVERY' && id) publish(id);
      else if (event === 'SIGNED_OUT' || !id || (actor !== null && actor !== id)) publish(null);
    },
    snapshot: () => actor,
    subscribe(listener: () => void) {
      listeners.add(listener);
      return () => { listeners.delete(listener); };
    },
    consume(expectedActor: string) {
      if (actor !== expectedActor) return false;
      publish(null);
      return true;
    },
  };
}
