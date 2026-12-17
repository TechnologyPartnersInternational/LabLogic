import { describe, expect, it } from 'vitest';
import { notificationDestination } from './notificationDestination';
const analyst = {isAdmin:false,isLabSupervisor:false,isQaOfficer:false};
const qa = {...analyst,isQaOfficer:true};
const supervisor = {...analyst,isLabSupervisor:true};
const admin = {...analyst,isAdmin:true};
describe('notification destination after role changes', () => {
  it.each([analyst,qa,supervisor,admin])('allows results for every workflow role', roles => {
    expect(notificationDestination('/results',roles)).toBe('/results');
    expect(notificationDestination(null,roles)).toBeNull();
  });
  it.each(['/review','/reports','/validations','/completed'])('redirects stale analyst notice %s to results', link => {
    expect(notificationDestination(link,analyst)).toBe('/results');
  });
  it('retains the correct assigned reviewer and QA destinations', () => {
    expect(notificationDestination('/review',supervisor)).toBe('/review');
    expect(notificationDestination('/reports',admin)).toBe('/reports');
    expect(notificationDestination('/completed',admin)).toBe('/completed');
    expect(notificationDestination('/completed',qa)).toBe('/completed');
    expect(notificationDestination('/validations',qa)).toBe('/validations');
    expect(notificationDestination('/validations',supervisor)).toBe('/results');
  });
  it.each(['https://example.test','//example.test','/results/..','/admin/users','/review?next=/admin/users'])('does not navigate to unsupported persisted link %s', link => {
    expect(notificationDestination(link,admin)).toBe('/results');
  });
});
