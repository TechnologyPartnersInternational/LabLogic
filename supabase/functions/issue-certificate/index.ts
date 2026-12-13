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
    const {projectId,includeCalculated,confirmAuthorization,expectedActor,expectedLab,expectedVersion,amendmentReason}=input as Record<string,unknown>;
    if(typeof projectId!=="string" || !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(projectId) || typeof includeCalculated!=="boolean" || confirmAuthorization!==true)
      return respond(400,{error:"Project and explicit reporting decision required"});
    // Bind confirmation to the intended identity even if the session changes during a request.
    if (expectedActor!==user.id || typeof expectedLab!=="string" ||
        !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(expectedLab))
      return respond(409,{error:"Certificate authorization identity changed"});
    const server=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
    const args={_actor:user.id,_project_id:projectId,_include_calculated:includeCalculated};
    const amendment=expectedVersion!==undefined || amendmentReason!==undefined;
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
