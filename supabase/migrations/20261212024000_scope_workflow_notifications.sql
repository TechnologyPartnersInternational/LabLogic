-- LL-02 / LL-06 / #8: derive notification recipients from the source lab
-- and actual workflow assignment, not the caller's selected lab or global roles.
-- Existing notifications are not reclassified or replayed.
CREATE OR REPLACE FUNCTION public.notify_result_status_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  sample_label text;
  project_code text;
  dept uuid;
  section public.lab_section;
  lab uuid := NEW.organization_id;
BEGIN
  IF lab IS NULL THEN RETURN NEW; END IF;
  SELECT s.sample_id, p.code, a.department_id, a.lab_section
  INTO sample_label, project_code, dept, section
  FROM public.samples s
  JOIN public.projects p ON p.id=s.project_id AND p.organization_id=lab
  JOIN public.parameter_configs c ON c.id=NEW.parameter_config_id AND c.organization_id=lab
  JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=lab
  WHERE s.id=NEW.sample_id AND s.organization_id=lab;
  IF NOT FOUND THEN RETURN NEW; END IF;

  IF OLD.status='draft' AND NEW.status='pending_review' THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT DISTINCT ur.user_id,'Result awaiting review',
      'Sample '||sample_label||' in project '||project_code||' is awaiting review.',
      'info',NEW.entered_by,'result',NEW.id,'/review',lab
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
    WHERE ur.organization_id=lab AND ur.role='lab_supervisor' AND ur.user_id IS DISTINCT FROM NEW.entered_by
      AND ((dept IS NOT NULL AND ur.department_id=dept)
        OR (dept IS NULL AND ur.department_id IS NULL AND ur.lab_section=section));
  ELSIF OLD.status='pending_review' AND NEW.status='reviewed' THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT DISTINCT ur.user_id,'Result awaiting QA approval',
      'Sample '||sample_label||' in project '||project_code||' is awaiting QA approval.',
      'info',NEW.reviewed_by,'result',NEW.id,'/review',lab
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
    WHERE ur.organization_id=lab AND ur.role='qa_officer'
      AND ur.user_id IS DISTINCT FROM NEW.entered_by AND ur.user_id IS DISTINCT FROM NEW.reviewed_by;
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result Reviewed','Your result for sample '||sample_label||' has been reviewed.',
      'info',NEW.reviewed_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab;
  ELSIF OLD.status='reviewed' AND NEW.status='approved' THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result Approved','Your result for sample '||sample_label||' has been approved.',
      'success',NEW.approved_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab;
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT DISTINCT ur.user_id,'Result Approved',
      'Result for sample '||sample_label||' in project '||project_code||' has been approved.',
      'success',NEW.approved_by,'result',NEW.id,'/reports',lab
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
    WHERE ur.organization_id=lab AND ur.role='admin'
      AND ur.user_id IS DISTINCT FROM NEW.approved_by AND ur.user_id IS DISTINCT FROM NEW.entered_by;
  ELSIF (NEW.status='draft' AND OLD.status IN ('pending_review','reviewed') AND NEW.rejected_by IS NOT NULL)
      OR (NEW.status='rejected' AND OLD.status<>'rejected') THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result returned for correction','Your result for sample '||sample_label||' was returned. Reason: '||coalesce(NEW.rejection_reason,'No reason provided'),
      'error',NEW.rejected_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab;
  END IF;
  RETURN NEW;
END;
$$;

-- A validation record must not point at another laboratory's result. The
-- old FK only checked existence; RLS on the validation row was insufficient.
CREATE FUNCTION public.guard_validation_result_lab()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NEW.organization_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.results r WHERE r.id=NEW.result_id AND r.organization_id=NEW.organization_id
  ) THEN
    RAISE EXCEPTION 'Validation result must belong to the same laboratory' USING ERRCODE='42501';
  END IF;
  IF TG_OP='UPDATE' AND (NEW.organization_id IS DISTINCT FROM OLD.organization_id OR NEW.result_id IS DISTINCT FROM OLD.result_id) THEN
    RAISE EXCEPTION 'Validation result identity is immutable' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER guard_validation_result_lab BEFORE INSERT OR UPDATE ON public.validation_errors
FOR EACH ROW EXECUTE FUNCTION public.guard_validation_result_lab();

CREATE OR REPLACE FUNCTION public.notify_validation_error()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  analyst uuid;
  sample_label text;
  lab uuid := NEW.organization_id;
BEGIN
  SELECT r.entered_by,s.sample_id INTO analyst,sample_label
  FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
  WHERE r.id=NEW.result_id AND r.organization_id=lab;
  IF NOT FOUND THEN RETURN NEW; END IF;
  INSERT INTO public.notifications(user_id,title,message,type,entity_type,entity_id,link,organization_id)
  SELECT u.id,'Validation Error','Validation warning on sample '||sample_label||': '||NEW.message,
    'warning','validation_error',NEW.id,'/results',lab
  FROM public.profiles u WHERE u.id=analyst AND u.organization_id=lab;
  INSERT INTO public.notifications(user_id,title,message,type,entity_type,entity_id,link,organization_id)
  SELECT DISTINCT ur.user_id,'Validation Error','Validation warning on sample '||sample_label||': '||NEW.message,
    'warning','validation_error',NEW.id,'/validations',lab
  FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
  WHERE ur.organization_id=lab AND ur.role IN ('admin','qa_officer') AND ur.user_id IS DISTINCT FROM analyst;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.notify_result_status_change(), public.notify_validation_error(), public.guard_validation_result_lab() FROM PUBLIC, anon, authenticated;
