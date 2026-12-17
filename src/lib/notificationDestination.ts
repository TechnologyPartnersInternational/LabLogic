import { canAccessRoute, type AccessRoles } from './accessPolicy';

/** Only known workflow destinations are accepted; old notices can outlive a role.
 * Never interpret persisted text as a URL or an arbitrary dynamic route. */
const workflowRoutes = new Set(['/results', '/review', '/reports', '/validations', '/completed']);
export function notificationDestination(link: string | null, roles: AccessRoles): string | null {
  if (!link) return null;
  return workflowRoutes.has(link) && canAccessRoute(link, roles) ? link : '/results';
}
