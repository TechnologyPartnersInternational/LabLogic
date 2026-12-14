import { describe, expect, it } from 'vitest';
import { render, screen, fireEvent, cleanup } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { afterEach } from 'vitest';
import Landing from './Landing';
import Features from './Features';
import Pricing from './Pricing';
import Contact from './Contact';
import { PublicNavbar } from '@/components/landing/PublicNavbar';
import { PublicFooter } from '@/components/landing/PublicFooter';

afterEach(cleanup);
describe('Concept 03 public pages', () => {
  it('shows a labelled synthetic product preview and switches department examples', () => {
    render(<MemoryRouter><Landing /></MemoryRouter>);
    expect(screen.getByText('Illustrative data')).toBeTruthy();
    expect(screen.getByText('Total hardness (calculated)')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Microbiology' }));
    expect(screen.getByText('Total coliforms')).toBeTruthy();
    expect(screen.queryByText('Total hardness (calculated)')).toBeNull();
    expect(screen.getByRole('link', {name:'Register your laboratory'}).getAttribute('href')).toBe('/register-lab');
  });
  it('uses actual routes for public navigation and footer', () => {
    render(<MemoryRouter initialEntries={['/features']}><PublicNavbar/><PublicFooter/></MemoryRouter>);
    expect(screen.getAllByRole('link').every(a=>a.getAttribute('href')!=='#')).toBe(true);
    expect(screen.getAllByRole('link',{name:'Features'}).some(a=>a.getAttribute('aria-current')==='page')).toBe(true);
  });
  it('presents relevant capabilities and existing published prices', () => {
    render(<MemoryRouter><Features/><Pricing/></MemoryRouter>);
    expect(screen.getByText('Certificates and reporting')).toBeTruthy();
    expect(screen.getByText('$149')).toBeTruthy();
  });
  it('prepares an actual mail draft without claiming it was sent', () => {
    render(<Contact/>);
    fireEvent.change(screen.getByLabelText('Full name'), {target:{value:'Synthetic Analyst'}});
    fireEvent.change(screen.getByLabelText('Work email'), {target:{value:'analyst@example.test'}});
    fireEvent.change(screen.getByLabelText('How can we help?'), {target:{value:'Demo & workflow'}});
    fireEvent.click(screen.getByRole('button',{name:'Prepare email'}));
    expect(screen.getByText('Your enquiry is prepared, but has not been sent.')).toBeTruthy();
    const link=screen.getByRole('link',{name:'Open email draft'});
    expect(link.getAttribute('href')).toContain('mailto:hello@lablogic.app?');
    expect(link.getAttribute('href')).toContain('Demo%20%26%20workflow');
    fireEvent.change(screen.getByLabelText('How can we help?'), {target:{value:'New message'}});
    expect(screen.queryByRole('link',{name:'Open email draft'})).toBeNull();
  });
});
