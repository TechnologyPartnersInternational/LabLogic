-- #8 VAL-09 / #16: route recorded warnings to active, currently authorized staff.
-- Never replay or delete historical inbox evidence. Keep established workflow recipients.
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
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab AND u.deactivated_at IS NULL
    WHERE ur.organization_id=lab AND ur.role='lab_supervisor' AND ur.user_id IS DISTINCT FROM NEW.entered_by
      AND ((dept IS NOT NULL AND ur.department_id=dept)
        OR (dept IS NULL AND ur.department_id IS NULL AND ur.lab_section=section));
  ELSIF OLD.status='pending_review' AND NEW.status='reviewed' THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT DISTINCT ur.user_id,'Result awaiting QA approval',
      'Sample '||sample_label||' in project '||project_code||' is awaiting QA approval.',
      'info',NEW.reviewed_by,'result',NEW.id,'/review',lab
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab AND u.deactivated_at IS NULL
    WHERE ur.organization_id=lab AND ur.role='qa_officer'
      AND ur.user_id IS DISTINCT FROM NEW.entered_by AND ur.user_id IS DISTINCT FROM NEW.reviewed_by;
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result Reviewed','Your result for sample '||sample_label||' has been reviewed.',
      'info',NEW.reviewed_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab AND u.deactivated_at IS NULL;
  ELSIF OLD.status='reviewed' AND NEW.status='approved' THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result Approved','Your result for sample '||sample_label||' has been approved.',
      'success',NEW.approved_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab AND u.deactivated_at IS NULL;
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT DISTINCT ur.user_id,'Result Approved',
      'Result for sample '||sample_label||' in project '||project_code||' has been approved.',
      'success',NEW.approved_by,'result',NEW.id,'/reports',lab
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab AND u.deactivated_at IS NULL
    WHERE ur.organization_id=lab AND ur.role='admin'
      AND ur.user_id IS DISTINCT FROM NEW.approved_by AND ur.user_id IS DISTINCT FROM NEW.entered_by;
  ELSIF (NEW.status='draft' AND OLD.status IN ('pending_review','reviewed','approved') AND NEW.rejected_by IS NOT NULL)
      OR (NEW.status='rejected' AND OLD.status<>'rejected') THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result returned for correction','Your result for sample '||sample_label||' was returned. Reason: '||coalesce(NEW.rejection_reason,'No reason provided'),
      'error',NEW.rejected_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab AND u.deactivated_at IS NULL;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_validation_error()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $notice$
DECLARE
  analyst uuid;
  sample_label text;
  dept uuid;
  section public.lab_section;
  lab uuid := NEW.organization_id;
BEGIN
  SELECT r.entered_by,s.sample_id,p.department_id,p.lab_section
    INTO analyst,sample_label,dept,section
  FROM public.results r
  JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
  JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=lab
  JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
  WHERE r.id=NEW.result_id AND r.organization_id=lab;
  IF NOT FOUND THEN RETURN NEW; END IF;

  -- One notice per active recipient, even with multiple roles. Prefer the
  -- validation dashboard for QA/admin; a measured-entry owner needs their
  -- current analyst assignment, not merely historical result ownership.
  INSERT INTO public.notifications(user_id,title,message,type,entity_type,entity_id,link,organization_id)
  SELECT u.id,'Validation Error','Validation warning on sample '||sample_label||': '||NEW.message,
    'warning','validation_error',NEW.id,
    CASE WHEN bool_or(ur.role IN ('admin','qa_officer')) THEN '/validations' ELSE '/results' END,
    lab
  FROM public.profiles u
  JOIN public.user_roles ur ON ur.user_id=u.id AND ur.organization_id=lab
  WHERE u.organization_id=lab AND u.deactivated_at IS NULL
    AND (ur.role IN ('admin','qa_officer') OR (
      u.id=analyst AND ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst')
      AND ((dept IS NOT NULL AND ur.department_id=dept AND EXISTS (
         SELECT 1 FROM public.departments d WHERE d.id=dept AND d.organization_id=lab))
        OR (dept IS NULL AND ur.department_id IS NULL AND
          (ur.lab_section=section OR (ur.lab_section IS NULL AND ur.role::text=section::text||'_analyst'))))
    ))
  GROUP BY u.id;
  RETURN NEW;
END;
$notice$;
REVOKE ALL ON FUNCTION public.notify_result_status_change(),public.notify_validation_error() FROM PUBLIC,anon,authenticated,service_role;
