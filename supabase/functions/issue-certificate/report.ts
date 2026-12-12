import { jsPDF } from "npm:jspdf@4.2.1";
import { certificateLines } from "./content.ts";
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
    doc.text(lines[2].split(" | Version")[0]+" | Page "+i+" of "+pages,15,288);
  }
  const uri=doc.output("datauristring");
  const comma=uri.indexOf(",");
  if(comma<0) throw new Error("PDF generation failed");
  return uri.slice(comma+1);
}
