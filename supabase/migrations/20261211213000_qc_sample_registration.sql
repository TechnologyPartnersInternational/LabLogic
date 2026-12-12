-- LL-05 / #23: allow the seven explicit control sample codes already offered
-- by RegisterSamplesDialog. Retain the existing grab/composite classification.
-- No historical data changes and no change to tenant/role policies.
ALTER TABLE public.samples DROP CONSTRAINT samples_sample_type_check;
ALTER TABLE public.samples ADD CONSTRAINT samples_sample_type_check
  CHECK (sample_type IN ('grab', 'composite', 'CS', 'FB', 'TB', 'EB', 'DUP', 'MS', 'MSD'));
