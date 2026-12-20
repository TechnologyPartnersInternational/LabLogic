import { useEffect, useRef, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Label } from '@/components/ui/label';
import { importCertificateLogo, paintCertificateLogo } from '@/lib/certificateLogoBrowser';

export function LabCertificateLogo({value, disabled, save}: {
  value: string; disabled: boolean; save: (value: string) => Promise<unknown>;
}) {
  const [draft, setDraft] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const canvas = useRef<HTMLCanvasElement>(null);
  const shown = draft ?? value;
  useEffect(() => {
    if (!shown || !canvas.current) return;
    try { paintCertificateLogo(canvas.current, shown); }
    catch { setError('Logo preview unavailable. Replace or remove the logo before issuing new certificates.'); }
  }, [shown]);

  async function choose(file: File) {
    setBusy(true);
    setError('');
    try { setDraft(await importCertificateLogo(file)); }
    catch { setError('Logo could not be read. Choose a PNG or JPEG up to 5 MB and 4096 pixels per side.'); }
    finally { setBusy(false); }
  }
  async function confirm() {
    if (draft === null || disabled || busy) return;
    setBusy(true);
    setError('');
    try { await save(draft); setDraft(null); }
    catch { setError('Logo was not confirmed. Refresh the settings or retry.'); }
    finally { setBusy(false); }
  }
  return <div className="space-y-3 rounded-lg bg-muted/50 p-3">
    <Label htmlFor="certificate-logo-file">Certificate Logo</Label>
    <p className="text-xs text-muted-foreground">
      Used on newly issued certificates. Existing certificates and their scope amendments keep their original branding.
      PNG or JPEG; the image is resized to fit a 240 by 120 pixel area on a white background.
    </p>
    {shown ? <canvas ref={canvas} role="img" aria-label="Certificate logo preview" className="max-w-full rounded border bg-white" />
      : <p className="text-sm text-muted-foreground">No certificate logo configured.</p>}
    <input id="certificate-logo-file" type="file" accept="image/png,image/jpeg" className="block max-w-full text-sm"
      disabled={disabled || busy} onChange={e => {
        const file = e.currentTarget.files?.[0];
        e.currentTarget.value = '';
        if (file) void choose(file);
      }} />
    <div className="flex flex-wrap gap-2">
      <Button size="sm" type="button" disabled={disabled || busy || draft === null}
        onClick={() => void confirm()}>Save certificate logo</Button>
      <Button size="sm" type="button" variant="outline" disabled={disabled || busy || !shown}
        onClick={() => { setDraft(''); setError(''); }}>Remove certificate logo</Button>
      {draft !== null && <Button size="sm" type="button" variant="ghost" disabled={disabled || busy}
        onClick={() => { setDraft(null); setError(''); }}>Cancel logo change</Button>}
    </div>
    {draft !== null && <p className="text-xs text-muted-foreground" role="status">{draft === '' && value
      ? 'Logo change not saved. Save certificate logo to confirm removal from future certificates.'
      : 'Logo change not saved.'}</p>}
    {error && <p className="text-sm text-destructive" role="alert">{error}</p>}
  </div>;
}
