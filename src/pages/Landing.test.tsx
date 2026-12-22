import { fireEvent, render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { expect, it } from 'vitest';
import Landing from './Landing';

function openLanding() {
  render(<MemoryRouter><Landing /></MemoryRouter>);
}

it('compares the flagged result with another sample and restores the reviewer note', () => {
  openLanding();
  expect(screen.getByText(/Reviewer note/)).toBeVisible();
  fireEvent.click(screen.getByRole('button', { name: /Compare with CW-004/ }));
  expect(screen.getByText(/CW-004 .* TDS .* 598 mg\/L/)).toBeVisible();
  fireEvent.click(screen.getByRole('button', { name: /CW-001 pH 7.12/ }));
  expect(screen.getByText(/CW-001 .* pH .* 7.12/)).toBeVisible();
  fireEvent.click(screen.getByRole('button', { name: /Show flagged result/ }));
  expect(screen.getByRole('button', { name: /CW-003 TDS 912 mg\/L flagged/ })).toHaveAttribute('aria-pressed', 'true');
});

it('updates the sample caption and keeps both laboratory registration links on the registration route', () => {
  openLanding();
  fireEvent.click(screen.getByRole('button', { name: /Release the certificate/ }));
  expect(screen.getByText('Certificate issued')).toBeVisible();
  const links = screen.getAllByRole('link', { name: /Register laboratory/ });
  expect(links).toHaveLength(2);
  links.forEach(link => expect(link).toHaveAttribute('href', '/register-lab'));
});
