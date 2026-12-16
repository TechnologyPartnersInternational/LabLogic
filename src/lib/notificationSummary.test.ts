import { describe, expect, it } from 'vitest';
import { notificationSummary, NOTIFICATION_WINDOW } from './notificationSummary';

describe('notification window and exact counts (#8 DASH-06)', () => {
  const newest = Array.from({length: NOTIFICATION_WINDOW}, () => ({read: true}));
  it('counts unread notifications beyond both the display window and API row cap', () => {
    expect(notificationSummary(newest, 1200, 1150)).toEqual({
      notifications: newest, totalCount: 1200, unreadCount: 1150
    });
  });
  it('distinguishes a successful empty inbox from unavailable counts', () => {
    expect(notificationSummary([], 0, 0).unreadCount).toBe(0);
    expect(notificationSummary([{read:false}], 1, 1).unreadCount).toBe(1);
    expect(() => notificationSummary(null, 0, 0)).toThrow();
    expect(() => notificationSummary(newest, null, 0)).toThrow();
    expect(() => notificationSummary(newest, 50, null)).toThrow();
  });
  it('rejects truncated or contradictory reads, including count drift', () => {
    expect(() => notificationSummary(newest, 49, 0)).toThrow();
    expect(() => notificationSummary(newest, 51, 52)).toThrow();
    expect(() => notificationSummary(newest, 50, -1)).toThrow();
    expect(() => notificationSummary(newest, 50, 0.1)).toThrow();
    expect(() => notificationSummary([{read:false}], 1, 0)).toThrow();
    expect(() => notificationSummary([{read:true}], 1, 1)).toThrow();
    expect(() => notificationSummary(newest, 1200, 1190)).toThrow();
    expect(notificationSummary(newest, 1200, 1150).unreadCount).toBe(1150);
    expect(() => notificationSummary([{read: null}] as unknown as {read:boolean}[], 1, 0)).toThrow();
    expect(() => notificationSummary([], 1, 0)).toThrow();
    expect(() => notificationSummary(newest, Infinity, 0)).toThrow();
    expect(() => notificationSummary(newest, 50, NaN)).toThrow();
  });
});
