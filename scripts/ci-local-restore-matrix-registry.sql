-- CI-only nonzero evidence for restored custom matrix and installed industry packs.
-- Run as the local database backup owner in both source and scratch databases.
WITH org AS (
 SELECT id FROM public.organizations WHERE slug='registry-export-a'
), matrices AS (
 SELECT coalesce(jsonb_agg(to_jsonb(m) ORDER BY m.code COLLATE "C"),'[]'::jsonb) AS rows
 FROM public.lab_matrices m JOIN org ON org.id=m.organization_id
), packs AS (
 SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.pack_id COLLATE "C"),'[]'::jsonb) AS rows
 FROM public.lab_starter_packs p JOIN org ON org.id=p.organization_id
)
SELECT jsonb_build_object('matrices',m.rows,'packs',p.rows)::text FROM matrices m CROSS JOIN packs p
WHERE jsonb_array_length(m.rows)>1 AND jsonb_array_length(p.rows)=2
AND EXISTS (SELECT 1 FROM jsonb_array_elements(m.rows) x WHERE x->>'code'='archive_hydraulic' AND x->>'label'='Hydraulic archive fixture')
AND EXISTS (SELECT 1 FROM jsonb_array_elements(p.rows) x WHERE x->>'pack_id'='food_beverage' AND x->>'installed_at' IS NOT NULL)
AND EXISTS (SELECT 1 FROM jsonb_array_elements(p.rows) x WHERE x->>'pack_id'='petrochemical' AND x->>'installed_at' IS NOT NULL);
