import { jsPDF } from "npm:jspdf@4.2.1";
import { renderCertificateWith } from "./pdf.ts";
export function renderCertificate(source: unknown): string {
  return renderCertificateWith(source,new jsPDF({unit:"mm",format:"a4",compress:true}));
}
