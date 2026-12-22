import { describe, expect, it } from 'vitest';
import { buildContactDraft, prepareContactEnquiry } from './contactDraft';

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

describe('contact enquiry validation and manual-copy fallback', () => {
  const fields={name:'Synthetic Analyst',email:'analyst@example.test',lab:'Synthetic Lab',message:'Demo please &bcc=other@example.test'};
  it('refuses blank trimmed name or message and invalid email', () => {
    expect(prepareContactEnquiry({...fields,name:'  '})).toMatchObject({ok:false});
    expect(prepareContactEnquiry({...fields,message:' \r\n '})).toMatchObject({ok:false});
    expect(prepareContactEnquiry({...fields,email:'invalid'})).toMatchObject({ok:false});
  });
  it('retains the full body for long Unicode drafts without a fragile mailto', () => {
    const result=prepareContactEnquiry({...fields,message:'µ'.repeat(2000)});
    expect(result.ok).toBe(true);
    if(!result.ok) throw Error('Expected a prepared message');
    expect(result.url).toBeNull();
    expect(result.body.endsWith('µ'.repeat(2000))).toBe(true);
  });
  it('does not crash on malformed pasted Unicode', () => {
    const result=prepareContactEnquiry({...fields,message:'\ud800'});
    expect(result).toMatchObject({ok:true,url:null});
    if(result.ok) expect(result.body.endsWith('\ud800')).toBe(true);
  });
});
