import { Link } from 'react-router-dom';
import { Button } from '@/components/ui/button';
import {
  TestTubes, Calculator, ShieldCheck, FileBarChart,
  Users, Layers, Database, ArrowRight,
  ClipboardList, BarChart3,
} from 'lucide-react';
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

const sections = [
  {
    icon: TestTubes,
    title: 'Sample Management',
    desc: 'Track registered samples through assigned analysis, review and release, with recorded collection and receipt details.',
    bullets: [
      'Laboratory sample ID previews with duplicate protection',
      'Environmental matrices and laboratory-defined matrix configurations',
      'Batch sample registration with test-package assignment',
      'Real-time status tracking across departments',
    ],
  },
  {
    icon: Calculator,
    title: 'Automated Calculations',
    desc: 'Preview derived values from recorded measurements. Supported calculated-result workflows retain their inputs and approval evidence.',
    bullets: [
      'Hardness, SAR and other configured calculation previews',
      'Nitrogen & solids balance checks',
      'Ionic balance (cation-anion) validation',
      'Laboratory-specific calculation settings',
    ],
  },
  {
    icon: ClipboardList,
    title: 'Results Entry',
    desc: 'A purpose-built grid for fast, accurate data entry with inline validation feedback.',
    bullets: [
      'Department-grouped parameter grids',
      'Configured MDL / LOQ flags and recorded result qualifiers',
      'Bulk upload from instruments via CSV',
      'Recorded result revisions and review history',
    ],
  },
  {
    icon: ShieldCheck,
    title: 'Review & QA Validation',
    desc: 'Department review and separate QA approval support the controlled release workflow.',
    bullets: [
      'Supervisor review with approve / reject / revise actions',
      'QA officer final approval layer',
      'Configured scientific warnings and QC evidence',
      'Recorded warning acknowledgement with a reason',
    ],
  },
  {
    icon: FileBarChart,
    title: 'Reporting & COA',
    desc: 'Prepare working-copy reports and issue retained PDF certificates through the authorized release workflow.',
    bullets: [
      'Excel working-copy export and immutable issued PDF retrieval',
      'Method references and regulatory program tags',
      'Below-MDL result formatting per parameter',
      'Recorded project release and named approval evidence',
    ],
  },
  {
    icon: Users,
    title: 'Role-Based Access Control',
    desc: 'Laboratory-scoped permissions separate access by role and assigned department.',
    bullets: [
      'Laboratory roles including analyst, supervisor, QA officer and administrator',
      'Department-level access restrictions',
      'Invitation-based onboarding with pre-assigned roles',
      'Audit records for controlled workflow changes',
    ],
  },
  {
    icon: Layers,
    title: 'Multi-Department Workflows',
    desc: 'Organize work by department: wet chemistry, instrumentation, microbiology, each with its own parameter catalog.',
    bullets: [
      'Custom analyte groups per department',
      'Department-specific result queues',
      'Cross-department project tracking',
      'Configurable department templates',
    ],
  },
  {
    icon: Database,
    title: 'Configuration & Flexibility',
    desc: 'Every lab is different. Configure parameters, methods, matrices, and validation rules to match your SOPs.',
    bullets: [
      'Parameter library with MDL, LOQ, unit, and method links',
      'Method library with recorded method references',
      'Matrix-specific parameter configurations',
      'Calculation and validation rule toggle per org',
    ],
  },
];

export default function Features() {
  return (
    <div className="overflow-x-hidden">
      {/* Hero */}
      <section className="pt-32 pb-20 md:pt-40 md:pb-28 px-6 text-center">
        <Reveal>
          <h1 className="text-4xl sm:text-5xl font-bold tracking-tight text-foreground leading-[1.1]" style={{ textWrap: 'balance' }}>
            From sample receipt to approved report
          </h1>
        </Reveal>
        <Reveal delay={80}>
          <p className="mt-5 mx-auto max-w-2xl text-lg text-muted-foreground leading-relaxed">
            Every feature in LabLogic is designed around real laboratory workflows: environmental, petrochemical, and food &amp; beverage. Not bolted on as an afterthought.
          </p>
        </Reveal>
      </section>

      {/* Feature sections */}
      <section className="pb-24 md:pb-32 px-6 space-y-20 md:space-y-28">
        {sections.map((s, i) => {
          const isEven = i % 2 === 0;
          return (
            <Reveal key={s.title} delay={60}>
              <div className={cn(
                'mx-auto max-w-5xl flex flex-col md:flex-row items-start gap-10 md:gap-16',
                !isEven && 'md:flex-row-reverse'
              )}>
                {/* Icon side */}
                <div className="flex-shrink-0">
                  <div className="h-16 w-16 rounded-2xl bg-accent/10 flex items-center justify-center">
                    <s.icon className="h-8 w-8 text-accent" />
                  </div>
                </div>

                {/* Text side */}
                <div className="space-y-4 flex-1">
                  <h2 className="text-2xl font-bold text-foreground tracking-tight">{s.title}</h2>
                  <p className="text-muted-foreground leading-relaxed">{s.desc}</p>
                  <ul className="space-y-2.5 pt-2">
                    {s.bullets.map((b) => (
                      <li key={b} className="flex items-start gap-2.5 text-sm text-muted-foreground">
                        <BarChart3 className="h-4 w-4 mt-0.5 text-accent flex-shrink-0" />
                        {b}
                      </li>
                    ))}
                  </ul>
                </div>
              </div>
            </Reveal>
          );
        })}
      </section>

      {/* CTA */}
      <section className="py-20 md:py-28 px-6 bg-primary text-primary-foreground">
        <Reveal>
          <div className="mx-auto max-w-3xl text-center space-y-6">
            <h2 className="text-3xl font-bold tracking-tight">See It in Action</h2>
            <p className="text-primary-foreground/70 max-w-lg mx-auto">
              Book a personalised demo and we'll walk you through your exact workflow.
            </p>
            <div className="flex flex-col sm:flex-row items-center justify-center gap-4">
              <Button size="lg" variant="secondary" className="h-12 px-8 text-base" asChild>
                <Link to="/contact">Book a Demo <ArrowRight className="ml-1 h-4 w-4" /></Link>
              </Button>
              <Button size="lg" variant="outline" className="h-12 px-8 text-base bg-transparent border-primary-foreground/40 text-primary-foreground hover:bg-primary-foreground/10" asChild>
                <Link to="/register-lab">Register laboratory</Link>
              </Button>
            </div>
          </div>
        </Reveal>
      </section>
    </div>
  );
}
