import {describe, expect, it} from 'vitest';
import {buildInvitationMessage, invitationLink, invitationRecipient} from '../../supabase/functions/send-invitation/message';

describe('invitation output encoding (#44 SEC-10)', () => {
  it('renders laboratory and department markup as literal text and keeps sender/recipient fixed', () => {
    const name = '<script>alert("lab")</script>\r\nBcc: forged@example.test';
    const roles = '<img src=x onerror=alert(1)> & "QA"';
    const url = invitationLink('https://lablogic.example/app/', 'lab-a', 'tok&"quoted');
    const m = buildInvitationMessage('analyst@example.test', name, roles, url);
    expect(m.from).toBe('LabLogic <noreply@tpinigeria.com>');
    expect(m.to).toEqual(['analyst@example.test']);
    expect(m.subject).not.toMatch(/[\r\n]/);
    expect(m.html).not.toContain('<script>');
    expect(m.html).not.toContain('<img src=x');
    expect(m.html).toContain('&lt;script&gt;alert(&quot;lab&quot;)&lt;/script&gt;');
    expect(m.html).toContain('&lt;img src=x onerror=alert(1)&gt; &amp; &quot;QA&quot;');
    expect(m.html).toContain('href="' + url + '"');
    expect(m.text).toContain(name);
    expect(m.text).toContain(roles);
  });
  it('preserves one encoded laboratory path segment and the original token', () => {
    const url = new URL(invitationLink('https://lablogic.example/app/', 'lab/?a="b"', 'token&other=x'));
    expect(url.origin).toBe('https://lablogic.example');
    expect(url.pathname).toBe('/app/join/lab%2F%3Fa%3D%22b%22');
    expect(Array.from(url.searchParams.entries())).toEqual([['token', 'token&other=x']]);
    expect(invitationLink(undefined,'lab','token')).toBe('https://envirolab.vercel.app/join/lab?token=token');
  });
  it.each(['javascript:alert(1)','http://untrusted.example','https://user@lablogic.example','https://lablogic.example/?other=1','https://lablogic.example/#fragment'])('rejects unsafe application URL %s', (appUrl) => {
    expect(() => invitationLink(appUrl,'lab','token')).toThrow();
  });
  it('accepts local development and rejects traversal slugs', () => {
    expect(invitationLink('http://localhost:8080','lab','token')).toBe('http://localhost:8080/join/lab?token=token');
    expect(() => invitationLink(undefined,'..','token')).toThrow();
  });
  it('requires a single recipient and rejects address-list/header injection', () => {
    expect(invitationRecipient(' Analyst@Example.test ')).toBe('analyst@example.test');
    for (const value of ['one@example.test,two@example.test','one@example.test\r\nBcc: two@example.test','Name <one@example.test>','one@example.test;two@example.test',42,null])
      expect(invitationRecipient(value)).toBeNull();
  });
});
