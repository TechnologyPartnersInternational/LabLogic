import { Bell, X, CheckCheck, Trash2, AlertTriangle, Info, CheckCircle2, XCircle } from 'lucide-react';
import { useNavigate } from 'react-router-dom';
import { useAuth } from '@/hooks/useAuth';
import { notificationDestination } from '@/lib/notificationDestination';
import { useState } from 'react';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { ScrollArea } from '@/components/ui/scroll-area';
import { Separator } from '@/components/ui/separator';
import {
  Popover,
  PopoverContent,
  PopoverTrigger,
} from '@/components/ui/popover';
import { useNotifications, Notification } from '@/hooks/useNotifications';
import { formatDistanceToNow } from 'date-fns';
import { cn } from '@/lib/utils';

function getNotificationIcon(type: string) {
  switch (type) {
    case 'error':
      return <XCircle className="w-4 h-4 text-destructive" />;
    case 'warning':
      return <AlertTriangle className="w-4 h-4 text-warning" />;
    case 'success':
      return <CheckCircle2 className="w-4 h-4 text-success" />;
    default:
      return <Info className="w-4 h-4 text-primary" />;
  }
}

function NotificationItem({ 
  notification, 
  onDismiss, 

  onClick 
}: { 
  notification: Notification;
  onDismiss: (id: string) => void;

  onClick: (notification: Notification) => void;
}) {
  const sourceLabel = notification.source_user?.full_name || notification.source_user?.email;

  return (
    <div className={cn("relative flex items-start gap-2 p-3 hover:bg-accent/50 transition-colors", !notification.read && "bg-accent/30")}>
      <button type="button" onClick={() => onClick(notification)}
        className="flex flex-1 min-w-0 gap-3 text-left rounded-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
        aria-label={notification.title + (notification.read ? '' : ' (unread)')}>
        <span className="flex-shrink-0 mt-0.5">{getNotificationIcon(notification.type)}</span>
        <span className="flex-1 min-w-0">
          <span className={cn("block text-sm", !notification.read ? "font-semibold" : "font-medium")}>{notification.title}</span>
          <span className="block text-xs text-muted-foreground mt-0.5 line-clamp-2">{notification.message}</span>
          <span className="flex flex-wrap items-center gap-2 mt-1.5 text-xs text-muted-foreground">
            <span>{formatDistanceToNow(new Date(notification.created_at), { addSuffix: true })}</span>
            {sourceLabel && <span>From: {sourceLabel}</span>}
          </span>
        </span>
      </button>
      <Button variant="ghost" size="icon" className="h-5 w-5 flex-shrink-0 opacity-60 hover:opacity-100"
        onClick={() => onDismiss(notification.id)} aria-label="Dismiss notification">
        <X className="h-3 w-3" />
      </Button>
    </div>
  );
}

export function NotificationDropdown() {
  const navigate = useNavigate();
  const [open, setOpen] = useState(false);
  const { isAdmin, isLabSupervisor, isQaOfficer } = useAuth();
  const { 
    notifications, 
    unreadCount, 
    totalCount,
    isLoading,
    isError,
    refetch,
    markAsRead,
    markAllAsRead,
    dismissNotification,
    clearAll,
    bulkPending,
  } = useNotifications();

  const handleNotificationClick = (notification: Notification) => {
    // Mark as read
    if (!notification.read) {
      markAsRead(notification.id);
    }
    
    // Navigate if there's a link
    const destination = notificationDestination(notification.link, {isAdmin, isLabSupervisor, isQaOfficer});
    if (destination) {
      setOpen(false);
      navigate(destination);
    }
  };

  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>
        <Button variant="ghost" size="icon" className="relative" aria-label={isError ? "Notifications unavailable" : isLoading ? "Loading notifications" : `Notifications (${unreadCount} unread)`}>
          <Bell className="w-5 h-5" />
          {unreadCount > 0 && (
            <Badge className="absolute -top-1 -right-1 h-5 w-5 flex items-center justify-center p-0 text-xs bg-destructive">
              {unreadCount > 99 ? '99+' : unreadCount}
            </Badge>
          )}
        </Button>
      </PopoverTrigger>
      <PopoverContent align="end" aria-label="Notifications" className="w-96 max-w-[calc(100vw_-_1rem)] p-0">
        <div className="flex flex-wrap items-center justify-between gap-2 px-4 py-2">
          <h3 className="font-semibold">Notifications</h3>
          <div className="flex items-center gap-1">
            {unreadCount > 0 && (
              <Button
                variant="ghost"
                size="sm"
                className="h-7 text-xs"
                disabled={bulkPending}
                onClick={() => markAllAsRead()}
              >
                <CheckCheck className="w-3 h-3 mr-1" />
                Mark all read
              </Button>
            )}
            {totalCount > 0 && (
              <Button
                variant="ghost"
                size="sm"
                className="h-7 text-xs text-destructive hover:text-destructive"
                disabled={bulkPending}
                onClick={() => clearAll()}
              >
                <Trash2 className="w-3 h-3 mr-1" />
                Clear all
              </Button>
            )}
          </div>
        </div>
        <Separator />
        {totalCount > notifications.length && (
          <p className="px-4 py-2 text-xs text-muted-foreground">Showing {notifications.length} newest of {totalCount} notifications. Mark all read and Clear all apply to every active notification.</p>
        )}
        <ScrollArea className="max-h-[400px]">
          {isLoading ? (
            <div className="p-4 text-center text-sm text-muted-foreground">
              Loading notifications...
            </div>
          ) : isError ? (
            <div className="p-4 text-center text-sm" role="alert">
              Notifications unavailable. <Button variant="ghost" size="sm" onClick={() => void refetch()}>Retry</Button>
            </div>
          ) : notifications.length === 0 ? (
            <div className="p-8 text-center">
              <Bell className="w-10 h-10 mx-auto text-muted-foreground/50 mb-2" />
              <p className="text-sm text-muted-foreground">
                No notifications
              </p>
              <p className="text-xs text-muted-foreground mt-1">
                You're all caught up!
              </p>
            </div>
          ) : (
            <div className="divide-y">
              {notifications.map((notification) => (
                <NotificationItem
                  key={notification.id}
                  notification={notification}
                  onDismiss={dismissNotification}
                  onClick={handleNotificationClick}
                />
              ))}
            </div>
          )}
        </ScrollArea>
      </PopoverContent>
    </Popover>
  );
}
