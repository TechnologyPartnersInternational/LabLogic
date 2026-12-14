import { Link } from 'react-router-dom';
import { ArrowRight, Check } from 'lucide-react';
import { Accordion, AccordionContent, AccordionItem, AccordionTrigger } from '@/components/ui/accordion';

const plans = [
  { name: 'Starter', price: 'Free', period: '', description: 'For laboratories getting started.', features: ['Up to 3 users', '1 department', '100 samples / month', 'Basic COA export', 'Community support'], cta: 'Register laboratory', to: '/register-lab' },
  { name: 'Professional', price: '$149', period: '/ month', description: 'For growing analytical teams.', features: ['Up to 15 users', 'Unlimited departments', 'Unlimited samples', 'Auto-calculations and validation', 'Branded COA export', 'Priority email support'], cta: 'Discuss Professional', to: '/contact' },
  { name: 'Enterprise', price: 'Custom', period: '', description: 'For multi-site and specialized requirements.', features: ['Multi-site requirements', 'Integration and access requirements', 'Migration and training needs', 'Support and deployment arrangements'], cta: 'Discuss Enterprise', to: '/contact' },
];

const faqs = [
  { q: 'Which plan is right for my laboratory?', a: 'Consider your number of users, analytical departments and monthly sample volume. Contact us to discuss the right arrangement.' },
  { q: 'Can I evaluate LabLogic first?', a: 'You can register a laboratory or request a demonstration of the workflow before making a decision.' },
  { q: 'Can I migrate from an existing system?', a: 'Contact us to discuss your current data format, parameter catalogue and migration requirements.' },
  { q: 'What about access controls?', a: 'LabLogic supports laboratory- and department-scoped roles. We can discuss your specific security and operational requirements during a demonstration.' },
];

export default function Pricing() {
  return (
    <>
      <section className="ll-page-hero"><div className="ll-wrap ll-page-heading"><p className="ll-eyebrow">Pricing</p><h1>A plan for the size<br />of your laboratory.</h1><p className="ll-lead">Compare the published plan options and discuss your team’s requirements before choosing.</p></div></section>
      <section className="ll-section"><div className="ll-wrap">
        <div className="ll-plan-grid">{plans.map((p,i) => <article key={p.name} className={'ll-plan'+(i===1?' ll-plan-emphasis':'')}><p className="ll-eyebrow">0{i+1} / {p.name}</p><h2>{p.name}</h2><div className="ll-price">{p.price}<span>{p.period}</span></div><p>{p.description}</p><ul>{p.features.map(f => <li key={f}><Check size={17} aria-hidden="true"/>{f}</li>)}</ul><Link to={p.to} className={'ll-button '+(i===1?'ll-button-primary':'ll-button-secondary')}>{p.cta}<ArrowRight size={16} aria-hidden="true"/></Link></article>)}</div>
        <p className="ll-plan-note">Confirm plan availability, entitlements and commercial terms with the LabLogic team. Registration does not start a paid subscription on this page.</p>
      </div></section>
      <section className="ll-section ll-faq"><div className="ll-wrap ll-faq-grid"><div><p className="ll-eyebrow">Questions</p><h2>Before you choose.</h2><Link className="ll-inline-link" to="/contact">Talk to us <ArrowRight size={16} aria-hidden="true"/></Link></div><Accordion type="single" collapsible>{faqs.map((f,i) => <AccordionItem key={f.q} value={String(i)}><AccordionTrigger className="text-left">{f.q}</AccordionTrigger><AccordionContent>{f.a}</AccordionContent></AccordionItem>)}</Accordion></div></section>
    </>
  );
}
