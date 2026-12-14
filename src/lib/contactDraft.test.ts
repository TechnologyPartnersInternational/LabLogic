import { describe, expect, it } from 'vitest';
import { buildContactDraft } from './contactDraft';

describe('public contact draft', () => {
  it('uses the existing fixed contact address and retains all fields in the draft body', () => {
    const uri = new URL(buildContactDraft({ name: 'Synthetic Analyst', email: 'analyst@example.test', lab: 'Synthetic Lab', message: 'Please arrange a demonstration.\nThank you.' }));
    expect(uri.protocol).toBe('mailto:');
    expect(uri.pathname).toBe('hello@lablogic.app');
    expect(uri.searchParams.get('subject')).toBe('LabLogic enquiry');
    expect(uri.searchParams.get('body')).toBe('Name: Synthetic Analyst\r\nEmail: analyst@example.test\r\nLaboratory: Synthetic Lab\r\n\r\nPlease arrange a demonstration.\r\nThank you.');
  });
  it('does not allow form fields to introduce additional recipient or subject parameters', () => {
    const uri = new URL(buildContactDraft({ name: 'A&bcc=other@example.test', email: 'test@example.test', lab: 'A?subject=other', message: 'First line\rBcc: test@example.test\n&body=overwritten' }));
    expect(Array.from(uri.searchParams.keys())).toEqual(['subject', 'body']);
    expect(uri.pathname).toBe('hello@lablogic.app');
    expect(uri.searchParams.get('body')).toContain('&body=overwritten');
    expect(uri.searchParams.get('body')).toContain('First line\r\nBcc:');
  });
});
