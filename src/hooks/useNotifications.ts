import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from './useAuth';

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

  const { data: notifications = [], isLoading, refetch } = useQuery({
    queryKey: ['notifications', orgId, user?.id],
    queryFn: async () => {
      if (!user?.id || !orgId) return [];
      
      const { data, error } = await supabase
        .from('notifications')
        .select(`
          *,
          source_user:profiles!notifications_source_user_id_fkey(full_name, email)
        `)
        .eq('organization_id', orgId)
        .eq('user_id', user.id)
        .eq('dismissed', false)
        .order('created_at', { ascending: false })
        .limit(50);
      
      if (error) throw error;
      return (data || []) as Notification[];
    },
    enabled: !!orgId && !!user?.id,
    refetchInterval: 30000, // Refetch every 30 seconds
  });

  const unreadCount = notifications.filter(n => !n.read).length;

  const markAsRead = useMutation({
    mutationFn: async (notificationId: string) => {
      const scope = requireScope();
      const { error } = await supabase
        .from('notifications')
        .update({ read: true })
        .eq('organization_id', scope.orgId).eq('user_id', scope.userId).eq('id', notificationId);
      
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['notifications'] });
    },
  });

  const markAllAsRead = useMutation({
    mutationFn: async () => {
      const scope = requireScope();
      
      const { error } = await supabase
        .from('notifications')
        .update({ read: true })
        .eq('organization_id', scope.orgId).eq('user_id', scope.userId)
        .eq('read', false);
      
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['notifications'] });
    },
  });

  const dismissNotification = useMutation({
    mutationFn: async (notificationId: string) => {
      const scope = requireScope();
      const { error } = await supabase
        .from('notifications')
        .update({ dismissed: true })
        .eq('organization_id', scope.orgId).eq('user_id', scope.userId).eq('id', notificationId);
      
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['notifications'] });
    },
  });

  const clearAll = useMutation({
    mutationFn: async () => {
      const scope = requireScope();
      
      const { error } = await supabase
        .from('notifications')
        .update({ dismissed: true })
        .eq('organization_id', scope.orgId).eq('user_id', scope.userId)
        .eq('dismissed', false);
      
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['notifications'] });
    },
  });

  return {
    notifications,
    unreadCount,
    isLoading,
    refetch,
    markAsRead: markAsRead.mutate,
    markAllAsRead: markAllAsRead.mutate,
    dismissNotification: dismissNotification.mutate,
    clearAll: clearAll.mutate,
  };
}
