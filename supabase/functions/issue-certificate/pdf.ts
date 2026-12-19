import { certificateLines } from "./content.ts";
import { decodeCertificateLogo, type CertificateLogoRaster } from "../_shared/certificateLogo.ts";
interface CertificatePdf {
  setFont(name:string,style:string): unknown;
  setFontSize(size:number): unknown;
  splitTextToSize(text:string,width:number): string[];
  addPage(): unknown;
  addImage(image: CertificateLogoRaster, format:string, x:number, y:number, w:number, h:number, alias:string): unknown;
  text(text:string,x:number,y:number): unknown;
  getNumberOfPages(): number;
  setPage(page:number): unknown;
  output(type:"datauristring"): string;
}
export function renderCertificateWith(source: unknown, doc: CertificatePdf): string {
  const lines = certificateLines(source);
  const rawLogo = (source as Record<string,unknown>).lab_certificate_logo_rgb;
  const logo = rawLogo === undefined ? null : decodeCertificateLogo(rawLogo);
  doc.setFont("helvetica","normal");
  // Contact fields are optional, so their positions cannot identify the
  // certificate. The validated first line is the registered laboratory.
  const identity = lines[0];
  const certificate = lines.slice(1).find(line => line.startsWith("Certificate of analysis: "));
  if (!certificate) throw new Error("Certificate identity unavailable");
  doc.setFontSize(8);
  const nameFooter = doc.splitTextToSize("Laboratory: " + identity,180);
  const reservedFooterLines = nameFooter.length +
    doc.splitTextToSize(certificate + " | Page 999999 of 999999",180).length;
  const footerTop = 288 - (reservedFooterLines - 1) * 4;
  if (footerTop < 220) throw new Error("Certificate identity too long to render safely");
  doc.setFontSize(10);
  const top=logo ? 38 : 17, bottom=footerTop-7, step=5;
  const drawLogo=()=>{if(logo)doc.addImage(logo,"RGBA",15,7,48,24,"certificate-brand-v1");};
  drawLogo();
  let y=top;
  const nextPage=()=>{doc.addPage();drawLogo();y=top;};
  const draw=(line:string)=>{doc.text(line,15,y);y+=step;};
  // Blank lines delimit the manifest header and each complete analytical
  // record. Keep a record together whenever it fits on a single page.
  const blocks:string[][]=[[]];
  for(const line of lines){
    if(line===""){if(blocks[blocks.length-1].length)blocks.push([]);}
    else blocks[blocks.length-1].push(line);
  }
  if(!blocks[blocks.length-1].length)blocks.pop();
  const total=blocks.length-1;
  for(let i=0;i<blocks.length;i++){
    const label=i===0?"Certificate details":"Result record "+i+" of "+total;
    const wrapped=blocks[i].flatMap(line=>doc.splitTextToSize(line,180));
    const recordLines=wrapped.length+(i===0?0:1);
    if(y!==top && (recordLines>Math.floor((bottom-y)/step)+1))nextPage();
    if(i!==0)draw(label);
    for(const part of wrapped){
      if(y>bottom){nextPage();draw(label+" (continued)");}
      draw(part);
    }
    // Separation without accidentally creating a blank page.
    if(y<=bottom)y+=step;
  }
  const pages=doc.getNumberOfPages();
  for(let i=1;i<=pages;i++) {
    doc.setPage(i); doc.setFontSize(8);
    const footer = [...nameFooter, ...doc.splitTextToSize(certificate+" | Page "+i+" of "+pages,180)];
    if (footer.length > reservedFooterLines) throw new Error("Certificate footer overflow");
    for (let j=0;j<footer.length;j++) doc.text(footer[j],15,footerTop+j*4);
  }
  const uri=doc.output("datauristring");
  const comma=uri.indexOf(",");
  if(comma<0) throw new Error("PDF generation failed");
  return uri.slice(comma+1);
}
