// Local-only CPU review of an attachment. No remote fallback, no file names or
// model paths from the caller and no persistent sidecar files.
import { inspectMedia, inspectVideo, decodeText } from "./mary-media-policy.mjs";
import { hostFile, mediaError, pipe } from "./mary-media-native.mjs";
import { localReady, transcribeForReview } from "./mary-local-stt.mjs";
import { summarizeEvidence } from "./mary-media-evidence.mjs";

const imageTypes = new Map([
  ["image/png", ["png", "png"]],
  ["image/jpeg", ["jpg", "mjpeg"]],
  ["image/webp", ["webp", "webp"]],
]);
const videoTypes = new Map([["video/mp4", "mov"], ["video/webm", "matroska"]]);
const width=768, height=432, frameSize=width*height;
const maxFrames=6;
let occupied=false;

export function mediaLocalReady(env,mime){
  if(env.MARY_MEDIA_LOCAL_ENABLED!=="true" || env.MARY_MULTIMODAL_PRIVACY_APPROVED!=="true")return false;
  if(mime==="text/plain")return true;
  if(!hostFile(env.MARY_TESSERACT_BIN) || !["por","eng","por+eng","spa","spa+eng"].includes(env.MARY_OCR_LANG||"por"))return false;
  if(mime==="application/pdf")return [env.MARY_PDFINFO_BIN,env.MARY_PDFTOTEXT_BIN,env.MARY_PDFTOPPM_BIN].every(p=>hostFile(p));
  if(imageTypes.has(mime))return hostFile(env.MARY_FFMPEG_BIN);
  return videoTypes.has(mime) && hostFile(env.MARY_FFPROBE_BIN) && localReady(env);
}

function inputOptions(mime) {
  const demux=videoTypes.get(mime);
  if(!demux)throw mediaError("format");
  const seek=demux==="mov";
  return ["-v","error","-protocol_whitelist",seek?"cache,pipe":"pipe","-threads","1","-max_pixels","8294400","-f",demux,...(seek?["-read_ahead_limit","-1","-i","cache:pipe:0"]:["-i","pipe:0"])];
}

async function readText(bytes, env, run) {
  const tsv = await run(env.MARY_TESSERACT_BIN, [
    "stdin","stdout","-l",env.MARY_OCR_LANG || "por","--psm","6","tsv",
  ],bytes,5000,160000);
  const words=[];
  let uncertain=false;
  for(const line of tsv.toString("utf8").split("\n")){
    const fields=line.split("\t");
    if(fields[0]!=="5" || !fields[11]?.trim())continue;
    const score=Number(fields[10]);
    if(!Number.isFinite(score)||score<65)uncertain=true;
    if(score>=30)words.push(fields[11]);
  }
  return {text:words.join(" "),uncertain:uncertain||!words.length};
}

async function readPhoto(bytes,mime,env,run){
  const [ext,decoder]=imageTypes.get(mime);
  inspectMedia(bytes,"photo."+ext,mime);
  const pgm = await run(env.MARY_FFMPEG_BIN,[
    "-nostdin","-v","error","-xerror","-protocol_whitelist","pipe",
    "-threads","1","-max_pixels","12000000","-f","image2pipe","-c:v",decoder,
    "-i","pipe:0","-frames:v","1","-vf","scale=w='min(2048,iw)':h='min(2048,ih)':force_original_aspect_ratio=decrease,format=gray",
    "-threads","1","-f","image2pipe","-c:v","pgm","pipe:1",
  ],bytes,5000,4200000);
  if(pgm.subarray(0,2).toString()!=="P5")throw mediaError("decode");
  const read=await readText(pgm,env,run);
  return {kind:"image",observations:[{label:"Texto da imagem",text:read.text}],uncertain:read.uncertain,
    notes:["Leitura óptica local. Confira os demais elementos da imagem."]};
}

async function readDocument(bytes,mime,env,run){
  if(mime==="text/plain")return {kind:"document",observations:[{label:"Texto",text:decodeText(bytes)}]};
  inspectMedia(bytes,"file.pdf",mime);
  const properties=(await run(env.MARY_PDFINFO_BIN,["-"],bytes,4000,32768)).toString();
  const count=Number(/^Pages:\s+(\d+)\s*$/m.exec(properties)?.[1]);
  if(!Number.isInteger(count)||count<1||count>5||!/^Encrypted:\s+no\s*$/m.test(properties)||/^JavaScript:\s+yes/m.test(properties))
    throw mediaError("document");
  const observations=[];
  let uncertain=false;
  for(let n=1;n<=count;n++){
    const range=["-f",String(n),"-l",String(n)];
    let text=(await run(env.MARY_PDFTOTEXT_BIN,[...range,"-enc","UTF-8","-","-"],bytes,3000,64000)).toString().trim();
    let label="Página "+n;
    if(text.length<24){
      const pgm=await run(env.MARY_PDFTOPPM_BIN,[...range,"-singlefile","-scale-to","1700","-gray","-"],bytes,5000,3000000);
      if(pgm.subarray(0,2).toString()!=="P5")throw mediaError("decode");
      const read=await readText(pgm,env,run);
      uncertain||=read.uncertain;
      if(read.text){label+=" · OCR";text=read.text;}
    }
    if(text.length>1800)uncertain=true;
    observations.push({text,label});
  }
  return {kind:"document",observations,uncertain,notes:["PDF · "+count+" página(s). Confira os dados no original."]};
}

function difference(a,b){
  let delta=0;
  for(let i=0;i<a.length;i+=4)delta+=Math.abs(a[i]-b[i]);
  return delta*4/a.length;
}

async function readVideo(bytes,mime,env,run,locale) {
  inspectVideo(bytes,mime);
  const source=inputOptions(mime);
  const metadata = JSON.parse((await run(env.MARY_FFPROBE_BIN,[
    ...source,"-show_entries","stream=codec_type,codec_name,width,height,duration:format=duration","-of","json",
  ],bytes,5000,16384)).toString());
  const duration=Number(metadata.format?.duration);
  if(!Number.isFinite(duration)||duration<0.1||duration>60)throw mediaError("duration");
  const tracks=metadata.streams;
  if(!Array.isArray(tracks)||tracks.length<1||tracks.length>2||tracks.filter(t=>t.codec_type==="video").length!==1 ||
     tracks.some(t=>!["audio","video"].includes(t.codec_type)||Number(t.duration)>60))throw mediaError("format");
  const video=tracks.find(t=>t.codec_type==="video");
  if(!["h264","hevc","vp8","vp9","av1"].includes(video.codec_name)||!video.width||!video.height||video.width*video.height>8294400)throw mediaError("format");
  const pixels=await run(env.MARY_FFMPEG_BIN,[
    "-nostdin","-xerror",...source,"-map","0:v:0","-vf",
    "fps=fps=6/"+duration+":round=near:start_time=0,scale="+width+":"+height+":force_original_aspect_ratio=decrease,pad="+width+":"+height+":(ow-iw)/2:(oh-ih)/2:white,format=gray",
    "-frames:v",String(maxFrames),"-threads","1","-f","rawvideo","pipe:1",
  ],bytes,8000,maxFrames*frameSize+1);
  if(!pixels.length||pixels.length%frameSize)throw mediaError("decode");
  const observations=[];
  let last, transcript="", uncertain=false;
  const count=pixels.length/frameSize;
  const notes=["Vídeo · "+count+" quadro(s) amostrado(s) em "+duration.toFixed(1)+" s. O intervalo entre quadros não foi observado."];
  for(let i=0;i<count;i++){
    const time=((i+0.5)*duration/maxFrames).toFixed(1);
    const frame=pixels.subarray(i*frameSize,(i+1)*frameSize);
    const delta=last?difference(frame,last):null;
    if(delta!==null&&delta>=15)notes.push("Mudança visual na amostra de "+time+" s.");
    last=frame;
    if(delta!==null&&delta<0.15)continue;
    const pgm=Buffer.concat([Buffer.from("P5\n"+width+" "+height+"\n255\n"),frame]);
    const read=await readText(pgm,env,run);
    if(read.text&&read.text!==observations.at(-1)?.text)observations.push({label:"Quadro ~"+time+" s",text:read.text});
    uncertain||=read.uncertain&&!!read.text;
  }
  if(!observations.length)notes.push("Não identifiquei texto legível nos quadros.");
  if(!tracks.some(t=>t.codec_type==="audio")) notes.push("Vídeo sem faixa de áudio.");
  else {
    try{
      const result=await transcribeForReview(bytes,mime==="video/mp4"?"audio/mp4":"audio/webm",env,locale,60);
      transcript=result.text;
      uncertain||=result.lowConfidence;
    }catch(error){
      if(error.code==="duration")throw error;
      uncertain=true;
      notes.push("Não consegui transcrever a faixa de áudio. Confira o som original.");
    }
  }
  return {kind:"video",observations,notes,transcript,uncertain};
}

export async function reviewLocalMedia({bytes,mime,consent,caption="",locale},env) {
  if(consent!==true||!mediaLocalReady(env,mime))throw mediaError("config");
  if(occupied)throw mediaError("busy");
  occupied=true;
  const deadline=Date.now()+45000;
  const run=(binary,args,input,timeout,maxBuffer)=>pipe(binary,args,input,Math.min(timeout,deadline-Date.now()),maxBuffer);
  try{
    const input=imageTypes.has(mime)?await readPhoto(bytes,mime,env,run):
      videoTypes.has(mime)?await readVideo(bytes,mime,env,run,locale):await readDocument(bytes,mime,env,run);
    return summarizeEvidence({...input,caption,locale});
  }finally{occupied=false;}
}
