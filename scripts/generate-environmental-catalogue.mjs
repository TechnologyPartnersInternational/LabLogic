import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = new URL('../', import.meta.url);
const catalogue = JSON.parse(readFileSync(new URL('src/data/environmentalCatalogue.json', root), 'utf8'));
const destination = fileURLToPath(new URL('supabase/migrations/20261216001500_expand_environmental_catalogue.sql', root));
const quote = s => "'" + s.replaceAll("'", "''") + "'";
const rows = values => values.map(row => '  (' + row.map(quote).join(', ') + ')').join(',\n');
const groups = catalogue.profiles.map(p => [
  '{' + p.matrices.join(',') + '}', p.methodCode, p.unit, p.basis, JSON.stringify(p.parameters)
]);
const migration = `-- Environmental starter profiles: reference methods and units, not approved analytical configurations.
INSERT INTO public.methods (code, name, organization, description, organization_id)
SELECT v.code, v.name, v.organization, v.description, NULL
FROM (VALUES
${rows(catalogue.methods.map(m => [m.code, m.name, m.organization, m.description]))}
) AS v(code, name, organization, description)
ON CONFLICT (organization_id, code) DO NOTHING;

INSERT INTO public.parameters (name, abbreviation, lab_section, analyte_group, result_type, organization_id)
SELECT v.name, v.abbreviation, v.lab_section::public.lab_section, v.analyte_group, 'numeric', NULL
FROM (VALUES
${rows(catalogue.parameters.map(p => [p.name, p.abbreviation, p.labSection, p.analyteGroup]))}
) AS v(name, abbreviation, lab_section, analyte_group)
WHERE NOT EXISTS (
  SELECT 1 FROM public.parameters p WHERE p.organization_id IS NULL
    AND lower(btrim(p.name))=lower(btrim(v.name)) AND p.lab_section=v.lab_section::public.lab_section
);

CREATE TABLE public.starter_matrix_profiles (
  matrix public.matrix_type NOT NULL CHECK (matrix <> 'water'),
  parameter_name text NOT NULL,
  lab_section public.lab_section NOT NULL,
  method_code text NOT NULL,
  reporting_unit text NOT NULL CHECK (btrim(reporting_unit) <> ''),
  reporting_basis text NOT NULL,
  PRIMARY KEY (matrix, parameter_name, lab_section)
);
ALTER TABLE public.starter_matrix_profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.starter_matrix_profiles FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.starter_matrix_profiles TO authenticated;
CREATE POLICY "Read environmental starter reference profiles" ON public.starter_matrix_profiles
  FOR SELECT TO authenticated USING (true);

INSERT INTO public.starter_matrix_profiles (matrix, parameter_name, lab_section, method_code, reporting_unit, reporting_basis)
SELECT matrices.matrix, p.name, p.lab_section, v.method_code, v.unit, v.basis
FROM (VALUES
${rows(groups)}
) AS v(matrices, method_code, unit, basis, parameters)
CROSS JOIN LATERAL unnest(v.matrices::public.matrix_type[]) AS matrices(matrix)
CROSS JOIN LATERAL jsonb_array_elements_text(v.parameters::jsonb) AS names(name)
JOIN public.parameters p ON p.organization_id IS NULL AND p.name = names.name
JOIN public.methods m ON m.organization_id IS NULL AND m.code = v.method_code;

-- A profile is never assignable as a test until a laboratory creates its own validated configuration.
`;
if (process.argv.includes('--check')) {
  if (readFileSync(destination, 'utf8') !== migration) {
    console.error('Environmental catalogue migration no longer matches the manifest');
    process.exitCode = 1;
  }
} else {
  writeFileSync(destination, migration);
}
