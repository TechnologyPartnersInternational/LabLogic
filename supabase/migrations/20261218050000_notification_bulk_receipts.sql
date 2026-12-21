-- #8 DASH-06: distinguish a confirmed empty inbox from an unauthorized no-op.
-- Keep caller privileges and recipient RLS; do not rewrite evidence or delete rows.
CREATE FUNCTION public.update_notification_inbox_for_actor(
 _expected_actor uuid, _expected_lab uuid, _action text
) RETURNS bigint LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $$
DECLARE changed bigint;
BEGIN
 IF auth.uid() IS NULL OR _expected_actor IS NULL OR _expected_lab IS NULL
    OR auth.uid() IS DISTINCT FROM _expected_actor
    OR public.get_my_org_id() IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Current laboratory session required' USING ERRCODE='42501';
 END IF;
 IF _action='mark_read' THEN
   UPDATE public.notifications SET read=true
    WHERE user_id=_expected_actor AND organization_id=_expected_lab
      AND NOT dismissed AND NOT read;
 ELSIF _action='dismiss' THEN
   UPDATE public.notifications SET dismissed=true
    WHERE user_id=_expected_actor AND organization_id=_expected_lab AND NOT dismissed;
 ELSE
   RAISE EXCEPTION 'Unsupported inbox action' USING ERRCODE='22023';
 END IF;
 GET DIAGNOSTICS changed=ROW_COUNT;
 RETURN changed;
END;
$$;
REVOKE ALL ON FUNCTION public.update_notification_inbox_for_actor(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.update_notification_inbox_for_actor(uuid,uuid,text) TO authenticated;
