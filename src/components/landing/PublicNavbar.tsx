import { useState } from 'react';
import { Link, NavLink, useLocation } from 'react-router-dom';
import { ArrowUpRight, Menu, X } from 'lucide-react';
import logo from '@/assets/lablogic-logo-transparent.png';

const links = [
  { label: 'Overview', to: '/landing' },
  { label: 'Features', to: '/features' },
  { label: 'Pricing', to: '/pricing' },
  { label: 'Contact', to: '/contact' },
];

export function PublicNavbar() {
  const location = useLocation();
  return <Navigation key={location.pathname} />;
}

function Navigation() {
  const [open, setOpen] = useState(false);
  return (
    <header className="ll-header">
      <div className="ll-wrap ll-nav">
        <Link to="/landing" aria-label="LabLogic home" className="ll-brand">
          <img src={logo} alt="LabLogic" width={180} height={68} className="ll-logo" />
        </Link>
        <button type="button" className="ll-mobile-toggle" aria-label={open ? 'Close menu' : 'Open menu'} aria-expanded={open} aria-controls="public-navigation" onClick={() => setOpen(v => !v)}>
          {open ? <X size={22} /> : <Menu size={22} />}
        </button>
        <nav id="public-navigation" aria-label="Main navigation" className={open ? 'll-nav-links is-open' : 'll-nav-links'} onKeyDown={e => { if (e.key === 'Escape') setOpen(false); }}>
          {links.map(l => <NavLink end key={l.to} to={l.to} onClick={() => setOpen(false)} className={({isActive}) => isActive ? 'is-active' : ''}>{l.label}</NavLink>)}
          <div className="ll-nav-actions">
            <Link className="ll-text-link" to="/auth" onClick={() => setOpen(false)}>Sign in</Link>
            <Link className="ll-button ll-button-primary" to="/register-lab" onClick={() => setOpen(false)}>Register laboratory <ArrowUpRight size={16} aria-hidden="true" /></Link>
          </div>
        </nav>
      </div>
    </header>
  );
}
