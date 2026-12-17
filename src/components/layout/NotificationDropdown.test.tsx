import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { MemoryRouter, useLocation } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { NotificationDropdown } from './NotificationDropdown';
const mock = vi.hoisted(() => ({
  mark:vi.fn(), dismiss:vi.fn(), markAll:vi.fn(), clear:vi.fn(), refetch:vi.fn(),
  roles:{isAdmin:false,isLabSupervisor:false,isQaOfficer:false},
  notice:{id:'n1',user_id:'actor',title:'Result awaiting review',message:'Synthetic result',
    type:'info',read:false,dismissed:false,source_user_id:null,entity_type:'result',entity_id:'r1',
    link:'/review' as string|null,created_at:'2026-12-17T00:00:00Z'},
}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>mock.roles}));
vi.mock('@/hooks/useNotifications',()=>({useNotifications:()=>({
  notifications:[mock.notice],unreadCount:1,totalCount:1,isLoading:false,isError:false,
  markAsRead:mock.mark,dismissNotification:mock.dismiss,markAllAsRead:mock.markAll,
  clearAll:mock.clear,refetch:mock.refetch,
})}));
function Location(){return <output aria-label="Current route">{useLocation().pathname}</output>;}
function openInbox(){
  render(<MemoryRouter><NotificationDropdown/><Location/></MemoryRouter>);
  fireEvent.click(screen.getByRole('button',{name:'Notifications (1 unread)'}));
  return screen.getByRole('button',{name:'Result awaiting review (unread)'});
}
describe('notification inbox interactions',()=>{
  beforeEach(()=>{vi.clearAllMocks();mock.roles.isLabSupervisor=false;mock.notice.link='/review';});
  afterEach(cleanup);
  it('opens a stale reviewer notification on an allowed route for the analyst',()=>{
    const item=openInbox();
    expect(item.tagName).toBe('BUTTON');
    fireEvent.click(item);
    expect(mock.mark).toHaveBeenCalledWith('n1');
    expect(screen.getByLabelText('Current route')).toHaveTextContent('/results');
  });
  it('opens the review route for an assigned supervisor',()=>{
    mock.roles.isLabSupervisor=true;
    fireEvent.click(openInbox());
    expect(screen.getByLabelText('Current route')).toHaveTextContent('/review');
  });
  it('dismisses without marking read or navigating',()=>{
    openInbox();
    fireEvent.click(screen.getByRole('button',{name:'Dismiss notification'}));
    expect(mock.dismiss).toHaveBeenCalledWith('n1');
    expect(mock.mark).not.toHaveBeenCalled();
    expect(screen.getByLabelText('Current route')).toHaveTextContent('/');
  });
  it('marks a linkless notice read without navigating and supports bulk actions',()=>{
    mock.notice.link=null;
    fireEvent.click(openInbox());
    expect(mock.mark).toHaveBeenCalledWith('n1');
    expect(screen.getByLabelText('Current route')).toHaveTextContent('/');
    fireEvent.click(screen.getByRole('button',{name:'Mark all read'}));
    fireEvent.click(screen.getByRole('button',{name:'Clear all'}));
    expect(mock.markAll).toHaveBeenCalledOnce();
    expect(mock.clear).toHaveBeenCalledOnce();
  });
});
