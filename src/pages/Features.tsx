import { Link } from 'react-router-dom';
import { ArrowRight, ClipboardList, Calculator, Database, FileCheck, Layers, ShieldCheck, TestTubes, Users } from 'lucide-react';

const features = [
  { icon: TestTubes, title: 'Sample and project management', text: 'Connect each sample to its project, matrix and planned analytical tests.', bullets: ['Batch registration and sample identifiers', 'Matrix-specific test assignment', 'Project and sample progress'] },
  { icon: ClipboardList, title: 'Analytical results entry', text: 'Work in department-based grids with configured parameters and reporting units.', bullets: ['Excel templates and atomic draft saving', 'Non-detect, MDL and LOQ handling', 'Result entry and submission safeguards'] },
  { icon: Calculator, title: 'Scientific calculations', text: 'Distinguish measured and derived results, with supported calculations carried into review.', bullets: ['Hardness and selected nitrogen and solids calculations', 'Matrix and unit context', 'Calculation provenance and source correction handling'] },
  { icon: ShieldCheck, title: 'Quality control and review', text: 'Bring departmental review and independent QA into the analytical process.', bullets: ['Selective review and rejection', 'QC sample and comparison evidence', 'Reasoned pre-release corrections'] },
  { icon: FileCheck, title: 'Certificates and reporting', text: 'Issue and retain approved analytical reports with recorded authorization.', bullets: ['Branded working exports and issued PDFs', 'Approval-time analytical metadata', 'Certificate numbering and version retrieval'] },
  { icon: Users, title: 'Roles and access', text: 'Assign access based on laboratory responsibilities.', bullets: ['Laboratory and department boundaries', 'Analyst, supervisor, QA and administrator roles', 'Invitation and session controls'] },
  { icon: Layers, title: 'Department workflows', text: 'Coordinate projects across distinct analytical disciplines.', bullets: ['Wet chemistry, instrumentation and microbiology', 'Configurable departments and queues', 'Cross-department progress'] },
  { icon: Database, title: 'Configuration and records', text: 'Maintain laboratory-specific methods, matrices and reporting settings.', bullets: ['Parameter libraries and method references', 'Calculation and validation configuration', 'Audit history and archive export'] },
];

export default function Features() {
  return (
    <>
      <section className="ll-page-hero"><div className="ll-wrap ll-page-heading"><p className="ll-eyebrow">Product capabilities</p><h1>Built for the work<br />behind every result.</h1><p className="ll-lead">Explore the tools that connect sample management, scientific analysis, quality review and laboratory reporting.</p><Link to="/contact" className="ll-button ll-button-primary">Request a demo <ArrowRight size={17} aria-hidden="true" /></Link></div></section>
      <section className="ll-section"><div className="ll-wrap ll-feature-grid">
        {features.map((f,i) => <article key={f.title} className="ll-feature"><div className="ll-stage-top"><f.icon size={26} strokeWidth={1.5} aria-hidden="true" /><span>{String(i+1).padStart(2,'0')}</span></div><h2>{f.title}</h2><p>{f.text}</p><ul>{f.bullets.map(b => <li key={b}>{b}</li>)}</ul></article>)}
      </div></section>
      <section className="ll-section"><div className="ll-wrap ll-final"><div><p className="ll-eyebrow">Your laboratory, your methods</p><h2>Explore the workflow in a demonstration.</h2></div><Link to="/contact" className="ll-button ll-button-light">Request a demo <ArrowRight size={17} aria-hidden="true" /></Link></div></section>
    </>
  );
}
