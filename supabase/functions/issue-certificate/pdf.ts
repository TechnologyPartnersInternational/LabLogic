import { certificateLines } from "./content.ts";
interface CertificatePdf {
  setFont(name:string,style:string): unknown;
  setFontSize(size:number): unknown;
  splitTextToSize(text:string,width:number): string[];
  addPage(): unknown;
  text(text:string,x:number,y:number): unknown;
  getNumberOfPages(): number;
  setPage(page:number): unknown;
  output(type:"datauristring"): string;
}
export function renderCertificateWith(source: unknown, doc: CertificatePdf): string {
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
