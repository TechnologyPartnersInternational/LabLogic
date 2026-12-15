/** Counts are server-side, not inferred from the bounded list. */
export const NOTIFICATION_WINDOW = 50;
export function notificationSummary<T extends {read:boolean}>(rows: T[] | null, total: number | null, unread: number | null) {
  if (!Array.isArray(rows) || total === null || unread === null ||
      !Number.isSafeInteger(total) || !Number.isSafeInteger(unread) ||
      total < 0 || unread < 0 || unread > total ||
      rows.length !== Math.min(total, NOTIFICATION_WINDOW) ||
      rows.filter(row => !row.read).length > unread) {
    throw new Error('Notification counts changed or are unavailable');
  }
  return { notifications: rows, totalCount: total, unreadCount: unread };
}
