import { serve } from "https://deno.land/std@0.190.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { Resend } from "https://esm.sh/resend@2.0.0";
import { allowedOrigins, authorizeLabAdmin, corsHeadersFor } from "./auth.ts";
import { buildInvitationMessage, invitationLink } from "./message.ts";
import { prepareInvitation, deliverInvitation } from "./request.ts";

const resend = new Resend(Deno.env.get("RESEND_API_KEY"));

const origins = allowedOrigins(Deno.env.get("APP_URL"));

function generateToken(): string {
  const array = new Uint8Array(32);
  crypto.getRandomValues(array);
  return Array.from(array, byte => byte.toString(16).padStart(2, '0')).join('');
}

const handler = async (req: Request): Promise<Response> => {
  const corsHeaders = corsHeadersFor(req.headers.get("Origin"), origins);
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  const respond = (body: object, status: number) => new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
  if (req.method !== "POST") return respond({ error: "Use POST to send an invitation." }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const supabase = createClient(supabaseUrl, supabaseServiceKey);
    const authHeader = req.headers.get("Authorization");
    const caller = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: authHeader ?? "" } },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const auth = await authorizeLabAdmin(authHeader, {
      async getUserId() {
        const { data: { user }, error } = await caller.auth.getUser();
        return error || !user ? null : user.id;
      },
      async getUserOrgId(userId) {
        const { data } = await supabase.from('profiles').select('organization_id').eq('id', userId).is('deactivated_at', null).maybeSingle();
        return data?.organization_id ?? null;
      },
      async isOrgAdmin(userId, orgId) {
        const { data } = await supabase.from('user_roles').select('id')
          .eq('user_id', userId).eq('role', 'admin').eq('organization_id', orgId).limit(1);
        return (data?.length ?? 0) > 0;
      },
    });
    if (!auth.ok) {
      return new Response(JSON.stringify({ error: auth.error }), { status: auth.status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }
    const { userId, orgId } = auth;

    let body: unknown;
    try { body = await req.json(); }
    catch { return respond({ error: "Invalid invitation request. Review the form." }, 400); }
    const prepared = await prepareInvitation(body, { userId, orgId }, async ids => {
      const { data, error } = await caller.from('departments')
        .select('id, name, slug, is_active, organization_id')
        .eq('organization_id', orgId).eq('is_active', true).in('id', ids);
      if (error || !data) throw new Error('Department lookup failed');
      return data;
    });
    if (!prepared.ok) return respond({ error: prepared.error }, prepared.status);
    const { data: orgData, error: orgError } = await caller.from('organizations').select('slug, name').eq('id', orgId).single();
    if (orgError || !orgData?.slug || !orgData?.name)
      return respond({ error: "Laboratory details are unavailable. Refresh and try again." }, 403);
    const invitationToken = generateToken();
    const signupUrl = invitationLink(Deno.env.get('APP_URL'), orgData.slug, invitationToken);
    const message = buildInvitationMessage(prepared.email, orgData.name, prepared.rolesDisplay, signupUrl);

    const delivery = await deliverInvitation({
      // Use the authenticated caller, not the service-role client: RLS checks
      // current laboratory and administrator permissions at insertion.
      async reserve() {
        const { data, error } = await caller.from('pending_invitations').insert({
          email: prepared.email, token: invitationToken, roles: prepared.roles,
          invited_by: userId, organization_id: orgId,
        }).select('id').single();
        return !error && typeof data?.id === 'string' ? data.id : null;
      },
      async send() {
        const result = await resend.emails.send(message);
        if (result.error) return 'refused';
        return result.data?.id ? 'confirmed' : 'unknown';
      },
      async cancelPending(id) {
        const { data, error } = await supabase.from('pending_invitations').delete()
          .eq('id', id).eq('organization_id', orgId).is('accepted_at', null).select('id');
        return !error && data?.length === 1;
      },
    });
    if (!delivery.ok) return respond({ error: delivery.error }, 500);
    return respond({ success: true, message: "Invitation sent successfully", invitation_id: delivery.invitation_id }, 200);
  } catch (error: unknown) {
    console.error("Invitation operation failed", error instanceof Error ? error.name : "Unknown error");
    return new Response(JSON.stringify({ error: "Could not complete the invitation. Check pending invitations before retrying." }), { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } });
  }
};

serve(handler);
