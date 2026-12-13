/** Preserve the current laboratory logo without following arbitrary stored URLs. */
type Row = Record<string, unknown>;
const object = (x: unknown): x is Row => !!x && typeof x === 'object' && !Array.isArray(x);
export type LogoReference =
  | { status: 'no_attachment' | 'external_reference_not_archived' }
  | { status: 'stored'; path: string; mime: string };

export function organizationLogoReference(text: string, lab: string, publicUrl: (path: string) => string): LogoReference {
  const page: unknown = JSON.parse(text);
  if (!object(page) || page.collection !== 'organizations' || page.organization_id !== lab ||
      !Array.isArray(page.records) || page.records.length !== 1) throw new Error('Invalid organization archive page');
  const row: unknown = page.records[0];
  if (!object(row) || row.key !== lab || !object(row.record) || row.record.id !== lab)
    throw new Error('Organization archive identity changed');
  const value = row.record.logo_url;
  if (value === null || value === '') return { status: 'no_attachment' };
  if (typeof value !== 'string') throw new Error('Invalid organization logo reference');
  // Only derive object paths from the SDK-generated bucket URL. Never fetch a URL from a database row.
  const sentinel = 'archive-scope-sentinel.png';
  const generated = publicUrl(sentinel);
  if (!generated.endsWith('/' + sentinel)) throw new Error('Logo storage endpoint unavailable');
  const prefix = generated.slice(0, -sentinel.length);
  let path = value;
  if (/^https?:\/\//i.test(value)) {
    if (!value.startsWith(prefix)) {
      // Legacy external links are metadata only. Do not mistake another URL on the configured host for a safe object.
      if (new URL(value).origin === new URL(generated).origin) throw new Error('Unrecognized local logo URL');
      return { status: 'external_reference_not_archived' };
    }
    path = value.slice(prefix.length);
    if (publicUrl(path) !== value) throw new Error('Invalid organization logo URL');
  }
  const parts = path.split('/');
  if (parts.length !== 2 || parts[0] !== lab || !/^[A-Za-z0-9][A-Za-z0-9._-]{0,200}\.(jpe?g|png|webp)$/i.test(parts[1]))
    throw new Error('Logo path is not a supported laboratory object');
  const extension = parts[1].split('.').pop()?.toLowerCase();
  return { status: 'stored', path, mime: extension === 'png' ? 'image/png' : extension === 'webp' ? 'image/webp' : 'image/jpeg' };
}

export async function packOrganizationLogoPage(text: string, ref: LogoReference, blob?: Blob): Promise<string> {
  if (ref.status !== 'stored') {
    if (blob) throw new Error('Unexpected logo attachment');
    return JSON.stringify({ schema_version: 1, archive_type: 'organization_logo_archive_page', archive_page_json: text, attachment: ref });
  }
  if (!blob || blob.size < 1 || blob.size > 2 * 1024 * 1024 || blob.type !== ref.mime)
    throw new Error('Logo attachment unavailable or invalid');
  const buffer = await blob.arrayBuffer();
  if (buffer.byteLength !== blob.size) throw new Error('Logo attachment length changed');
  const bytes = new Uint8Array(buffer);
  const digest = await crypto.subtle.digest('SHA-256', buffer);
  const sha256 = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('');
  let binary = '';
  for (let start = 0; start < bytes.length; start += 8192) binary += String.fromCharCode(...bytes.subarray(start, start + 8192));
  return JSON.stringify({ schema_version: 1, archive_type: 'organization_logo_archive_page', archive_page_json: text,
    attachment: { status: 'stored', bucket: 'org-logos', path: ref.path, mime: ref.mime, size: bytes.length, sha256, base64: btoa(binary) } });
}
