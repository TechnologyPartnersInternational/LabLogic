// Helvetica's WinAnsi font has the micro, multiplication and degree signs,
// and superscript 1–3. Never flatten a scientific exponent to ordinary digits.
// Other script runs use explicit, unambiguous notation until a Unicode font
// and its full layout have been approved. Unsupported text fails closed.
export function formatScientificPdfText(s: string): string {
  const sub = "₀₁₂₃₄₅₆₇₈₉₊₋";
  const sup = "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻";
  const plain = "0123456789+-";
  const text = s.normalize("NFC")
    .replace(/[₀₁₂₃₄₅₆₇₈₉₊₋]+/g, run => "_(" + [...run].map(c => plain[sub.indexOf(c)]).join("") + ")")
    .replace(/[⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻]+/g, run => /^[¹²³]+$/.test(run) ? run : "^(" + [...run].map(c => plain[sup.indexOf(c)]).join("") + ")")
    .replace(/μ/g, "µ").replace(/−/g, "-").replace(/[\r\n\t\u00a0]/g, " ");
  if (/[^\x20-\x7eµ×°¹²³\u00c0-\u00ff]/.test(text)) throw new Error("Certificate contains text unsupported by the current PDF font");
  return text;
}
