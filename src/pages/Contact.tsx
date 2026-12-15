import { buildContactDraft } from '@/lib/contactDraft';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Textarea } from '@/components/ui/textarea';
import { Card, CardContent } from '@/components/ui/card';
import { Mail, Clock, ArrowRight } from 'lucide-react';
import { useEffect, useRef } from 'react';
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
  const handleSubmit = (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const form = new FormData(e.currentTarget);
    window.location.assign(buildContactDraft({
      name: String(form.get('name') ?? ''),
      email: String(form.get('email') ?? ''),
      lab: String(form.get('lab') ?? ''),
      message: String(form.get('message') ?? ''),
    }));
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
                <form onSubmit={handleSubmit} className="space-y-5">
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
                    Open email draft <ArrowRight className="ml-1 h-4 w-4" />
                  </Button>
                  <p className="text-xs text-muted-foreground">Nothing is sent by this form. If no email application opens, copy your enquiry and email <a className="underline" href="mailto:hello@lablogic.app">hello@lablogic.app</a> directly.</p>
                </form>
              </CardContent>
            </Card>
          </Reveal>
        </div>
      </section>
    </div>
  );
}
