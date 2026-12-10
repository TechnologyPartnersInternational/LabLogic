import { describe, expect, it } from 'vitest';
import { checkUpload } from './uploadLimits';

const MB = 1024 * 1024;
const file = (name: string, type: string, size: number) => ({ name, type, size });

describe('checkUpload', () => {
  it('accepts files within type and size limits', () => {
    expect(checkUpload(file('me.png', 'image/png', MB), 'avatar')).toBeNull();
    expect(checkUpload(file('logo.webp', 'image/webp', MB), 'logo')).toBeNull();
    expect(checkUpload(file('permit.pdf', 'application/pdf', 9 * MB), 'complianceDocument')).toBeNull();
    expect(checkUpload(file('results.xlsx', '', MB), 'bulkUpload')).toBeNull();
  });

  it('refuses the wrong file type with a message', () => {
    expect(checkUpload(file('icon.svg', 'image/svg+xml', 1000), 'logo')).toMatch(/JPEG, PNG or WebP/);
    expect(checkUpload(file('script.html', 'text/html', 1000), 'complianceDocument')).toMatch(/PDF, JPEG or PNG/);
    expect(checkUpload(file('old.xls', 'application/vnd.ms-excel', 1000), 'bulkUpload')).toMatch(/\.xlsx/);
    expect(checkUpload(file('fake.png', 'application/pdf', 1000), 'avatar')).toMatch(/JPEG, PNG or WebP/);
  });

  it('refuses files over the size limit with a message', () => {
    expect(checkUpload(file('big.jpg', 'image/jpeg', 3 * MB), 'avatar')).toMatch(/limit is 2 MB/);
    expect(checkUpload(file('big.pdf', 'application/pdf', 11 * MB), 'complianceDocument')).toMatch(/limit is 10 MB/);
    expect(checkUpload(file('big.xlsx', '', 6 * MB), 'bulkUpload')).toMatch(/limit is 5 MB/);
  });

  it('refuses empty files', () => {
    expect(checkUpload(file('empty.png', 'image/png', 0), 'avatar')).toMatch(/empty/);
  });
});
