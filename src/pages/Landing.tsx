import { Fragment, useState } from 'react';
import { Link } from 'react-router-dom';
import scientist from '@/assets/hero-scientist.jpg';

const rows=[['CW-001','7.12','800','520','6.1'],['CW-002','7.18','840','546','6.2'],['CW-003','7.26','880','912','6.3'],['CW-004','7.34','920','598','6.4']];
const names=['Sample','pH','EC','TDS','DO'];
const units=['','','µS/cm','mg/L','mg/L'];
const featureData=[
['Sample tracking','Connect the field ID, client, sample matrix and assigned tests to one laboratory record.','M4 3h6M6 3v10a2 2 0 0 0 4 0V3M14 3h6m-5 0v15a2 2 0 0 0 4 0V3M6 9h4m5 3h4'],
['Calculated results','Use recorded measurements to calculate hardness, sodium adsorption ratio and other derived values.','M3 5h18v15H3zM3 10h18M9 10v10m6-10v10M3 15h18'],
['Scientific checks','Flag results that fall outside configured limits or conflict with related measurements.','M2 12h5l3-8 4 16 3-8h5'],
['Technical review','Compare samples in a single worksheet and return individual results with comments for the analyst.','M4 4h16v13H9l-5 4zM8 9h8M8 13h5'],
['QA approval','Assign separate responsibilities for entering, reviewing and approving laboratory results.','M12 2 3 6v5q0 7 9 11 9-4 9-11V6zM8 12l3 3 5-6'],
['Certificates of Analysis','Prepare a client certificate from approved results and retain the record of what was issued.','M5 2h10l4 4v16H5zM14 2v5h5M9 12h6M9 16h6']];
const flow=[['Register the sample','Record the project, sample identifier, collection details and matrix. Assign the tests each sample requires.'],['Enter measurements','Analysts enter results in a worksheet for their department. Units and methods stay visible during entry.'],['Review and approve','Supervisors review the sample set, return individual results with a reason and pass accepted measurements to QA.'],['Release the certificate','After the required approvals, prepare the Certificate of Analysis and retain the issued record.']];
const statuses = ['Sample registered', 'Measurements entered', 'In technical review', 'Certificate issued'];

function ReviewExample() {
  const [[row, col], select] = useState([2, 3]);
  const flagged = row === 2 && col === 3;
  return (
    <section className="wrap section split" id="review">
      <div>
        <div className="eyebrow">Interactive example · Sample data</div>
        <h2>Check a result in context.</h2>
        <p>Select a measurement to see its review status. Compare total dissolved solids (TDS) with electrical conductivity (EC) across four samples from one project.</p>
      </div>
      <div className="mock demo">
        <div className="between mockTop">
          <strong>Review &amp; Approval<small>Coastal water monitoring</small></strong>
          <span className="pill warn">1 flagged result</span>
        </div>
        <div className="scroll">
          <table aria-label="Example water results">
            <thead><tr>{names.map((name,i) => <th key={name} scope="col">{name}<small>{units[i]}</small></th>)}</tr></thead>
            <tbody>{rows.map(([id,...values],i) => (
              <tr key={id}>
                <td>{id}</td>
                {values.map((value,j) => {
                  const active = i === row && j + 1 === col;
                  const alert = i === 2 && j === 2;
                  return <td key={names[j+1]}>
                    <button aria-label={ [id,names[j+1],value,units[j+1],alert ? 'flagged' : ''].join(' ') }
                      aria-pressed={active} className={alert ? 'warn' : ''}
                      onClick={() => select([i,j+1])}>{value}</button>
                  </td>;
                })}
              </tr>
            ))}</tbody>
          </table>
        </div>
        <div className="inspector" aria-live="polite">
          <b>{rows[row][0]} / {names[col]} · {rows[row][col]} {units[col]}</b>
          <p>{flagged ? 'Reviewer note — Check the TDS value against the original worksheet and conductivity reading before release.' : 'Wet chemistry · Awaiting technical review.'}</p>
          <button onClick={() => select([flagged ? 3 : 2, 3])}>{flagged ? 'Compare with CW-004' : 'Show flagged result'} →</button>
        </div>
      </div>
    </section>
  );
}

function Actions() {
  return <div className="flex">
    <Link className="primary" to="/register-lab">Register laboratory ↗</Link>
    <a className="secondary-action" href="#workflow">See how it works ↓</a>
  </div>;
}

export default function Landing() {
  const [step, setStep] = useState(2);
  const [expanded, setExpanded] = useState(true);
  return (
    <div className="people-home">
      <section className="wrap lab">
        <div>
          <div className="eyebrow">Laboratory information management</div>
          <h1>Give your team more time for the science.</h1>
          <p className="lead">LabLogic keeps sample records, calculations and approvals together. Analysts can see what to test next, and reviewers can see exactly what changed.</p>
          <Actions />
        </div>
        <div className="photo">
          <img src={scientist} alt="Laboratory scientist in a white coat and safety glasses" />
          <div className="caption">
            <small>Example workflow · CW-003</small>
            <b>{statuses[step]}</b>
            <div className="dots">{statuses.map((status,i) => <span key={status} className={i <= step ? 'done' : ''} />)}</div>
          </div>
        </div>
      </section>
      <div className="wrap sectors"><span>Laboratory applications</span>Environmental testing <span> / </span><b>Petrochemical analysis</b><span> / </span>Food &amp; beverage</div>
      <section className="wrap section split" id="workflow">
        <div>
          <h2>Follow sample CW-003</h2>
          <p>See how a water sample moves from receipt to the client’s Certificate of Analysis.</p>
          <br /><Link to="/features">Explore all features →</Link>
        </div>
        <div className="steps">
          {flow.map(([title,desc],i) => (
            <Fragment key={title}>
              <button aria-expanded={step === i && expanded} onClick={() => {
                setExpanded(step !== i || !expanded);
                setStep(i);
              }}>
                <span>0{i+1}</span>{title}<span>{step === i && expanded ? '−' : '+'}</span>
              </button>
              {step === i && expanded && <p>{desc} {i === 2 && <a href="#review">Try the review table ↓</a>}</p>}
            </Fragment>
          ))}
        </div>
      </section>
      <ReviewExample />
      <section className="wrap section">
        <h2>One workspace for the whole lab</h2>
        <div className="features">
          {featureData.map(([title,description,path]) => (
            <article key={title}>
              <svg aria-hidden="true" width="28" height="28" fill="none" stroke="currentColor" strokeWidth="1.6" viewBox="0 0 24 24" strokeLinejoin="round" strokeLinecap="round"><path d={path}/></svg>
              <h3>{title}</h3><p>{description}</p>
            </article>
          ))}
        </div>
      </section>
      <section className="wrap closing between"><h2>Bring your lab into LabLogic.</h2><Actions /></section>
    </div>
  );
}
