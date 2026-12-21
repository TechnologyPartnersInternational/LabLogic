import { createClient } from "npm:@supabase/supabase-js@2.91.0";
import { allowedOrigins, corsHeadersFor } from "../send-invitation/auth.ts";
import { renderCertificate } from "./report.ts";

const origins = allowedOrigins(Deno.env.get("APP_URL"));
Deno.serve(async (req: Request): Promise<Response> => {
  const origin = req.headers.get("Origin");
  const cors = corsHeadersFor(origin, origins);
  const respond = (status: number, value: object) => new Response(JSON.stringify(value), {
    status, headers: {...cors, "Content-Type":"application/json","Cache-Control":"no-store"}
  });
  if (req.method === "OPTIONS") return new Response(null,{headers:cors});
  if (req.method !== "POST") return respond(405,{error:"Method not allowed"});
  try {
    const token = req.headers.get("Authorization")?.match(/^Bearer (.+)$/i)?.[1];
    if (!token) return respond(401,{error:"Authentication required"});
    const url=Deno.env.get("SUPABASE_URL"), anon=Deno.env.get("SUPABASE_ANON_KEY"), service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anon || !service) return respond(503,{error:"Certificate service unavailable"});
    const client=createClient(url,anon,{auth:{persistSession:false,autoRefreshToken:false}});
    const {data:{user},error:authError}=await client.auth.getUser(token);
    if(authError || !user) return respond(401,{error:"Authentication required"});
    const input: unknown=await req.json();
    if(!input || typeof input!=="object" || Array.isArray(input)) return respond(400,{error:"Invalid request"});
    const {projectId,includeCalculated,confirmAuthorization,expectedActor,expectedLab,expectedVersion,amendmentReason,scopedReport,analyticalAmendment}=input as Record<string,unknown>;
    if(typeof projectId!=="string" || !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(projectId) || typeof includeCalculated!=="boolean" || confirmAuthorization!==true)
      return respond(400,{error:"Project and explicit reporting decision required"});
    // Bind confirmation to the intended identity even if the session changes during a request.
    if (expectedActor!==user.id || typeof expectedLab!=="string" ||
        !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(expectedLab))
      return respond(409,{error:"Certificate authorization identity changed"});
    const server=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
    const args={_actor:user.id,_project_id:projectId,_include_calculated:includeCalculated};
    const amendment=expectedVersion!==undefined || amendmentReason!==undefined;
    if(analyticalAmendment!==undefined) {
      if(amendment||scopedReport!==undefined||!analyticalAmendment||typeof analyticalAmendment!=="object"||Array.isArray(analyticalAmendment))
        return respond(400,{error:"Invalid analytical amendment"});
      const {requestId,sourceVersion,sourceHash,reason}=analyticalAmendment as Record<string,unknown>;
      if(typeof requestId!=="string"||!/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(requestId)||
        typeof sourceVersion!=="number"||!Number.isInteger(sourceVersion)||sourceVersion<1||sourceVersion>999||
        typeof sourceHash!=="string"||!/^[a-f0-9]{64}$/.test(sourceHash)||typeof reason!=="string"||!reason.trim()||reason.trim().length>500)
        return respond(400,{error:"Confirmed source and correction reason required"});
      const correctionArgs={...args,_request_id:requestId,_expected_version:sourceVersion,_source_pdf_sha256:sourceHash,_reason:reason};
      const {data:source,error}=await server.rpc("analytical_certificate_amendment_source",correctionArgs);
      if(error||typeof source!=="string")return respond(409,{error:"Current independently approved correction required"});
      const manifest=JSON.parse(source) as Record<string,unknown>;
      if(manifest.issuer_id!==expectedActor||manifest.organization_id!==expectedLab||manifest.project_id!==projectId||
        manifest.analytical_amendment_request_id!==requestId||manifest.analytical_source_pdf_sha256!==sourceHash||
        manifest.amends_version!==sourceVersion||manifest.version!==sourceVersion+1)
        return respond(409,{error:"Analytical amendment authorization changed"});
      const pdf=renderCertificate(manifest);
      const {data:number,error:storedError}=await server.rpc("store_analytical_certificate_amendment",{...correctionArgs,_manifest:source,_pdf_base64:pdf});
      if(storedError||typeof number!=="string")return respond(409,{error:"Correction issuance not confirmed; retrieve the latest version before retrying"});
      return respond(200,{number,version:sourceVersion+1,requestId});
    }
    if(scopedReport!==undefined) {
      if(amendment || !scopedReport || typeof scopedReport!=="object" || Array.isArray(scopedReport))
        return respond(400,{error:"Invalid scoped report"});
      const {id,kind,sampleIds,scopeToken}=scopedReport as Record<string,unknown>;
      const uuid=(s:unknown):s is string=>typeof s==="string" && /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(s);
      if(!uuid(id) || (kind!=="interim"&&kind!=="partial") || !Array.isArray(sampleIds) ||
         sampleIds.length<1||sampleIds.length>500||!sampleIds.every(uuid)||new Set(sampleIds).size!==sampleIds.length||
         typeof scopeToken!=="string"||!(/^[a-f0-9]{64}$/).test(scopeToken))
        return respond(400,{error:"Explicit report type and approved sample scope required"});
      const scopedArgs={...args,_report_id:id,_kind:kind,_sample_ids:sampleIds,_scope_token:scopeToken};
      const {data:source,error}=await server.rpc("scoped_report_source",scopedArgs);
      if(error||typeof source!=="string")return respond(409,{error:"Scoped report evidence or QA authorization unavailable"});
      const manifest=JSON.parse(source) as Record<string,unknown>;
      if(manifest.issuer_id!==expectedActor||manifest.organization_id!==expectedLab||manifest.project_id!==projectId||
         manifest.scoped_report_id!==id||manifest.report_kind!==kind||manifest.scope_token!==scopeToken)
        return respond(409,{error:"Scoped report authorization changed"});
      const pdf=renderCertificate(manifest);
      const {data:number,error:storedError}=await server.rpc("store_scoped_report",{...scopedArgs,_manifest:source,_pdf_base64:pdf});
      if(storedError||typeof number!=="string")return respond(409,{error:"Scoped issuance not confirmed; check stored report register before retrying"});
      return respond(200,{number,id,kind});
    }
    if(amendment && (typeof expectedVersion!=="number" || !Number.isInteger(expectedVersion) || expectedVersion<1 || expectedVersion>999 ||
       typeof amendmentReason!=="string" || !amendmentReason.trim() || amendmentReason.trim().length>500))
      return respond(400,{error:"Current certificate version and amendment reason required"});
    const amendmentArgs={...args,_expected_version:expectedVersion,_reason:amendmentReason};
    const {data:source,error:sourceError}=amendment
      ? await server.rpc("certificate_amendment_source",amendmentArgs)
      : await server.rpc("certificate_source",args);
    if(sourceError || typeof source!=="string") return respond(409,{error:"Certificate evidence or QA authorization unavailable"});
    const manifest=JSON.parse(source) as Record<string,unknown>;
    if (manifest.issuer_id!==expectedActor || manifest.organization_id!==expectedLab || manifest.project_id!==projectId)
      return respond(409,{error:"Certificate authorization scope changed"});
    const pdf=renderCertificate(manifest);
    const {data:number,error:storeError}=amendment
      ? await server.rpc("store_certificate_amendment",{...amendmentArgs,_manifest:source,_pdf_base64:pdf})
      : await server.rpc("store_first_certificate",{...args,_manifest:source,_pdf_base64:pdf});
    if(storeError || typeof number!=="string") return respond(409,{error:amendment?"Amendment not issued; retrieve latest version and verify evidence":"Certificate not issued; check whether an original already exists or evidence changed"});
    return respond(200,{number,version:amendment ? Number(expectedVersion)+1 : 1});
  } catch {
    // Never log analytical data, bearer tokens or renderer source.
    return respond(422,{error:"Certificate could not be rendered or issued. No unverified PDF was stored."});
  }
});
