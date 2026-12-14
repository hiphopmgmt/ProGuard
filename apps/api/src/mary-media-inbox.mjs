import { retrieveWhatsAppMedia } from "./mary-media-download.mjs";
import { structuredReview } from "./mary-media-evidence.mjs";
import { mediaLocalReady, reviewLocalMedia } from "./mary-media-local.mjs";

const uuid = value => typeof value==="string" && /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(value);
const numeric = value => typeof value==="string" && /^\d{1,32}$/.test(value);
const structured = kind => kind==="contact" || kind==="location";

export function mediaInboxIssues(env) {
  const issues=[];
  if(env.MARY_MULTIMODAL_PRIVACY_APPROVED!=="true")issues.push("Media privacy approval missing");
  if(!numeric(env.META_WA_ACCOUNT_ID)||!numeric(env.META_WA_RECIPIENT_ID))issues.push("Media account invalid");
  if(!/^v\d{1,2}\.0$/.test(env.META_GRAPH_VERSION||"") || !env.META_WA_ACCESS_TOKEN?.trim())issues.push("Media retrieval unavailable");
  if(!mediaLocalReady(env,"video/mp4")||!mediaLocalReady(env,"application/pdf"))issues.push("Local media decoders unavailable");
  return issues;
}

// The worker receives a single time-limited job after database consent checks.
// Meta credentials are only used to fetch the signed media. Neither media bytes
// nor review text are sent to inference services, the ERP command path or logs.
export async function runMediaInbox(db,env,fetcher=fetch) {
  if(env.MARY_WHATSAPP_MEDIA_ENABLED!=="true")return {submitted:0,failed:0,disabled:true};
  if(mediaInboxIssues(env).length)return {submitted:0,failed:0,unavailable:true,reason:"config"};
  const config={account:env.META_WA_ACCOUNT_ID,recipient:env.META_WA_RECIPIENT_ID,
    version:env.META_GRAPH_VERSION,token:env.META_WA_ACCESS_TOKEN.trim()};
  const {data:job,error}=await db.rpc("mary_media_claim",{p_account:config.account,p_recipient:config.recipient});
  if(error)throw Error("Media claim failed");
  if(job===null)return {submitted:0,failed:0};
  if(!uuid(job?.inbox_id)||!uuid(job.lease)||job.account!==config.account||job.recipient!==config.recipient||
     !["video","document","image","contact","location"].includes(job.kind)||job.details?.kind!==job.kind||
     (structured(job.kind)?job.media_id!==null:!numeric(job.media_id)))throw Error("Invalid media claim");
  let result=null, failure=null;
  try{
    if(structured(job.kind))result=structuredReview(job.details);
    else{
      const file=await retrieveWhatsAppMedia({account:job.account,recipient:job.recipient,media:job.media_id,kind:job.kind},config,fetcher);
      result=await reviewLocalMedia({bytes:file.bytes,mime:file.mime,caption:job.details.caption,consent:true},env);
    }
  }catch(e){
    failure=["decode","format","duration","document","busy","config","timeout"].includes(e?.code)?e.code:"unavailable";
  }
  const finished=await db.rpc("mary_media_finish",{
    p_inbox:job.inbox_id, p_lease:job.lease, p_review:result, p_error:failure,
  });
  if(finished.error||finished.data!==true||result===null)return {submitted:0,failed:1};
  return {submitted:1,failed:0};
}
