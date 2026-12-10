import { addDays, differenceInCalendarDays, format, isSameDay, parseISO, startOfDay } from 'date-fns';

export type LabSection = 'wet_chemistry' | 'instrumentation' | 'microbiology';

export interface DailyActivity {
  date: Date;
  label: string;
  fullLabel: string;
  wetChem: number;
  instrumentation: number;
  microbiology: number;
}

export interface ActivityEntry {
  enteredAt: string | null;
  labSection: string | null | undefined;
}

const SECTION_KEYS: Record<LabSection, 'wetChem' | 'instrumentation' | 'microbiology'> = {
  wet_chemistry: 'wetChem',
  instrumentation: 'instrumentation',
  microbiology: 'microbiology',
};

export function toLocalDate(value: string | Date): Date {
  return typeof value === 'string' ? parseISO(value) : value;
}

export function lastSevenDaysStart(now: Date): Date {
  return startOfDay(addDays(now, -6));
}

export function bucketActivityByDay(entries: ActivityEntry[], now: Date): DailyActivity[] {
  const start = lastSevenDaysStart(now);
  const days: DailyActivity[] = Array.from({ length: 7 }, (_, i) => {
    const date = addDays(start, i);
    return {
      date,
      label: format(date, 'EEE d MMM'),
      fullLabel: format(date, 'EEEE d MMMM yyyy'),
      wetChem: 0,
      instrumentation: 0,
      microbiology: 0,
    };
  });

  entries.forEach(({ enteredAt, labSection }) => {
    if (!enteredAt) return;
    const key = SECTION_KEYS[labSection as LabSection];
    if (!key) return;
    const entered = toLocalDate(enteredAt);
    const day = days.find((d) => isSameDay(d.date, entered));
    if (day) day[key]++;
  });

  return days;
}

export function turnaroundDays(received: string | Date, finished: string | Date): number {
  return differenceInCalendarDays(toLocalDate(finished), toLocalDate(received));
}

export interface TurnaroundSample {
  receivedDate: string | null;
  approvedDates: (string | null)[];
  releaseDate: string | null;
}

export function sampleFinishedDate(sample: TurnaroundSample): string | null {
  if (sample.releaseDate) return sample.releaseDate;
  const approved = sample.approvedDates.filter((d): d is string => Boolean(d));
  if (approved.length === 0) return null;
  return approved.reduce((latest, d) => (toLocalDate(d) > toLocalDate(latest) ? d : latest));
}

export interface TurnaroundSummary {
  averageDays: number;
  sampleCount: number;
}

export function averageTurnaround(samples: TurnaroundSample[]): TurnaroundSummary {
  const durations = samples.flatMap((sample) => {
    const finished = sampleFinishedDate(sample);
    if (!sample.receivedDate || !finished) return [];
    const days = turnaroundDays(sample.receivedDate, finished);
    return days >= 0 ? [days] : [];
  });

  if (durations.length === 0) return { averageDays: 0, sampleCount: 0 };
  const total = durations.reduce((sum, d) => sum + d, 0);
  return {
    averageDays: Math.round((total / durations.length) * 10) / 10,
    sampleCount: durations.length,
  };
}

export function averageAgeDays(receivedDates: string[], now: Date): number {
  if (receivedDates.length === 0) return 0;
  const total = receivedDates.reduce((sum, d) => sum + turnaroundDays(d, now), 0);
  return Math.round((total / receivedDates.length) * 10) / 10;
}
