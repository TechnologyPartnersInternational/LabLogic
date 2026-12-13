/** Verify the server's fingerprint of the exact stored PDF before delivery.
 * A digest is integrity evidence, not a digital signature or proof of authorization. */
export async function verifiedCertificateBytes(base64: unknown, sha256: unknown): Promise<Uint8Array<ArrayBuffer>> {
  if (typeof base64 !== 'string' || base64.length > 14000000 ||
      typeof sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(sha256))
    throw new Error('Missing certificate integrity evidence');
  const binary = atob(base64);
  if (binary.length < 8 || binary.length > 10000000 || !binary.startsWith('%PDF-'))
    throw new Error('Invalid stored PDF');
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  const digest = await crypto.subtle.digest('SHA-256', bytes.buffer);
  const actual = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('');
  if (actual !== sha256) throw new Error('Stored PDF integrity check failed');
  return bytes;
}
