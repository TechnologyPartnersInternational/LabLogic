import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import Contact from './Contact';
import Features from './Features';
import Pricing from './Pricing';

beforeEach(() => {
  vi.stubGlobal('IntersectionObserver', class {
    observe() {}
    unobserve() {}
    disconnect() {}
  });
});
afterEach(() => { vi.unstubAllGlobals(); });

describe('#44 existing public page accuracy and explicit contact draft', () => {
  it('prepares a reviewable draft and does not treat preparation as delivery', () => {
    render(<Contact />);
    fireEvent.change(screen.getByLabelText('Full Name'), {target:{value:'Synthetic Analyst'}});
    fireEvent.change(screen.getByLabelText('Work Email'), {target:{value:'analyst@example.test'}});
    fireEvent.change(screen.getByLabelText('Lab / Organization'), {target:{value:'Synthetic Lab'}});
    fireEvent.change(screen.getByLabelText('How can we help?'), {target:{value:'Please arrange a demo. &bcc=untrusted@example.test'}});
    expect(screen.queryByRole('link', {name:'Open email draft'})).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', {name:'Prepare email draft'}));
    expect(screen.getByRole('status')).toHaveTextContent('Your enquiry has not been sent.');
    const link = screen.getByRole('link', {name:'Open email draft'});
    const uri = new URL(link.getAttribute('href')!);
    expect(uri.pathname).toBe('hello@lablogic.app');
    expect(Array.from(uri.searchParams.keys())).toEqual(['subject','body']);
    const body = uri.searchParams.get('body')!;
    expect(body).toContain('Please arrange a demo. &bcc=untrusted@example.test');
    expect(screen.getByLabelText('Prepared enquiry')).toHaveValue(body.replace(/\r\n/g,'\n'));
    fireEvent.change(screen.getByLabelText('How can we help?'), {target:{value:'Updated request'}});
    expect(screen.queryByRole('link', {name:'Open email draft'})).not.toBeInTheDocument();
    expect(screen.queryByLabelText('Prepared enquiry')).not.toBeInTheDocument();
  });
  it('describes controlled approval and immutable issued PDF without unsupported disposal or signature promises', () => {
    render(<MemoryRouter><Features /></MemoryRouter>);
    expect(screen.getByRole('heading', {name:'From sample receipt to approved report'})).toBeInTheDocument();
    expect(screen.getByText('Excel working-copy export and immutable issued PDF retrieval')).toBeInTheDocument();
    expect(screen.queryByText(/receipt to disposal|full audit log of every action|one click|signed report/i)).not.toBeInTheDocument();
  });
  it('does not promise unverified hosting security or enterprise integration while retaining the listed plan prices', () => {
    render(<MemoryRouter><Pricing /></MemoryRouter>);
    expect(screen.getByText('$149')).toBeInTheDocument();
    expect(screen.getByText('Discuss single sign-on and directory requirements')).toBeInTheDocument();
    expect(screen.getByText('Agree service and uptime requirements')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', {name:'Is my data secure?'}));
    expect(screen.getByText(/Ask us about the hosting configuration, retention and backup arrangements/)).toBeInTheDocument();
    expect(screen.queryByText(/All data is encrypted at rest and in transit|SLA & uptime guarantee/i)).not.toBeInTheDocument();
  });
});
