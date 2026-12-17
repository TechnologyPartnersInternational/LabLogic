// Dynamic laboratory and role strings are untrusted in email HTML and headers.
export function escapeInvitationHtml(value: string): string {
  const entities: Record<string, string> = {
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  };
  return value.replace(/[&<>"']/g, char => entities[char]);
}

function isHeaderControl(char: string): boolean {
  const code = char.charCodeAt(0);
  return code < 32 || code === 127 || code === 0x2028 || code === 0x2029;
}

export function invitationRecipient(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  if (Array.from(value).some(isHeaderControl)) return null;
  const email = value.trim().toLowerCase();
  // This input denotes one recipient, not an address list or a display-name header.
  return /^[^\s@,;<>]+@[^\s@,;<>]+$/.test(email) ? email : null;
}

export function invitationLink(appUrl: string | undefined, slug: string, token: string): string {
  const base = new URL(appUrl || 'https://envirolab.vercel.app/');
  const local = base.hostname === 'localhost' || base.hostname === '127.0.0.1' || base.hostname === '[::1]';
  if ((base.protocol !== 'https:' && !(base.protocol === 'http:' && local)) ||
      base.username || base.password || base.search || base.hash)
    throw new Error('Invitation application URL is invalid.');
  if (!slug || slug === '.' || slug === '..') throw new Error('Invitation laboratory slug is invalid.');
  base.pathname = base.pathname.replace(/\/+$/, '') + '/join/' + encodeURIComponent(slug);
  base.searchParams.set('token', token);
  return base.toString();
}

export function buildInvitationMessage(email: string, orgName: string, rolesDisplay: string, signupUrl: string) {
  const orgHtml = escapeInvitationHtml(orgName);
  const rolesHtml = escapeInvitationHtml(rolesDisplay);
  const urlHtml = escapeInvitationHtml(signupUrl);
  const headerName = Array.from(orgName, char => isHeaderControl(char) ? ' ' : char).join('').trim();
  return {
    from: 'LabLogic <noreply@tpinigeria.com>',
    to: [email],
    subject: "You've been invited to join " + (headerName || 'the laboratory'),
    text: 'You have been invited to join ' + orgName + ' as a lab staff member.\nAssigned roles: ' + rolesDisplay + '\nAccept invitation: ' + signupUrl + '\nThis invitation expires in 7 days.',
    html: `<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"></head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="text-align: center; margin-bottom: 30px;">
    <h1 style="color: #2563eb; margin: 0;">${orgHtml}</h1>
    <p style="color: #666; margin-top: 5px;">Laboratory Information Management</p>
  </div>
  <div style="background-color: #f8fafc; border-radius: 8px; padding: 30px; margin-bottom: 20px;">
    <h2 style="margin-top: 0; color: #1e293b;">You've Been Invited!</h2>
    <p>You have been invited to join <strong>${orgHtml}</strong> as a lab staff member.</p>
    <div style="background-color: #e0f2fe; border-radius: 6px; padding: 15px; margin: 20px 0;">
      <strong style="color: #0369a1;">Your assigned role(s):</strong>
      <p style="margin: 5px 0 0 0; color: #0c4a6e;">${rolesHtml}</p>
    </div>
    <p>Click the button below to create your account and get started:</p>
    <div style="text-align: center; margin: 30px 0;">
      <a href="${urlHtml}" style="display: inline-block; background-color: #2563eb; color: white; text-decoration: none; padding: 14px 28px; border-radius: 6px; font-weight: 600;">Accept Invitation & Sign Up</a>
    </div>
    <p style="font-size: 14px; color: #64748b;">If the button doesn't work, copy and paste this link:<br><a href="${urlHtml}" style="color: #2563eb; word-break: break-all;">${urlHtml}</a></p>
  </div>
  <div style="text-align: center; font-size: 12px; color: #94a3b8;">
    <p>This invitation will expire in 7 days.</p>
    <p>If you didn't expect this, you can safely ignore this email.</p>
  </div>
</body></html>`,
  };
}
