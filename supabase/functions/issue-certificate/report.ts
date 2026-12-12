// Server-side renderer. No user-supplied PDF, HTML, images or remote fonts.
import { jsPDF } from "npm:jspdf@4.2.1";

type Obj = Record<string, unknown>;
function obj(value: unknown): Obj {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Missing certificate evidence");
  return value as Obj;
}
function required(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) throw new Error("Missing certificate field");
  return value;
}
function optional(value: unknown): string {
  return value == null || value === "" ? "Not recorded" : required(value);
}
function numberText(value: unknown): string {
  if (typeof value !== "number" || !Number.isFinite(value)) throw new Error("Invalid analytical limit");
  return String(value);
}
const unitKey = (s: unknown) => required(s).normalize("NFKC").replace(/[µμ]/g, "u").replace(/\s/g, "");
const numeric = /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i;
function finite(s: string): boolean {
  if (numeric.test(s)) return Number.isFinite(Number(s));
  const n = /^([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*[x×]\s*10\s*\^\s*([+-]?\d+)$/i.exec(s);
  return !!n && Number.isFinite(Number(n[1]) * 10 ** Number(n[2]));
}
export function reportValue(value: unknown, metadata: unknown): string {
  const v = obj(value), m = obj(metadata);
  const entered = required(v.entered_value).trim();
  const q = typeof v.qualifier === "string" ? v.qualifier.trim() : "";
  const unit = unitKey(v.canonical_unit);
  if (unit !== unitKey(m.canonical_unit)) throw new Error("Recorded report unit mismatch");
  const same = unit === unitKey(v.entered_unit);
  const below = v.is_below_mdl === true;
  const bound = /^([<>])\s*(.+)$/.exec(entered);
  if (bound) {
    if (!same || !finite(bound[2].trim()) || (q && q !== bound[1]) || (below && bound[1] === ">")) throw new Error("Invalid qualified value");
    return entered;
  }
  if (q === "<" || q === ">") throw new Error("Missing reporting limit");
  if (/^ND$/i.test(entered)) {
    if (!same || (q && !["ND","non_detect"].includes(q))) throw new Error("Invalid non-detect");
    return "ND";
  }
  if (["ND","non_detect"].includes(q)) throw new Error("Conflicting non-detect");
  if (below || q === "below_mdl") {
    if (!same || !finite(entered) || q === "below_loq") throw new Error("Invalid below-MDL value");
    return "<MDL";
  }
  if (q === "below_loq") {
    if (!same || !finite(entered)) throw new Error("Invalid below-LOQ value");
    return "<LOQ";
  }
  if (same) return entered;
  const canonical = required(v.canonical_value_text);
  if (q || !finite(entered) || !numeric.test(canonical) || !Number.isFinite(Number(canonical))) throw new Error("Invalid converted value");
  return canonical;
}
// Standard font has limited glyphs. Fail closed on unsupported text instead
// of silently corrupting sample labels or analyte names. Explicit scientific
// typographic equivalents are supported.
function printable(s: string): string {
  const text = s.replace(/[₀₁₂₃₄₅₆₇₈₉]/g, c => String("₀₁₂₃₄₅₆₇₈₉".indexOf(c)))
    .replace(/[µμ]/g,"u").replace(/×/g,"x").replace(/°/g," deg ").replace(/[\r\n\t]/g," ");
  if (/[^\x20-\x7e]/.test(text)) throw new Error("Certificate contains text unsupported by the current PDF font");
  return text;
}
export function certificateLines(source: unknown): string[] {
  const m = obj(source);
  if (m.schema_version !== 1 || m.version !== 1 || typeof m.include_calculated !== "boolean" ||
      !Array.isArray(m.results) || !m.results.length) throw new Error("Invalid certificate manifest");
  const lines = [
    required(m.lab_name), "Laboratory address: " + optional(m.lab_address),
    "Certificate of analysis: " + required(m.certificate_number) + " | Version 1",
    "Recorded release date: " + required(m.release_date),
    "Client: " + required(m.client_name), "Client address: " + optional(m.client_address),
    "Project: " + required(m.project_code) + " / " + required(m.project_title),
    "Location: " + optional(m.location), "Collection: " + optional(m.collection_date) + " | Receipt: " + optional(m.receipt_date),
    "Analysis: " + optional(m.analysis_start) + " to " + optional(m.analysis_end),
    "Recorded release by: " + required(m.released_by),
    "Authenticated QA issuance authorization: " + required(m.issuer_name),
    "Authorization is an authenticated application record, not a cryptographic signature.",
    m.include_calculated ? "Approved calculated results included and labelled." :
      "Approved calculated results excluded by issuer (" + numberText(m.excluded_calculated_count) + ").",
    "Results relate to the identified samples only.", ""
  ];
  const ids = new Set<string>();
  for (const item of m.results) {
    const r = obj(item), md = obj(r.metadata), v = obj(r.analytical_value);
    const id = required(r.result_id);
    if (ids.has(id)) throw new Error("Duplicate result");
    ids.add(id);
    if (typeof v.is_calculated !== "boolean") throw new Error("Missing result basis");
    const mdl = numberText(md.mdl), loq = numberText(md.loq);
    if (Number(mdl)<0 || Number(loq)<Number(mdl)) throw new Error("Invalid analytical limits");
    lines.push(
      "Sample: " + required(r.sample_id) + " | Field ID: " + optional(r.field_id),
      "Matrix: " + required(r.matrix) + " | Depth: " + optional(r.depth),
      "Collection: " + optional(r.collection_date) + " | Location: " + optional(r.location),
      required(md.parameter_name) + " (" + required(md.parameter_abbr) + ") - " + (v.is_calculated ? "calculated" : "measured"),
      "Result: " + reportValue(v,md) + " " + required(v.canonical_unit),
      "MDL: " + mdl + " | LOQ: " + loq + " | Method: " + required(md.method_code),
      "Approved by: " + required(r.approver_name) + " | " + required(r.approved_at), ""
    );
  }
  return lines.map(printable);
}
export function renderCertificate(source: unknown): string {
  const doc = new jsPDF({unit:"mm",format:"a4",compress:true});
  const lines = certificateLines(source);
  doc.setFont("helvetica","normal");
  doc.setFontSize(10);
  let y = 17;
  for (const line of lines) {
    const wrapped: string[] = line ? doc.splitTextToSize(line,180) : [""];
    for (const part of wrapped) {
      if (y>277) { doc.addPage(); y=17; }
      doc.text(part,15,y);
      y+=5;
    }
  }
  const pages=doc.getNumberOfPages();
  for(let i=1;i<=pages;i++) {
    doc.setPage(i); doc.setFontSize(8);
    doc.text(required(obj(source).certificate_number)+" | Page "+i+" of "+pages,15,288);
  }
  const uri=doc.output("datauristring");
  const comma=uri.indexOf(",");
  if(comma<0) throw new Error("PDF generation failed");
  return uri.slice(comma+1);
}
