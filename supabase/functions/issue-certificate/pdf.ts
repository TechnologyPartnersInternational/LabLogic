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
  const top=17, bottom=277, step=5;
  let y=top;
  const nextPage=()=>{doc.addPage();y=top;};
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
    doc.text(lines[2]+" | Page "+i+" of "+pages,15,288);
  }
  const uri=doc.output("datauristring");
  const comma=uri.indexOf(",");
  if(comma<0) throw new Error("PDF generation failed");
  return uri.slice(comma+1);
}
