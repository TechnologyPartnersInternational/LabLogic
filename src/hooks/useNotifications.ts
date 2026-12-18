import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from './useAuth';
import { notificationSummary, NOTIFICATION_WINDOW } from '@/lib/notificationSummary';
import { toast } from 'sonner';

export interface Notification {
  id: string;
  user_id: string;
  title: string;
  message: string;
  type: 'info' | 'warning' | 'error' | 'success';
  read: boolean;
  dismissed: boolean;
  source_user_id: string | null;
  entity_type: string | null;
  entity_id: string | null;
  link: string | null;
  created_at: string;
  source_user?: {
    full_name: string | null;
    email: string;
  } | null;
}

export function useNotifications() {
  const { user, profile, loading } = useAuth();
  const orgId = !loading && user && profile?.id === user.id ? profile.organization_id : null;
  const requireScope = () => { if (!user?.id || !orgId) throw new Error('Laboratory login required'); return { userId: user.id, orgId }; };
  const queryClient = useQueryClient();

  const { data, isLoading, isError, refetch } = useQuery({
    queryKey: ['notifications', orgId, user?.id],
    queryFn: async () => {
      if (!user?.id || !orgId) return notificationSummary<Notification>([], 0, 0);
      
      const [recent, unread] = await Promise.all([supabase
        .from('notifications')
        .select(`
          *,
          source_user:profiles!notifications_source_user_id_fkey(full_name, email)
        `, { count: 'exact' })
        .eq('organization_id', orgId)
        .eq('user_id', user.id)
        .eq('dismissed', false)
        .order('created_at', { ascending: false })
        .order('id', { ascending: false })
        .limit(NOTIFICATION_WINDOW),
        supabase.from('notifications').select('id', { count: 'exact', head: true })
          .eq('organization_id', orgId).eq('user_id', user.id)
          .eq('dismissed', false).eq('read', false),
      ]);
      if (recent.error) throw recent.error;
      if (unread.error) throw unread.error;
      return notificationSummary(recent.data as Notification[] | null, recent.count, unread.count);
    },
    enabled: !!orgId && !!user?.id,
    refetchInterval: 30000, // Refetch every 30 seconds
  });

  // Separate exact reads are not a transaction; reject inconsistent responses.
  // Never display stale data as a successful empty or current inbox after an error.
  const summary = orgId && !isError ? data : undefined;
  const notifications = summary?.notifications ?? [];
  const unreadCount = summary?.unreadCount ?? 0;
  const totalCount = summary?.totalCount ?? 0;
  const onMutationError = () => {
    toast.error('Notification update failed. Refresh the inbox and retry.');
    void queryClient.invalidateQueries({ queryKey: ['notifications', orgId, user?.id] });
  };
  const updateOne = async (notificationId: string, flags: {read: true} | {dismissed: true}) => {
    const scope = requireScope();
    const {data, error} = await supabase.from('notifications').update(flags)
      .eq('organization_id', scope.orgId).eq('user_id', scope.userId).eq('id', notificationId)
      .select('id');
    if (error) throw error;
    // RLS can silently match zero rows even when the update returns HTTP 200.
    if (data?.length !== 1 || data[0].id !== notificationId) {
      throw new Error('Notification is no longer available.');
    }
  };

  const markAsRead = useMutation({
    mutationFn: (notificationId: string) => updateOne(notificationId, {read: true}),
    onError: onMutationError,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['notifications', orgId, user?.id] });
    },
  });

  const updateInbox = async (action: 'mark_read' | 'dismiss') => {
    const scope = requireScope();
    const {data, error} = await supabase.rpc('update_notification_inbox_for_actor', {
      _expected_actor: scope.userId, _expected_lab: scope.orgId, _action: action,
    });
    if (error) throw error;
    if (typeof data !== 'number' || !Number.isSafeInteger(data) || data < 0) {
      throw new Error('Notification update count was not confirmed.');
    }
    return data;
  };
  const refreshInbox = () => queryClient.invalidateQueries({ queryKey: ['notifications', orgId, user?.id] });
  const markAllAsRead = useMutation({
    mutationFn: () => updateInbox('mark_read'),
    onError: onMutationError,
    onSuccess: async count => {
      await refreshInbox();
      toast.success(count === 0 ? 'No unread notifications remained.' : `${count} notification(s) marked as read.`);
    },
  });

  const dismissNotification = useMutation({
    mutationFn: (notificationId: string) => updateOne(notificationId, {dismissed: true}),
    onError: onMutationError,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['notifications', orgId, user?.id] });
    },
  });

  const clearAll = useMutation({
    mutationFn: () => updateInbox('dismiss'),
    onError: onMutationError,
    onSuccess: async count => {
      await refreshInbox();
      toast.success(count === 0 ? 'No active notifications remained.' : `${count} notification(s) cleared.`);
    },
  });

  return {
    notifications,
    unreadCount,
    totalCount,
    isLoading,
    isError,
    refetch,
    markAsRead: markAsRead.mutate,
    markAllAsRead: markAllAsRead.mutate,
    dismissNotification: dismissNotification.mutate,
    clearAll: clearAll.mutate,
    bulkPending: markAllAsRead.isPending || clearAll.isPending,
  };
}
