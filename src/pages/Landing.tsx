import { Link } from 'react-router-dom';
import { ArrowRight, ArrowUpRight, Check, ClipboardCheck, FileCheck, FlaskConical, Layers, ShieldCheck, TestTubes } from 'lucide-react';
import { useState } from 'react';

const departments = ['Wet chemistry', 'Instrumentation', 'Microbiology'] as const;
const examples = {
  'Wet chemistry': [
    { name: 'Calcium', value: '50.0 mg/L', state: 'Approved' },
    { name: 'Magnesium', value: '12.0 mg/L', state: 'Approved' },
    { name: 'Total hardness (calculated)', value: '174.3 mg/L as CaCO₃', state: 'In review' },
  ],
  Instrumentation: [
    { name: 'Lead', value: '0.005 mg/L', state: 'Approved' },
    { name: 'Zinc', value: '0.120 mg/L', state: 'In review' },
    { name: 'Copper', value: '—', state: 'Draft' },
  ],
  Microbiology: [
    { name: 'Total coliforms', value: '12 CFU/100 mL', state: 'In review' },
    { name: 'E. coli', value: 'Not detected', state: 'Approved' },
    { name: 'Heterotrophic plate count', value: '—', state: 'Draft' },
  ],
};

function WorkflowPreview() {
  const [department, setDepartment] = useState<typeof departments[number]>('Wet chemistry');
  return (
    <figure className="ll-preview" aria-label="Illustrative laboratory workspace">
      <div className="ll-preview-top"><span><span className="ll-demo-dot" /> Workspace / Example project</span><span>Illustrative data</span></div>
      <div className="ll-preview-body">
        <div className="ll-preview-heading">
          <div><p className="ll-eyebrow">Project LL-DEMO</p><h2>Water quality assessment</h2></div>
          <span className="ll-pill">In progress</span>
        </div>
        <div className="ll-preview-stats">
          <div><span>Samples</span><strong>06</strong></div>
          <div><span>In review</span><strong>04</strong></div>
          <div><span>Approved results</span><strong>18</strong></div>
        </div>
        <div className="ll-preview-tabs" aria-label="Example departments">
          {departments.map(d => <button key={d} type="button" aria-pressed={department === d} onClick={() => setDepartment(d)}>{d}</button>)}
        </div>
        <div className="ll-table-wrap">
          <table className="ll-demo-table"><thead><tr><th scope="col">Parameter</th><th scope="col">Result</th><th scope="col">Status</th></tr></thead>
            <tbody>{examples[department].map(row => <tr key={row.name}><th scope="row">{row.name}</th><td>{row.value}</td><td><span className={'ll-status '+ (row.state === 'Approved' ? 'approved' : row.state === 'In review' ? 'review' : '')}>{row.state === 'Approved' && <Check size={12} aria-hidden="true" />}{row.state}</span></td></tr>)}</tbody>
          </table>
        </div>
        <div className="ll-preview-bottom"><ShieldCheck size={16} aria-hidden="true" /><span>Department review → independent QA → release</span></div>
      </div>
      <figcaption>Interactive illustration of the laboratory workflow. Not live laboratory data.</figcaption>
    </figure>
  );
}

const stages = [
  { n: '01', icon: TestTubes, title: 'Register', text: 'Create projects, identify samples and assign the required analytical tests.' },
  { n: '02', icon: FlaskConical, title: 'Analyse', text: 'Enter or import results using parameter, method and matrix configurations.' },
  { n: '03', icon: ClipboardCheck, title: 'Review', text: 'Send results through departmental review and independent QA approval.' },
  { n: '04', icon: FileCheck, title: 'Report', text: 'Release approved results and retain issued Certificates of Analysis.' },
];

export default function Landing() {
  return (
    <>
      <section className="ll-hero">
        <div className="ll-wrap ll-hero-grid">
          <div className="ll-hero-copy">
            <p className="ll-eyebrow"><span className="ll-line" /> Laboratory information management</p>
            <h1>From sample receipt<br className="ll-desktop-break" /> to <em>results you can trace.</em></h1>
            <p className="ll-lead">Manage sample registration, analytical results, quality review and client reporting in one connected laboratory workspace.</p>
            <div className="ll-actions"><Link to="/register-lab" className="ll-button ll-button-primary">Register your laboratory <ArrowUpRight size={18} aria-hidden="true" /></Link><Link to="/contact" className="ll-button ll-button-secondary">Request a demo <ArrowRight size={17} aria-hidden="true" /></Link></div>
            <div className="ll-hero-note"><span>For laboratory managers, analysts and QA teams.</span></div>
          </div>
          <WorkflowPreview />
        </div>
      </section>

      <section className="ll-section ll-workflow">
        <div className="ll-wrap">
          <div className="ll-section-heading"><div><p className="ll-eyebrow">A connected process</p><h2>One workflow.<br />Every analytical stage.</h2></div><p>Keep projects, samples, results and approval records linked from intake to reporting.</p></div>
          <div className="ll-stage-grid">{stages.map(s => <article key={s.n}><div className="ll-stage-top"><s.icon size={26} strokeWidth={1.5} aria-hidden="true" /><span>{s.n}</span></div><h3>{s.title}</h3><p>{s.text}</p></article>)}</div>
        </div>
      </section>

      <section className="ll-section ll-capabilities">
        <div className="ll-wrap ll-capability-grid">
          <div><p className="ll-eyebrow">Built around the laboratory</p><h2>Scientific work needs more than a spreadsheet.</h2><p className="ll-lead">Define the methods, matrices and parameters that govern your measurements, and follow each result through review and reporting.</p><Link to="/features" className="ll-inline-link">Explore the capabilities <ArrowRight size={17} aria-hidden="true" /></Link></div>
          <div className="ll-capability-list">
            <article><Layers aria-hidden="true" /><div><h3>Department-specific work</h3><p>Organize wet chemistry, instrumentation and microbiology within the same project.</p></div></article>
            <article><FlaskConical aria-hidden="true" /><div><h3>Scientific calculations</h3><p>Keep measured and derived values distinct; review supported calculations with their analytical context.</p></div></article>
            <article><ShieldCheck aria-hidden="true" /><div><h3>Review and traceability</h3><p>Department permissions, controlled corrections and approval history support accountable reporting.</p></div></article>
            <article><FileCheck aria-hidden="true" /><div><h3>Certificates and records</h3><p>Retain issued PDF certificates and associated analytical evidence for retrieval.</p></div></article>
          </div>
        </div>
      </section>

      <section className="ll-section"><div className="ll-wrap ll-final">
        <div><p className="ll-eyebrow">Let’s discuss your laboratory</p><h2>See LabLogic in your workflow.</h2><p>Tell us about your sample volumes, analytical disciplines and reporting requirements.</p></div>
        <Link to="/contact" className="ll-button ll-button-light">Request a demonstration <ArrowUpRight size={18} aria-hidden="true" /></Link>
      </div></section>
    </>
  );
}
