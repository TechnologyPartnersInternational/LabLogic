import { verifiedConvertedEntry, verifiedSameUnitPoint } from "../_shared/entryUnits.ts";
// Server-side renderer. No user-supplied PDF, HTML, compressed images or remote fonts.
import { recordedConditions } from "./conditions.ts";
import { formatScientificPdfText } from "../_shared/pdfScientificText.ts";
import { formatLabDate, formatLabTimestamp } from "../_shared/labDates.ts";
import { countCertificateSampleRecords } from "./sampleIdentity.ts";
import { formatBelowMdlValue, formatBelowLoqValue, formatQuantifiedValue } from "../_shared/reportingPrecision.ts";

type Obj = Record<string, unknown>;
function obj(value: unknown): Obj {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Missing certificate evidence");
  return value as Obj;
}
function required(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) throw new Error("Missing certificate field");
  return value;
}
function approvedTimestamp(value: unknown): string {
  const display = formatLabTimestamp(required(value));
  if (display === "Invalid recorded timestamp") throw new Error("Invalid recorded approval timestamp");
  return display;
}
// Analysis dates come only from the immutable approval snapshot. Do not
// substitute an entry, approval, issue or project-level date for missing evidence.
function analysisDate(value: unknown): string {
  if (value === null) return "Not recorded";
  const date = required(value);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || formatLabDate(date) === "Invalid recorded date")
    throw new Error("Invalid recorded analysis date");
  return date;
}
function optional(value: unknown): string {
  return value == null || value === "" ? "Not recorded" : required(value);
}
function recordedText(value: unknown): string {
  if (value == null || (typeof value === "string" && !value.trim())) return "Not recorded";
  return required(value);
}
function countText(value: unknown, allowZero: boolean): string {
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < (allowZero ? 0 : 1))
    throw new Error("Invalid recorded count");
  return String(value);
}
function recordedContainers(value: unknown): string {
  if (value == null) return "Not recorded";
  if (!Array.isArray(value)) throw new Error("Invalid recorded containers");
  return value.length ? value.map(required).join(", ") : "Not recorded";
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
  const canonicalText = v.canonical_value_text == null ? null : required(v.canonical_value_text);
  const converted=!same&&verifiedConvertedEntry(entered,required(v.entered_unit),required(v.canonical_unit),canonicalText)&&Array.isArray(m.allowed_units)&&m.allowed_units.includes(v.entered_unit);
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
  if (q === "Nil") {
    if (!same || !/^nil$/i.test(entered) || v.canonical_value_text !== null || v.is_below_mdl !== false) throw new Error("Invalid qualitative Nil");
    return entered;
  }
  if (below || q === "below_mdl") {
    if ((!same&&!converted) || !finite(entered) || q === "below_loq") throw new Error("Invalid below-MDL value");
    return formatBelowMdlValue(same?entered:canonicalText!, canonicalText, m, converted || (same && verifiedSameUnitPoint(entered,required(v.canonical_unit),canonicalText)));
  }
  if (q === "below_loq") {
    if ((!same&&!converted) || !finite(entered)) throw new Error("Invalid below-LOQ value");
    return formatBelowLoqValue(canonicalText,m,converted || (same && verifiedSameUnitPoint(entered,required(v.canonical_unit),canonicalText)));
  }
  if (same) return !q && finite(entered) ? formatQuantifiedValue(entered, canonicalText, m) : entered;
  const canonical = required(v.canonical_value_text);
  if ((Array.isArray(m.allowed_units)&&!converted) || q || !finite(entered) || !numeric.test(canonical) || !Number.isFinite(Number(canonical))) throw new Error("Invalid converted value");
  return formatQuantifiedValue(canonical, canonical, m);
}
export interface CertificateRecord {
  groupKey: string;
  groupLabel: string;
  sampleLines: string[];
  resultLines: string[];
  unit: string;
  metadataLines: string[];
}

/** Structure validated manifest data before layout. Group keys use the exact
 * recorded values, not display text, and result evidence is never merged. */
export function certificateSections(source: unknown): {header:string[];records:CertificateRecord[]} {
  const m = obj(source);
  if (m.schema_version !== 1 || typeof m.version !== "number" || !Number.isInteger(m.version) || m.version<1 || m.version>1000 || typeof m.include_calculated !== "boolean" ||
      !Array.isArray(m.results) || !m.results.length) throw new Error("Invalid certificate manifest");
  const conditions=m.report_metadata_version===2;
  const extended=m.report_metadata_version===1 || conditions;
  if (m.report_metadata_version !== undefined && !extended) throw new Error("Invalid reporting metadata version");
  if (extended) {
    countText(m.sample_count,false);
    const sampleCount = conditions ? countCertificateSampleRecords(m.results) : new Set(m.results.map(item => required(obj(item).sample_id))).size;
    if (sampleCount !== m.sample_count) throw new Error("Certificate sample count mismatch");
  }
  const cancelled: string[] = [];
  if (m.cancelled_samples!==undefined) {
    if(!Array.isArray(m.cancelled_samples)||!conditions) throw new Error("Invalid cancelled sample evidence");
    const active=new Set(m.results.map(item=>required(obj(item).sample_record_id)));
    const seen=new Set<string>();
    for(const value of m.cancelled_samples) {
      const item=obj(value), id=required(item.sample_record_id);
      if(active.has(id)||seen.has(id)) throw new Error("Duplicate or active cancelled sample");
      seen.add(id);
      cancelled.push("Cancelled sample: "+required(item.sample_id)+" (excluded from analytical results).");
    }
  }
  const scoped=m.report_kind!==undefined;
  if (scoped && (m.version!==1 || !conditions || (m.report_kind!=="interim" && m.report_kind!=="partial") ||
      !Array.isArray(m.omitted_samples) || !m.omitted_samples.length)) throw new Error("Invalid scoped report");
  const reportTitle=scoped ? (m.report_kind==="interim" ? "INTERIM REPORT" : "PARTIAL REPORT") : "Certificate of analysis";
  const omitted:string[]=[];
  if (scoped) {
    const active=new Set(m.results.map(item=>required(obj(item).sample_record_id)));
    for (const row of m.omitted_samples as unknown[]) {
      const s=obj(row), id=required(s.sample_record_id);
      if(active.has(id)) throw new Error("Duplicate or included omitted sample");
      active.add(id);
      omitted.push("Not included: "+required(s.sample_id)+" | Recorded status: "+required(s.status));
    }
  }
  const prior:string[]=[];
  if(m.prior_scoped_reports!==undefined) {
    if(scoped||!Array.isArray(m.prior_scoped_reports)) throw new Error("Invalid prior report evidence");
    for(const n of m.prior_scoped_reports) {
      const number=required(n);
      if(!/^(IR|PR)-[A-F0-9]{32}$/.test(number)) throw new Error("Invalid prior report reference");
      prior.push("Related earlier scoped report: "+number);
    }
  }
  const amended=m.version>1;
  if (amended && (m.amends_version!==m.version-1 || m.original_certificate_number!==m.certificate_number ||
      typeof m.amendment_reason!=="string" || !m.amendment_reason.trim() || m.amendment_reason.length>500 ||
      typeof m.amendment_date!=="string" || !/^\d{4}-\d{2}-\d{2}$/.test(m.amendment_date))) throw new Error("Invalid amendment evidence");
  const analytical=m.amendment_kind==="analytical";
  if(m.amendment_kind!==undefined&&(!amended||!analytical||
    typeof m.analytical_amendment_request_id!=="string"||typeof m.analytical_source_pdf_sha256!=="string"||
    !/^[a-f0-9]{64}$/.test(m.analytical_source_pdf_sha256))) throw new Error("Invalid analytical amendment evidence");
  const lines = [
    required(m.lab_name), "Laboratory address: " + recordedText(m.lab_address),
    ...(Object.prototype.hasOwnProperty.call(m,'lab_phone') ? ["Laboratory phone: " + recordedText(m.lab_phone)] : []),
    ...(Object.prototype.hasOwnProperty.call(m,'lab_email') ? ["Laboratory email: " + recordedText(m.lab_email)] : []),
    ...(Object.prototype.hasOwnProperty.call(m,'lab_accreditation') ? ["Recorded accreditation: " + recordedText(m.lab_accreditation)] : []),
    ...(Object.prototype.hasOwnProperty.call(m,'lab_manager_name') ? ["Recorded laboratory manager (contact): " + recordedText(m.lab_manager_name)] : []),
    ...(Object.prototype.hasOwnProperty.call(m,'lab_qa_contact_name') ? ["Recorded QA contact: " + recordedText(m.lab_qa_contact_name)] : []),
    reportTitle + ": " + required(m.certificate_number) + " | Version " + m.version,
    ...(scoped?["NOT A FINAL CERTIFICATE - project remains incomplete or only a selected scope is reported.",
      "Final project certificate reference (when issued): "+required(m.final_certificate_number),
      "Only the independently approved samples listed below are reported.",...omitted]:prior),
    ...(amended ? ["AMENDED CERTIFICATE - supersedes version " + m.amends_version,
      "Original certificate: " + required(m.original_certificate_number) + " | Version 1",
      "Amendment date: " + required(m.amendment_date),
      (analytical ? "Reason (analytical correction): " : "Reason (reporting scope only): ") + required(m.amendment_reason)] : []),
    ...(scoped ? ["Scoped report issue date: "+required(m.release_date)] :
      ["Recorded release date: "+required(m.release_date),"Certificate issue date: "+required(m.release_date)]),
    "Client: " + required(m.client_name), "Client address: " + optional(m.client_address),
    "Project: " + required(m.project_code) + " / " + required(m.project_title),
    ...(Object.prototype.hasOwnProperty.call(m, "regulatory_program") ? ["Regulatory programme: " + recordedText(m.regulatory_program)] : []),
    "Location: " + optional(m.location), "Collection: " + optional(m.collection_date) + " | Receipt: " + optional(m.receipt_date),
    "Analysis: " + optional(m.analysis_start) + " to " + optional(m.analysis_end),
    ...(extended ? [
      "Number of samples: " + countText(m.sample_count,false),
      "Sampled by: " + recordedText(m.sampler_name) + " | Company: " + recordedText(m.sampler_company)
    ] : []),
    ...(scoped?[]:["Recorded release by: "+required(m.released_by)]),
    "Authenticated QA issuance authorization: " + required(m.issuer_name),
    "Authorization is an authenticated application record, not a cryptographic signature.",
    m.include_calculated ? "Approved calculated results included and labelled." :
      "Approved calculated results excluded by issuer (" + numberText(m.excluded_calculated_count) + ").",
    ...cancelled,
    "Results relate to the identified samples only.", ""
  ];
  const records: CertificateRecord[] = [];
  const ids = new Set<string>();
  for (const item of m.results) {
    const r = obj(item), md = obj(r.metadata), v = obj(r.analytical_value);
    const id = required(r.result_id);
    if (ids.has(id)) throw new Error("Duplicate result");
    ids.add(id);
    if (typeof v.is_calculated !== "boolean" || (!m.include_calculated && v.is_calculated)) throw new Error("Invalid result basis for certificate scope");
    if (conditions && (!Object.prototype.hasOwnProperty.call(r,"sample_condition") || !Object.prototype.hasOwnProperty.call(r,"preservation_type")))
      throw new Error("Missing recorded sample condition evidence");
    const mdl = required(md.mdl_text), loq = required(md.loq_text);
    if (!numeric.test(mdl) || !numeric.test(loq) || !finite(mdl) || !finite(loq)) throw new Error("Invalid analytical limits");
    if (Number(mdl)<0 || Number(loq)<Number(mdl)) throw new Error("Invalid analytical limits");
    const sampleLines = [
      "Sample: " + required(r.sample_id) + " | Field ID: " + optional(r.field_id),
      "Matrix: " + required(r.matrix) + " | Depth: " + optional(r.depth),
      "Collection: " + optional(r.collection_date) + " | Location: " + optional(r.location),
      ...(extended ? [
        "Sampling type: " + recordedText(r.sampling_type) + " | Time: " + recordedText(r.collection_time),
        "Containers: " + recordedContainers(r.container_types) + " | Count: " + (r.container_count == null ? "Not recorded" : countText(r.container_count,true))
      ] : []),
      ...(conditions ? ["Sample condition: " + recordedConditions(r.sample_condition),
        "Preservation: " + recordedText(r.preservation_type)] : [])
    ];
    const resultLines = [
      required(md.parameter_name) + " (" + required(md.parameter_abbr) + ") - " + (v.is_calculated ? "calculated" : "measured"),
      "Result: " + reportValue(v,md) + " " + required(v.canonical_unit)
    ];
    const metadataLines = [
      ...(r.analytical_correction!==undefined ? ["Analytical correction: "+required(obj(r.analytical_correction).reason)] : []),
      ...(Object.prototype.hasOwnProperty.call(v,"analysis_date") ? [
        "Recorded analysis date: " + analysisDate(v.analysis_date)
      ] : []),
      "MDL: " + mdl + " | LOQ: " + loq + " | Method: " + required(md.method_code),
      "Approved by: " + required(r.approver_name) + " | " + approvedTimestamp(r.approved_at)
    ];
    records.push({
      groupKey: JSON.stringify([r.matrix,r.location ?? null]),
      groupLabel: formatScientificPdfText("Matrix: " + required(r.matrix) + " | Location: " + optional(r.location)),
      sampleLines: sampleLines.map(formatScientificPdfText),
      resultLines: resultLines.map(formatScientificPdfText),
      unit: formatScientificPdfText(required(v.canonical_unit)),
      metadataLines: metadataLines.map(formatScientificPdfText),
    });
  }
  return {header:lines.map(formatScientificPdfText),records};
}

/** Stable linear evidence representation, independent of presentation order. */
export function certificateLines(source: unknown): string[] {
  const {header,records}=certificateSections(source);
  return [...header,...records.flatMap(record=>[
    ...record.sampleLines,...record.resultLines,...record.metadataLines,""
  ])];
}
