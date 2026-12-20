import { certificateSections, type CertificateRecord } from "./content.ts";
import { decodeCertificateLogo, type CertificateLogoRaster } from "../_shared/certificateLogo.ts";
interface CertificatePdf {
  setFont(name:string,style:string): unknown;
  setFontSize(size:number): unknown;
  splitTextToSize(text:string,width:number): string[];
  addPage(): unknown;
  addImage(image: CertificateLogoRaster, format:string, x:number, y:number, w:number, h:number, alias:string): unknown;
  text(text:string,x:number,y:number): unknown;
  rect(x:number,y:number,w:number,h:number): unknown;
  getNumberOfPages(): number;
  setPage(page:number): unknown;
  output(type:"datauristring"): string;
}
export function renderCertificateWith(source: unknown, doc: CertificatePdf): string {
  const {header,records}=certificateSections(source);
  const rawLogo=(source as Record<string,unknown>).lab_certificate_logo_rgb;
  const logo=rawLogo===undefined?null:decodeCertificateLogo(rawLogo);
  doc.setFont("helvetica","normal");
  const identity=header[0];
  const certificate=header.slice(1).find(line=>/^(Certificate of analysis|INTERIM REPORT|PARTIAL REPORT): /.test(line));
  if(!certificate)throw new Error("Certificate identity unavailable");
  doc.setFontSize(8);
  const nameFooter=doc.splitTextToSize("Laboratory: "+identity,180);
  const reservedFooterLines=nameFooter.length+doc.splitTextToSize(certificate+" | Page 999999 of 999999",180).length;
  const footerTop=288-(reservedFooterLines-1)*4;
  if(footerTop<220)throw new Error("Certificate identity too long to render safely");
  doc.setFontSize(10);
  const top=logo?38:17,bottom=footerTop-7,step=5;
  const drawLogo=()=>{if(logo)doc.addImage(logo,"RGBA",15,7,48,24,"certificate-brand-v1");};
  drawLogo();
  let y=top;
  const nextPage=()=>{doc.addPage();drawLogo();y=top;};
  const draw=(line:string,x=15)=>{doc.text(line,x,y);y+=step;};
  const capacity=()=>Math.max(0,Math.floor((bottom-y)/step)+1);
  const wrap=(lines:readonly string[],width=180)=>lines.flatMap(line=>doc.splitTextToSize(line,width));
  for(const part of wrap(header.filter(line=>line!==""))){
    if(!capacity()){nextPage();draw("Certificate details (continued)");}
    draw(part);
  }
  if(capacity())y+=step;

  // Group by the original matrix/location pair, not a display label or a
  // parameter name. Do not pivot or deduplicate independently approved rows.
  const groups=new Map<string,{label:string;records:CertificateRecord[]}>();
  for(const record of records){
    const group=groups.get(record.groupKey);
    if(group)group.records.push(record);
    else groups.set(record.groupKey,{label:record.groupLabel,records:[record]});
  }
  let number=0,groupNumber=0;
  for(const group of groups.values()){
    groupNumber++;
    const ordinal=`Matrix/location group ${groupNumber} of ${groups.size}`;
    const groupDetail=wrap([group.label]);
    // An exceptionally long location is still printed in its entirety in
    // the sample record. Keep the repeated page heading bounded.
    const heading=[ordinal,...(groupDetail.length<=3?groupDetail:["See full matrix and location in the sample record."])];
    const drawGroup=()=>{for(const part of heading)draw(part);};
    let groupOnPage=false;
    for(const record of group.records){
      number++;
      const label=`Result record ${number} of ${records.length}`;
      const sample=wrap(record.sampleLines);
      const rows=record.resultLines.map(line=>wrap([line],174));
      const metadata=wrap([`Unit: ${record.unit}`, ...record.metadataLines]);
      const count=1+sample.length+1+rows.reduce((n,row)=>n+row.length,0)+1+metadata.length;
      const freshCapacity=Math.floor((bottom-top)/step)+1-heading.length;
      // Keep ordinary records together; only genuinely oversized evidence
      // is split, with group and record identity repeated on continuation.
      if((count<=freshCapacity && count+(groupOnPage?0:heading.length)>capacity()) ||
        capacity()<(groupOnPage?0:heading.length)+2){nextPage();groupOnPage=false;}
      if(!groupOnPage){drawGroup();groupOnPage=true;}
      draw(label);
      const continued=()=>{nextPage();drawGroup();draw(label+" (continued)");};
      const bodyLine=(part:string)=>{if(!capacity())continued();draw(part);};
      for(const part of sample)bodyLine(part);
      // One explicit results table per approved record. The complete row
      // remains attributable to its sample, and reporting metadata follows
      // the table rather than being a result row.
      if(capacity()<2)continued();
      draw("Analytical result");
      for(const row of rows){
        let at=0;
        while(at<row.length){
          if(!capacity())continued();
          const take=Math.min(row.length-at,capacity());
          doc.rect(15,y-4,180,take*step);
          for(const part of row.slice(at,at+take))draw(part,18);
          at+=take;
        }
      }
      if(capacity()<2)continued();
      draw("Reporting metadata");
      for(const part of metadata)bodyLine(part);
      if(capacity())y+=step;
    }
  }
  const pages=doc.getNumberOfPages();
  for(let i=1;i<=pages;i++){
    doc.setPage(i);doc.setFontSize(8);
    const footer=[...nameFooter,...doc.splitTextToSize(certificate+" | Page "+i+" of "+pages,180)];
    if(footer.length>reservedFooterLines)throw new Error("Certificate footer overflow");
    for(let j=0;j<footer.length;j++)doc.text(footer[j],15,footerTop+j*4);
  }
  const uri=doc.output("datauristring"),comma=uri.indexOf(",");
  if(comma<0)throw new Error("PDF generation failed");
  return uri.slice(comma+1);
}
