-- #41: the service API may change business records, whose SECURITY DEFINER
-- triggers append audit events; it must not be able to rewrite that evidence.
-- Database owners retain maintenance/restore capabilities; no existing rows change.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.audit_logs FROM service_role;
REVOKE EXECUTE ON FUNCTION public.log_audit_change() FROM service_role;
