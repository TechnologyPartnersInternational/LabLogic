import { Link } from 'react-router-dom';
import logo from '@/assets/lablogic-logo-transparent.png';

export function PublicFooter() {
  return (
    <footer className="ll-footer">
      <div className="ll-wrap">
        <div className="ll-footer-grid">
          <div>
            <Link to="/landing" aria-label="LabLogic home"><img src={logo} alt="LabLogic" width={180} height={68} className="ll-logo" /></Link>
            <p>Laboratory information management, from sample receipt to authorized analytical reports.</p>
          </div>
          <div><h3>Explore</h3><Link to="/landing">Overview</Link><Link to="/features">Features</Link><Link to="/pricing">Pricing</Link></div>
          <div><h3>Get in touch</h3><Link to="/contact">Contact and demonstrations</Link><Link to="/auth">Sign in</Link><Link to="/register-lab">Register a laboratory</Link></div>
        </div>
        <div className="ll-footer-bottom"><span>© {new Date().getFullYear()} LabLogic</span><span>Designed for laboratory workflows.</span></div>
      </div>
    </footer>
  );
}
