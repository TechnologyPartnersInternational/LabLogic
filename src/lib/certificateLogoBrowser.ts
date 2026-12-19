import { CERTIFICATE_LOGO_WIDTH, CERTIFICATE_LOGO_HEIGHT, decodeCertificateLogo, encodeCertificateLogo } from '../../supabase/functions/_shared/certificateLogo';

export async function importCertificateLogo(file: File): Promise<string> {
  if (!['image/png', 'image/jpeg'].includes(file.type) || file.size < 1 || file.size > 5 * 1024 * 1024)
    throw new Error('Choose a PNG or JPEG image no larger than 5 MB.');
  const bitmap = await createImageBitmap(file);
  try {
    if (!bitmap.width || !bitmap.height || bitmap.width > 4096 || bitmap.height > 4096)
      throw new Error('Choose a logo no larger than 4096 pixels on either side.');
    const canvas = document.createElement('canvas');
    canvas.width = CERTIFICATE_LOGO_WIDTH;
    canvas.height = CERTIFICATE_LOGO_HEIGHT;
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('Image preview unavailable.');
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    const scale = Math.min(canvas.width / bitmap.width, canvas.height / bitmap.height);
    const w = Math.max(1, Math.round(bitmap.width * scale));
    const h = Math.max(1, Math.round(bitmap.height * scale));
    ctx.drawImage(bitmap, Math.floor((canvas.width - w) / 2), Math.floor((canvas.height - h) / 2), w, h);
    return encodeCertificateLogo(ctx.getImageData(0, 0, canvas.width, canvas.height).data);
  } finally { bitmap.close(); }
}

export function paintCertificateLogo(canvas: HTMLCanvasElement, value: string): void {
  const raster = decodeCertificateLogo(value);
  canvas.width = raster.width;
  canvas.height = raster.height;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Image preview unavailable.');
  const image = ctx.createImageData(raster.width, raster.height);
  image.data.set(raster.data);
  ctx.putImageData(image, 0, 0);
}

export function certificateLogoPng(value: string): string {
  const canvas = document.createElement('canvas');
  paintCertificateLogo(canvas, value);
  return canvas.toDataURL('image/png');
}
