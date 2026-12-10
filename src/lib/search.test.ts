import { describe, it, expect } from 'vitest';
import { listSearchUrl, toIlikePattern } from './search';

describe('toIlikePattern', () => {
  it('wraps the trimmed query in wildcards', () => {
    expect(toIlikePattern('  PRJ-001 ')).toBe('%PRJ-001%');
  });

  it('removes characters that break a PostgREST or() filter', () => {
    expect(toIlikePattern('Acme, Ltd (Lagos)')).toBe('%Acme Ltd Lagos%');
  });

  it('drops wildcards typed by the user', () => {
    expect(toIlikePattern('50%*a')).toBe('%50 a%');
  });

  it('needs at least two characters', () => {
    expect(toIlikePattern(' a ')).toBeNull();
    expect(toIlikePattern('(,)')).toBeNull();
  });
});

describe('listSearchUrl', () => {
  it('encodes the term as the q parameter', () => {
    expect(listSearchUrl('/projects', 'Acme & Sons')).toBe('/projects?q=Acme+%26+Sons');
  });
});
