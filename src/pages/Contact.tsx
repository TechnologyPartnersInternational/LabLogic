import { prepareContactEnquiry } from '@/lib/contactDraft';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Textarea } from '@/components/ui/textarea';
import { Card, CardContent } from '@/components/ui/card';
import { Mail, Clock, ArrowRight } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { cn } from '@/lib/utils';

function useReveal() {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const io = new IntersectionObserver(
      ([e]) => { if (e.isIntersecting) { el.classList.add('revealed'); io.unobserve(el); } },
      { threshold: 0.15 }
    );
    io.observe(el);
    return () => io.disconnect();
  }, []);
  return ref;
}

function Reveal({ children, className, delay = 0 }: { children: React.ReactNode; className?: string; delay?: number }) {
  const ref = useReveal();
  return (
    <div ref={ref} className={cn('reveal-section', className)} style={{ transitionDelay: `${delay}ms` }}>
      {children}
    </div>
  );
}

export default function Contact() {
  const [draft, setDraft] = useState<{ url: string | null; body: string } | null>(null);
  const [error,setError]=useState('');
  const handleSubmit = (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const form = new FormData(e.currentTarget);
    const fields = {
      name: String(form.get('name') ?? ''),
      email: String(form.get('email') ?? ''),
      lab: String(form.get('lab') ?? ''),
      message: String(form.get('message') ?? ''),
    };
    setDraft(null); setError('');
    const prepared=prepareContactEnquiry(fields);
    if(!prepared.ok){setError(prepared.message);return;}
    setDraft({url:prepared.url,body:prepared.body});
  };

  return (
    <div className="overflow-x-hidden">
      <section className="pt-32 pb-24 md:pt-40 md:pb-32 px-6">
        <div className="mx-auto max-w-5xl grid md:grid-cols-2 gap-16 items-start">
          {/* Left — info */}
          <div className="space-y-8">
            <Reveal>
              <h1 className="text-4xl sm:text-5xl font-bold tracking-tight text-foreground leading-[1.1]">
                Let's Talk
              </h1>
            </Reveal>
            <Reveal delay={80}>
              <p className="text-muted-foreground leading-relaxed max-w-md">
                Whether you want a live demo, have a question about features, or need help migrating from another system, we're here.
              </p>
            </Reveal>

            <Reveal delay={160}>
              <div className="space-y-5 pt-4">
                <div className="flex items-start gap-4">
                  <div className="h-10 w-10 rounded-lg bg-accent/10 flex items-center justify-center flex-shrink-0">
                    <Mail className="h-5 w-5 text-accent" />
                  </div>
                  <div>
                    <p className="text-sm font-medium text-foreground">Email</p>
                    <p className="text-sm text-muted-foreground">hello@lablogic.app</p>
                  </div>
                </div>
                <div className="flex items-start gap-4">
                  <div className="h-10 w-10 rounded-lg bg-accent/10 flex items-center justify-center flex-shrink-0">
                    <Clock className="h-5 w-5 text-accent" />
                  </div>
                  <div>
                    <p className="text-sm font-medium text-foreground">Contact by email</p>
                    <p className="text-sm text-muted-foreground">Open an email draft and send it from your email application.</p>
                  </div>
                </div>
              </div>
            </Reveal>
          </div>

          {/* Right — form */}
          <Reveal delay={100}>
            <Card className="shadow-md">
              <CardContent className="p-8">
                <form onSubmit={handleSubmit} onChange={() => {setDraft(null);setError('');}} className="space-y-5">
                  <div className="grid sm:grid-cols-2 gap-4">
                    <div className="space-y-2">
                      <Label htmlFor="name">Full Name</Label>
                      <Input id="name" name="name" placeholder="Jane Mwangi" required />
                    </div>
                    <div className="space-y-2">
                      <Label htmlFor="email">Work Email</Label>
                      <Input id="email" name="email" type="email" placeholder="jane@lab.co" required />
                    </div>
                  </div>
                  <div className="space-y-2">
                    <Label htmlFor="lab">Lab / Organization</Label>
                    <Input id="lab" name="lab" placeholder="AquaTest Labs" />
                  </div>
                  <div className="space-y-2">
                    <Label htmlFor="message">How can we help?</Label>
                    <Textarea id="message" name="message" rows={5} placeholder="Tell us about your lab and what you're looking for…" required />
                  </div>
                  <Button type="submit" className="w-full h-11">
                    Prepare email draft <ArrowRight className="ml-1 h-4 w-4" />
                  </Button>
                  <p className="text-xs text-muted-foreground">Nothing is sent by this form. Prepare your message, then open your email application or copy the prepared text into an email to <a className="underline" href="mailto:hello@lablogic.app">hello@lablogic.app</a>.</p>
                  {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
                  {draft && <div className="border rounded-lg p-3 space-y-2">
                    <p role="status" className="text-sm">Draft prepared. Your enquiry has not been sent.</p>
                    {draft.url ? <Button asChild variant="outline"><a href={draft.url}>Open email draft</a></Button> : <p className="text-sm">This enquiry needs to be copied into your email application. The complete message is below.</p>}
                    <Label htmlFor="prepared-enquiry">Prepared enquiry</Label>
                    <Textarea id="prepared-enquiry" readOnly value={draft.body} rows={6} onFocus={event => event.currentTarget.select()} />
                    <p className="text-xs text-muted-foreground">Select and copy this text if your email application does not open. Send it yourself to the address above.</p>
                  </div>}
                </form>
              </CardContent>
            </Card>
          </Reveal>
        </div>
      </section>
    </div>
  );
}
