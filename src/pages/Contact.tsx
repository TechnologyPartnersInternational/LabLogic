import { useState, type FormEvent } from 'react';
import { ArrowUpRight, Mail } from 'lucide-react';

export default function Contact() {
  const [draft, setDraft] = useState('');
  function prepare(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = new FormData(e.currentTarget);
    const body = ['Name: '+String(form.get('name')??''), 'Email: '+String(form.get('email')??''), 'Laboratory: '+String(form.get('lab')??''), '', String(form.get('message')??'')].join('\n');
    setDraft('mailto:hello@lablogic.app?subject='+encodeURIComponent('LabLogic enquiry')+'&body='+encodeURIComponent(body));
  }
  return (
    <section className="ll-section ll-contact"><div className="ll-wrap ll-contact-grid">
      <div className="ll-page-heading"><p className="ll-eyebrow">Contact</p><h1>Let’s discuss<br />your laboratory.</h1><p className="ll-lead">Tell us what you analyse, how your team works and what you need from your laboratory information management system.</p><div className="ll-contact-address"><Mail size={20} aria-hidden="true" /><div><strong>Email</strong><a href="mailto:hello@lablogic.app">hello@lablogic.app</a></div></div></div>
      <div className="ll-form-panel"><h2>Request a demonstration</h2><p>Prepare an enquiry to send through your email application.</p>
        <form onSubmit={prepare} onChange={() => setDraft('')}>
          <div className="ll-form-fields"><label htmlFor="contact-name">Full name</label><input id="contact-name" name="name" autoComplete="name" required maxLength={120}/><label htmlFor="contact-email">Work email</label><input id="contact-email" name="email" type="email" autoComplete="email" required maxLength={254}/><label htmlFor="contact-lab">Laboratory / organization</label><input id="contact-lab" name="lab" autoComplete="organization" maxLength={180}/><label htmlFor="contact-message">How can we help?</label><textarea id="contact-message" name="message" rows={5} required maxLength={1500}/></div>
          <button type="submit" className="ll-button ll-button-primary">Prepare email <ArrowUpRight size={18} aria-hidden="true"/></button>
        </form>
        {draft && <div className="ll-draft" role="status"><p>Your enquiry is prepared, but has not been sent.</p><a href={draft} className="ll-inline-link">Open email draft <ArrowUpRight size={17} aria-hidden="true"/></a></div>}
      </div>
    </div></section>
  );
}
