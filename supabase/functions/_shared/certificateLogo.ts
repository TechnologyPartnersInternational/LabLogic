// Certificate raster format v1: fixed 240 x 120 opaque RGB bytes, base64.
// No compressed input, remote resource, SVG or executable format reaches the
// server renderer. Keep these dimensions in sync with the database constraint.
export const CERTIFICATE_LOGO_WIDTH = 240;
export const CERTIFICATE_LOGO_HEIGHT = 120;
const pixels = CERTIFICATE_LOGO_WIDTH * CERTIFICATE_LOGO_HEIGHT;
export const CERTIFICATE_LOGO_BASE64_LENGTH = pixels * 4;

export interface CertificateLogoRaster {
  data: Uint8ClampedArray;
  width: number;
  height: number;
}

export function isCertificateLogo(value: unknown): value is string {
  return typeof value === 'string' && value.length === CERTIFICATE_LOGO_BASE64_LENGTH
    && !/[^A-Za-z0-9+/]/.test(value);
}

export function decodeCertificateLogo(value: unknown): CertificateLogoRaster {
  if (!isCertificateLogo(value)) throw new Error('Invalid certificate logo raster');
  const rgb = atob(value);
  if (rgb.length !== pixels * 3) throw new Error('Invalid certificate logo length');
  const data = new Uint8ClampedArray(pixels * 4);
  for (let i = 0; i < pixels; i++) {
    data[i * 4] = rgb.charCodeAt(i * 3);
    data[i * 4 + 1] = rgb.charCodeAt(i * 3 + 1);
    data[i * 4 + 2] = rgb.charCodeAt(i * 3 + 2);
    data[i * 4 + 3] = 255;
  }
  return { data, width: CERTIFICATE_LOGO_WIDTH, height: CERTIFICATE_LOGO_HEIGHT };
}

export function encodeCertificateLogo(rgba: Uint8ClampedArray): string {
  if (rgba.length !== pixels * 4) throw new Error('Invalid certificate logo dimensions');
  let rgb = '';
  for (let i = 0; i < pixels; i++) {
    const a = rgba[i * 4 + 3];
    for (let c = 0; c < 3; c++)
      rgb += String.fromCharCode(Math.round((rgba[i * 4 + c] * a + 255 * (255 - a)) / 255));
  }
  return btoa(rgb);
}
