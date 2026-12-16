import { readFileSync, writeFileSync } from 'node:fs';
const data = JSON.parse(readFileSync(new URL('../src/data/industryStarterPacks.json', import.meta.url), 'utf8'));
const destination = new URL('../supabase/migrations/20261216004500_industry_catalogue_rows.sql', import.meta.url);
const quote = v => "'" + v.replaceAll("'", "''") + "'";
const rows = values => values.map(row => '  (' + row.map(quote).join(', ') + ')').join(',\n');
const methods = new Map(data.methods.map(m=>[m.code,m]));
const migration = `INSERT INTO public.starter_packs(id,name,description) VALUES
${rows(data.packs.map(p=>[p.id,p.name,p.description]))};

INSERT INTO public.starter_pack_matrices(pack_id,code,label) VALUES
${rows(data.packs.flatMap(p=>p.matrices.map(m=>[p.id,m.code,m.label])))};

INSERT INTO public.industry_starter_profiles(pack_id,matrix,parameter_name,abbreviation,lab_section,analyte_group,result_type,method_code,method_name,method_organization,method_description,reporting_unit,reporting_basis)
SELECT pack_id, m.matrix, parameter_name, abbreviation, lab_section::public.lab_section, analyte_group, result_type::public.result_type,
  method_code, method_name, method_organization, method_description, reporting_unit, reporting_basis
FROM (VALUES
${rows(data.packs.flatMap(p=>p.profiles.map(g=>{
 const method=methods.get(g.methodCode);
 return [p.id,'{'+g.matrices.join(',')+'}',g.parameterName,g.abbreviation,g.labSection,g.analyteGroup,g.resultType,method.code,method.name,method.organization,method.description,g.unit,g.basis];
})))}
) AS v(pack_id,matrices,parameter_name,abbreviation,lab_section,analyte_group,result_type,method_code,method_name,method_organization,method_description,reporting_unit,reporting_basis)
CROSS JOIN LATERAL unnest(v.matrices::text[]) AS m(matrix);
`;
if(process.argv.includes('--check')){
 if(readFileSync(destination,'utf8')!==migration){console.error('Industry catalogue rows do not match manifest');process.exitCode=1;}
}else writeFileSync(destination,migration);
