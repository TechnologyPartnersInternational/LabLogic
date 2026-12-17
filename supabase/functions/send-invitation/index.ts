import { serve } from "https://deno.land/std@0.190.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { Resend } from "https://esm.sh/resend@2.0.0";
import { allowedOrigins, authorizeLabAdmin, corsHeadersFor } from "./auth.ts";
import { buildInvitationMessage, invitationLink, invitationRecipient } from "./message.ts";

const resend = new Resend(Deno.env.get("RESEND_API_KEY"));

const origins = allowedOrigins(Deno.env.get("APP_URL"));

interface InvitationRequest {
  email: string;
  roles: Array<{ role: string; lab_section?: string; department_id?: string }>;
}

const roleLabels: Record<string, string> = {
  wet_chemistry_analyst: 'Analyst', instrumentation_analyst: 'Analyst',
  microbiology_analyst: 'Analyst', analyst: 'Analyst',
  lab_supervisor: 'Lab Supervisor', qa_officer: 'QA Officer', admin: 'Administrator',
};

function generateToken(): string {
  const array = new Uint8Array(32);
  crypto.getRandomValues(array);
  return Array.from(array, byte => byte.toString(16).padStart(2, '0')).join('');
}

async function getDepartmentNames(supabase: ReturnType<typeof createClient>, departmentIds: string[], orgId: string): Promise<Record<string, string>> {
  if (departmentIds.length === 0) return {};
  const { data } = await supabase.from('departments').select('id, name').eq('organization_id', orgId).in('id', departmentIds);
  const map: Record<string, string> = {};
  for (const row of data ?? []) {
    if (row && typeof row.id === 'string' && typeof row.name === 'string') map[row.id] = row.name;
  }
  return map;
}

function formatRolesForEmail(roles: Array<{ role: string; department_id?: string }>, deptNames: Record<string, string>): string {
  return roles.map(r => {
    const label = roleLabels[r.role] || r.role;
    if (r.department_id && deptNames[r.department_id]) return `${label} (${deptNames[r.department_id]})`;
    return label;
  }).join(', ');
}

const handler = async (req: Request): Promise<Response> => {
  const corsHeaders = corsHeadersFor(req.headers.get("Origin"), origins);
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const supabase = createClient(supabaseUrl, supabaseServiceKey);

    const auth = await authorizeLabAdmin(req.headers.get("Authorization"), {
      async getUserId(authHeader) {
        const supabaseAuth = createClient(supabaseUrl, supabaseAnonKey, { global: { headers: { Authorization: authHeader } } });
        const { data: { user }, error } = await supabaseAuth.auth.getUser();
        return error || !user ? null : user.id;
      },
      async getUserOrgId(userId) {
        const { data } = await supabase.from('profiles').select('organization_id').eq('id', userId).maybeSingle();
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

    const { data: orgData } = await supabase.from('organizations').select('slug, name').eq('id', orgId).single();

    const request: InvitationRequest = await req.json();
    const email = invitationRecipient(request.email);
    const roles = request.roles;
    if (!email || !Array.isArray(roles) || roles.length === 0) {
      return new Response(JSON.stringify({ error: "Email and at least one role are required" }), { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }

    const invitationToken = generateToken();
    const deptIds = roles.filter(r => r.department_id).map(r => r.department_id!);
    const deptNames = await getDepartmentNames(supabase, deptIds, orgId);
    const signupUrl = invitationLink(Deno.env.get('APP_URL'), orgData?.slug || 'lab', invitationToken);
    const message = buildInvitationMessage(email, orgData?.name || 'the laboratory', formatRolesForEmail(roles, deptNames), signupUrl);

    const { data: invitation, error: insertError } = await supabase
      .from('pending_invitations')
      .insert({
        email,
        token: invitationToken,
        roles,
        invited_by: userId,
        organization_id: orgId,
      })
      .select()
      .single();

    if (insertError) {
      return new Response(JSON.stringify({ error: "Could not create the invitation. Refresh and try again." }), { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }

    const emailResponse = await resend.emails.send(message);

    if (emailResponse.error) {
      await supabase.from('pending_invitations').delete().eq('id', invitation.id);
      return new Response(JSON.stringify({ error: "Could not send the invitation email. Check the recipient and try again." }), { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }

    return new Response(JSON.stringify({ success: true, message: "Invitation sent successfully", invitation_id: invitation.id }), { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } });
  } catch (error: unknown) {
    console.error("Invitation operation failed", error instanceof Error ? error.name : "Unknown error");
    return new Response(JSON.stringify({ error: "Could not complete the invitation. Check pending invitations before retrying." }), { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } });
  }
};

serve(handler);
