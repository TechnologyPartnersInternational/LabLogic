-- #24 SMP-15: explicit cancellation state; committed before it is used.
ALTER TYPE public.sample_status ADD VALUE IF NOT EXISTS 'cancelled';
