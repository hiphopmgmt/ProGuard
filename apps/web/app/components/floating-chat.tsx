'use client';
import {useEffect,useRef,useState} from 'react';
import type {PointerEvent as ReactPointerEvent,FormEvent} from 'react';
import {Bot,MessageCircle,Plus,ArrowUp,Minus,Maximize2,Paperclip,Image as ImageIcon,FileText,Mic,AudioLines,Send,Square,Check,Download,X} from 'lucide-react';
import {Portal,useLayer,useSurface} from './layers';
import {PopupHeading} from './popup-heading';
import {historyRequest,restoreTurns,type SavedChat,type SavedTurn} from '../../lib/mary-history';
import {slotQuery,type Slot} from '../../lib/mary-dialogue.mjs';
import {reviewMaryFile,generateMarySpeech,FILE_ACCEPT} from '../../lib/mary-media-client';
import {transcriptParts} from '../../lib/mary-transcript.mjs';
import {MAX_MEDIA_BYTES} from '../../lib/mary-media-policy.mjs';
type Attachment={id:string;name:string;kind:'image'|'video'|'audio'|'document';url:string;blob?:Blob};
type ChatMessage={id:string;text:string;at:string;outgoing:boolean;files:Attachment[];transcript?:string};
type Recognition={lang:string;interimResults:boolean;continuous:boolean;onresult:((e:{results:ArrayLike<ArrayLike<{transcript:string}>>;resultIndex:number})=>void)|null;onerror:(()=>void)|null;onend:(()=>void)|null;start:()=>void;stop:()=>void;abort:()=>void};
type SpeechWindow=Window&{SpeechRecognition?:new()=>Recognition;webkitSpeechRecognition?:new()=>Recognition};
const clock=()=>new Date().toLocaleTimeString('pt-BR',{hour:'2-digit',minute:'2-digit'});
const kind=(f:Blob):Attachment['kind']=>f.type.startsWith('image/')?'image':f.type.startsWith('video/')?'video':f.type.startsWith('audio/')?'audio':'document';
export function ChatConversation({conversationId,title,initial,active=true,mode='preview'}:{conversationId:string;title:string;initial?:string;active?:boolean;mode?:'preview'|'erp'}){
 const liveMary=mode==='erp'&&conversationId==='mary';
 const [threads,setThreads]=useState<string[]>(['mary']);
 const [selected,setSelected]=useState('mary');
 const chatId=liveMary?selected:conversationId;
 const lastSlot=useRef(new Map<string,Slot>());

 const [sending,setSending]=useState(false);const [mediaCloud,setMediaCloud]=useState(false);const [mediaConsent,setMediaConsent]=useState(false);const [mediaProgress,setMediaProgress]=useState('');const [speaking,setSpeaking]=useState(false);const [messages,setMessages]=useState<Record<string,ChatMessage[]>>({});const [draft,setDraft]=useState('');const [files,setFiles]=useState<Attachment[]>([]);const [error,setError]=useState('');const [recording,setRecording]=useState(false);const [listening,setListening]=useState(false);const [consent,setConsent]=useState(false);const [askConsent,setAskConsent]=useState(false);const [attachOpen,setAttachOpen]=useState(false);const [requesting,setRequesting]=useState(false);const [stopping,setStopping]=useState(false);const [seconds,setSeconds]=useState(0);
 const urls=useRef<string[]>([]),input=useRef<HTMLInputElement>(null),media=useRef<HTMLInputElement>(null),end=useRef<HTMLDivElement>(null),recorder=useRef<MediaRecorder|null>(null),stream=useRef<MediaStream|null>(null),speech=useRef<Recognition|null>(null),generation=useRef(0),mounted=useRef(true),log=useRef<HTMLDivElement>(null),textarea=useRef<HTMLTextAreaElement>(null),attachPanel=useRef<HTMLDivElement>(null),attachTrigger=useRef<HTMLButtonElement>(null),pendingRef=useRef<Attachment[]>([]);const {present:menuPresent,phase:menuPhase}=useSurface(attachOpen,250);pendingRef.current=files;
 useLayer({open:active&&attachOpen,ref:attachPanel,ignore:attachTrigger,onClose:()=>setAttachOpen(false),outside:true,priority:46});
 const stopCapture=()=>{generation.current++;if(recorder.current&&recorder.current.state!=='inactive'){recorder.current.onstop=null;recorder.current.stop()}stream.current?.getTracks().forEach(t=>t.stop());stream.current=null;if(speech.current){speech.current.onresult=null;speech.current.onerror=null;speech.current.onend=null;speech.current.abort()}speech.current=null};
 useEffect(()=>{mounted.current=true;return()=>{mounted.current=false;stopCapture();urls.current.forEach(u=>URL.revokeObjectURL(u))}},[]);
 useEffect(()=>{stopCapture();setError('');setRecording(false);setListening(false);setRequesting(false);setStopping(false);setAskConsent(false);setAttachOpen(false)},[active,conversationId]);
 useEffect(()=>{pendingRef.current.forEach(f=>URL.revokeObjectURL(f.url));setDraft('');setFiles([])},[conversationId]);
 useEffect(()=>{if(!recording){setSeconds(0);return}const t=window.setInterval(()=>setSeconds(s=>s+1),1000);return()=>window.clearInterval(t)},[recording]);
 useEffect(()=>{const el=textarea.current;if(el){el.style.height='auto';el.style.height=Math.min(112,Math.max(32,el.scrollHeight))+'px'}},[draft,active]);
 useEffect(()=>{
  if(!liveMary||!recording)return;
  const deadline=setTimeout(()=>{
   if(recorder.current?.state==='recording'){setStopping(true);recorder.current.stop()}
  },119000);
  return ()=>clearTimeout(deadline);
 },[recording,liveMary]);
 const olderLoading=useRef(false);
 const items=messages[chatId]||[];useEffect(()=>{if(active&&log.current&&!olderLoading.current)log.current.scrollTop=log.current.scrollHeight;olderLoading.current=false},[items.length,active,chatId]);
 function attach(blob:Blob,name:string){if(blob.size<1||blob.size>(liveMary?MAX_MEDIA_BYTES:20*1024*1024)){setError(liveMary?'Arquivo acima de 3,5 MB ou vazio.':'Arquivo acima de 20 MB.');return}if(liveMary&&files.length){setError('Mary analisa um arquivo por vez.');return}const url=URL.createObjectURL(blob);urls.current.push(url);setMediaConsent(false);setFiles(old=>liveMary&&old.length?old:[...old,{id:crypto.randomUUID(),name,kind:kind(blob),url,blob:liveMary?blob:undefined}]);}
 function select(e:React.ChangeEvent<HTMLInputElement>){Array.from(e.target.files||[]).forEach(f=>attach(f,f.name));e.target.value=''}
 async function send(e:FormEvent){e.preventDefault();if(loadingHistory||sending||recording||requesting||stopping||listening||(!draft.trim()&&!files.length))return;if(liveMary&&(files.length>1||draft.trim().length>2000)){setError('Use um arquivo por vez ou texto de até 2.000 caracteres.');return;}if(liveMary&&files.length&&draft.trim()){setError('Envie o arquivo separadamente. Revise a extração antes de enviar instruções ao ERP.');return;}if(liveMary&&files.length&&(files[0].kind==='video'||files[0].kind==='audio'||mediaCloud&&files[0].kind==='image')&&!mediaConsent){setError('Autorize o processamento deste arquivo antes de enviar.');return;}const msg:ChatMessage={id:crypto.randomUUID(),text:draft.trim(),at:clock(),outgoing:true,files};setMessages(old=>({...old,[chatId]:[...(old[chatId]||[]),msg]}));setDraft('');setFiles([]);setMediaConsent(false);setError('');if(liveMary){setSending(true);try{if(msg.files.length){const f=msg.files[0];if(!f.blob)throw Error('Arquivo indisponível.');const result=await reviewMaryFile(new File([f.blob],f.name,{type:f.blob.type}),{cloud:mediaCloud,consent:mediaConsent,progress:(label,pct)=>{if(mounted.current)setMediaProgress(label+' · '+pct+'%')}});if(!mounted.current)return;const incoming:ChatMessage={id:crypto.randomUUID(),text:result.reply,transcript:result.transcript,at:clock(),outgoing:false,files:[]};setMessages(old=>({...old,[chatId]:[...(old[chatId]||[]),incoming]}));return;} const previous=lastSlot.current.get(chatId);
 lastSlot.current.delete(chatId);
 const query=slotQuery(msg.text,previous??null);
 const requestText=query?'Disponibilidade de '+query.service+' em '+query.date+' às '+query.slot+' para '+query.party+' pessoas':msg.text;
 const res=await fetch('/api/mary',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({message:requestText,thread:chatId}),cache:'no-store',signal:AbortSignal.timeout(15000)});const data=await res.json();if(!mounted.current)return;if(res.ok&&query)lastSlot.current.set(chatId,query);
 if(data.saved===true){
  savedThreads.current.add(chatId);
  setTitles(old=>({...old,[chatId]:old[chatId]||(requestText.includes('|')?'Operação estruturada':requestText.slice(0,50))}));
 }
 if(typeof data.reply!=='string')throw Error('Invalid response');const incoming:ChatMessage={id:crypto.randomUUID(),text:data.reply,at:clock(),outgoing:false,files:[]};setMessages(old=>({...old,[chatId]:[...(old[chatId]||[]),incoming]}));}catch(e){if(mounted.current)setError(msg.files.length&&e instanceof Error?e.message:'Resposta indisponível. Confira o ERP antes de repetir a operação.')}finally{if(mounted.current){setSending(false);setMediaProgress('');}}}}
 async function record(){setError('');if(requesting||stopping)return;if(recording){if(recorder.current?.state==='recording'){setStopping(true);recorder.current.stop()}return}if(!navigator.mediaDevices?.getUserMedia||typeof MediaRecorder==='undefined'){setError('Gravação indisponível neste navegador. Anexe um áudio.');return}const ticket=++generation.current;setRequesting(true);try{const s=await navigator.mediaDevices.getUserMedia({audio:true});if(!mounted.current||ticket!==generation.current){s.getTracks().forEach(t=>t.stop());return}setRequesting(false);stream.current=s;const mimeType=['audio/webm;codecs=opus','audio/ogg;codecs=opus','audio/mp4'].find(t=>MediaRecorder.isTypeSupported?.(t));
 const r=new MediaRecorder(s,mimeType?{mimeType,audioBitsPerSecond:64000}:undefined);recorder.current=r;const chunks:Blob[]=[];r.ondataavailable=e=>{if(e.data.size)chunks.push(e.data)};r.onstop=()=>{s.getTracks().forEach(t=>t.stop());if(ticket!==generation.current||!mounted.current)return;stream.current=null;setRecording(false);setStopping(false);const b=new Blob(chunks,{type:r.mimeType||'audio/webm'});if(!b.size){setError('Não foi possível gravar áudio. Tente novamente.');return}attach(b,'Áudio '+clock().replace(':','-')+(b.type.includes('mp4')?'.m4a':b.type.includes('ogg')?'.ogg':'.webm'))};r.start();setRecording(true)}catch{if(ticket!==generation.current||!mounted.current)return;setRequesting(false);setStopping(false);stream.current?.getTracks().forEach(t=>t.stop());stream.current=null;setError('Não foi possível acessar o microfone. Verifique as permissões.');setRecording(false)}}
 function dictate(approved=false){if(recording||requesting||stopping)return;setError('');if(listening){speech.current?.stop();return}const w=window as SpeechWindow;const C=w.SpeechRecognition||w.webkitSpeechRecognition;if(!C){setError('Ditado indisponível neste navegador. Use o ditado do teclado.');return}if(!consent&&!approved){setAskConsent(true);return;}try{const r=new C();speech.current=r;r.lang='pt-BR';r.interimResults=false;r.continuous=false;r.onresult=e=>{const parts=Array.from(e.results).slice(e.resultIndex).map(x=>x[0].transcript).join(' ');setDraft(d=>(d+' '+parts).trim())};r.onerror=()=>{setError('Não foi possível transcrever. Tente novamente.');setListening(false)};r.onend=()=>setListening(false);r.start();setListening(true)}catch{setError('Ditado indisponível.');setListening(false)}}
 async function speakMessage(m:ChatMessage){if(speaking||!m.text||m.text.length>1200)return;if(!window.confirm('Gerar voz de IA pode enviar o texto ao provedor externo autorizado. Confirma este processamento?'))return;setSpeaking(true);setError('');try{const blob=await generateMarySpeech(m.text);if(!mounted.current)return;const url=URL.createObjectURL(blob);urls.current.push(url);setMessages(old=>({...old,[chatId]:(old[chatId]||[]).map(x=>x.id===m.id?{...x,files:[...x.files,{id:crypto.randomUUID(),name:'Voz gerada por IA',kind:'audio',url}]}:x)}));}catch(e){if(mounted.current)setError(e instanceof Error?e.message:'Síntese indisponível.');}finally{if(mounted.current)setSpeaking(false);}}
 const attachment=(f:Attachment)=><div className="pg9-attachment" key={f.id}>{f.kind==='image'?<img src={f.url} alt={f.name}/>:f.kind==='video'?<video controls src={f.url} preload="metadata"/>:f.kind==='audio'?<audio controls src={f.url} preload="metadata"/>:<a href={f.url} download={f.name}><FileText size={17}/><span>{f.name}</span><Download size={15}/></a>}</div>;
 const [loadingHistory,setLoadingHistory]=useState(liveMary);
 const [titles,setTitles]=useState<Record<string,string>>({});
 const [older,setOlder]=useState<Record<string,number>>({});
 const [historyError,setHistoryError]=useState('');
 const savedThreads=useRef(new Set<string>());
 function restorePage(id:string,turns:SavedTurn[],prepend=false){
  const history=restoreTurns(turns);olderLoading.current=prepend&&turns.length>0;
  setMessages(old=>({...old,[id]:prepend?[...history,...(old[id]||[])]:history}));
  setOlder(old=>({...old,[id]:turns.length===30?turns[0].seq:0}));
  if(!prepend){
   const query=slotQuery(turns.at(-1)?.question||'');
   if(query)lastSlot.current.set(id,query);
   else lastSlot.current.delete(id);
  }
 }
 useEffect(()=>{
  if(!liveMary)return;
  let cancelled=false;
  async function resume(){
   setLoadingHistory(true);
   const fresh=crypto.randomUUID();
   try{
    const list=await historyRequest<SavedChat[]>('list');
    if(cancelled)return;
    const ids=list.map(c=>c.thread);
    savedThreads.current=new Set(ids);
    setTitles(Object.fromEntries(list.map(c=>[c.thread,c.title])));
    setThreads(ids.length?ids:[fresh]);
    setSelected(ids[0]||fresh);
    if(ids.length){
     const page=await historyRequest<SavedTurn[]>('read',ids[0]);
     if(!cancelled)restorePage(ids[0],page);
    }
   }catch{
    if(!cancelled){setSelected(fresh);setThreads(old=>[fresh,...old.filter(id=>id!=='mary')]);setHistoryError('Não foi possível recuperar o histórico. Reabra o chat para tentar novamente.')}
   }finally{if(!cancelled)setLoadingHistory(false)}
  }
  void resume();
  return ()=>{cancelled=true};
 },[liveMary]);
 async function loadChat(id:string,before?:number){
  setLoadingHistory(true);setHistoryError('');
  try{
   const turns=await historyRequest<SavedTurn[]>('read',id,before);
   if(!mounted.current)return;
   restorePage(id,turns,!!before);
   setSelected(id);
  }catch{setHistoryError('Não foi possível abrir a conversa. Tente novamente.')}
  finally{setLoadingHistory(false)}
 }
 async function forget(){
  if(locked||!window.confirm('Apagar as mensagens e anotações desta conversa? Os registros do ERP serão preservados.'))return;
  setLoadingHistory(true);
  try{
   if(savedThreads.current.has(chatId))await historyRequest('delete',chatId);
   savedThreads.current.delete(chatId);
   lastSlot.current.delete(chatId);
   for(const m of messages[chatId]||[])for(const f of m.files)URL.revokeObjectURL(f.url);
   setMessages(old=>{const copy={...old};delete copy[chatId];return copy});
   setTitles(old=>{const copy={...old};delete copy[chatId];return copy});
   const fresh=crypto.randomUUID();
   setThreads(old=>[fresh,...old.filter(id=>id!==chatId)]);
   setSelected(fresh);setHistoryError('');setError('');
  }catch{setHistoryError('Não consegui confirmar a exclusão. Atualize a página para conferir.')}
  finally{setLoadingHistory(false)}
 }
 const locked=loadingHistory||sending||recording||requesting||stopping||listening||speaking||!!draft.trim()||files.length>0;
 function switchChat(id:string){
  if(locked)return;
  setError('');setMediaCloud(false);setMediaConsent(false);setAttachOpen(false);
  if(savedThreads.current.has(id)&&!messages[id])void loadChat(id);else setSelected(id);
 }
 return <div className="pg9-conversation"><div className="pg9-chat-notice">{liveMary?'Histórico salvo até exclusão · anexos e parâmetros de comandos não são guardados no chat':mode==='preview'?'Conversa demonstrativa · apenas nesta sessão':'Integração com o servidor pendente'}. Sem envio a clientes.
 {liveMary&&<div style={{display:'flex',gap:8,justifyContent:'center',alignItems:'center',flexWrap:'wrap',marginTop:6}}>
 <select aria-label="Conversas da Mary" style={{width:'auto',maxWidth:'100%',minHeight:36}} disabled={locked} value={selected} onChange={e=>switchChat(e.target.value)}>
 {threads.map((id,i)=><option key={id} value={id}>{titles[id]||'Conversa '+(i+1)}</option>)}
 </select>
 <button type="button" disabled={locked} className="pg9-media-action" onClick={()=>{const id=crypto.randomUUID();setThreads(old=>[...old,id]);switchChat(id)}}>Nova conversa</button>
 <button type="button" disabled={locked} className="pg9-media-action" onClick={()=>{setDraft('Operações');textarea.current?.focus()}}>Comandos</button>
 <button type="button" className="pg9-media-action" disabled={locked} onClick={forget}>Apagar conversa</button>
 {older[chatId]>0&&<button type="button" disabled={locked} onClick={()=>loadChat(chatId,older[chatId])}>Mensagens anteriores</button>}
 {loadingHistory&&<span role="status">Carregando histórico…</span>}
 {historyError&&<span role="alert">{historyError}</span>}
 </div>}
 </div><div ref={log} className="pg9-messages" role="log" aria-label={'Mensagens de '+title}>{initial&&<div className="pg9-message incoming"><div className="pg9-bubble">{initial}</div><span>Mensagem de apresentação</span></div>}{items.map(m=><div className={'pg9-message '+(m.outgoing?'outgoing':'incoming')} key={m.id}><div className="pg9-bubble">{m.text&&<div>{m.text}</div>}{m.files.map(attachment)}{liveMary&&!m.outgoing&&m.transcript&&transcriptParts(m.transcript).map((part,index,parts)=><button key={index} type="button" className="pg9-media-action" disabled={locked} onClick={()=>{setDraft(part);textarea.current?.focus()}}>{parts.length===1?'Revisar transcrição no campo de mensagem':'Revisar parte '+(index+1)+' de '+parts.length}</button>)}{liveMary&&!m.outgoing&&m.text.length<=1200&&m.text.length>0&&!m.files.some(f=>f.kind==='audio')&&<button type="button" className="pg9-media-action" disabled={speaking} onClick={()=>speakMessage(m)}><AudioLines size={15}/> Gerar voz IA</button>}</div><span>{m.at} {m.outgoing?<><Check size={13} aria-label="Salvo na sessão" role="img"/><span className="pg9-local-status">Sessão</span></>:<span className="pg9-local-status">ERP</span>}</span></div>)}<div ref={end}/></div><form className="pg9-composer pg11-composer" onSubmit={send}><div className="pg11-composer-box">{files.length>0&&<div className="pg9-pending">{files.map(f=><span key={f.id}>{f.kind==='image'?<img src={f.url} alt=""/>:<Paperclip size={14}/>}<span>{f.name}</span><button type="button" aria-label={'Remover '+f.name} onClick={()=>{setFiles(a=>a.filter(x=>x.id!==f.id));URL.revokeObjectURL(f.url)}}><X size={14}/></button></span>)}</div>}{liveMary&&files.length>0&&<div className="pg9-voice-consent">{files[0].kind==='image'&&<label><input type="checkbox" checked={mediaCloud} onChange={e=>{setMediaCloud(e.target.checked);setMediaConsent(false)}}/> Análise visual por IA externa</label>}{(files[0].kind==='video'||files[0].kind==='audio'||files[0].kind==='image'&&mediaCloud)&&<label><input type="checkbox" checked={mediaConsent} onChange={e=>setMediaConsent(e.target.checked)}/>  {files[0].kind==='audio'?'Autorizo transcrever este áudio no servidor ou no provedor externo configurado. Até 2 minutos e 3,5 MB. Revise o texto antes de enviar.':files[0].kind==='video'?'Autorizo a análise externa de seis quadros sem áudio (até 60 s).':'Autorizo a análise externa desta imagem.'}</label>}<small>Leitura local quando disponível. Resultado sujeito à revisão; não executa operações.</small></div>}{mediaProgress&&<p role="status">{mediaProgress}</p>}{error&&<p role="alert" className="pg9-chat-error">{error}</p>}{(recording||requesting||stopping||listening)&&<div className="pg11-capture-status" role="status"><i/>{requesting?'Aguardando microfone…':stopping?'Preparando áudio…':recording?(liveMary?'Gravando · limite de 2 min · ':'Gravando · ')+String(Math.floor(seconds/60)).padStart(2,'0')+':'+String(seconds%60).padStart(2,'0'):'Ouvindo para transcrever…'}</div>}<textarea ref={textarea} aria-label="Mensagem" placeholder={title==='Mary'?'Pergunte à Mary...':'Escreva uma mensagem...'} rows={1} autoComplete="off" autoCorrect="off" autoCapitalize="off" spellCheck={false} enterKeyHint="send" inputMode="text" maxLength={4000} value={draft} onChange={e=>setDraft(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'&&!e.shiftKey&&!e.nativeEvent.isComposing&&!window.matchMedia('(pointer:coarse)').matches){e.preventDefault();e.currentTarget.form?.requestSubmit()}}}/><div className="pg11-composer-toolbar"><input type="file" multiple={!liveMary} hidden ref={media} accept={liveMary?'.png,.jpg,.jpeg,.webp,video/mp4,video/webm':'image/*,video/*'} onChange={select}/><input type="file" multiple={!liveMary} hidden ref={input} accept={liveMary?FILE_ACCEPT:'.pdf,.doc,.docx,.xls,.xlsx,.csv,.txt,.zip,audio/*'} onChange={select}/><div className="pg11-attach-root"><button ref={attachTrigger} type="button" className="pg11-round" disabled={sending||recording} aria-label="Adicionar arquivos" aria-expanded={attachOpen} title="Adicionar arquivos" onClick={()=>setAttachOpen(v=>!v)}><Plus size={21}/></button>{menuPresent&&<div ref={attachPanel} className={'pg11-attach-menu pg10-popover '+menuPhase} inert={!attachOpen} aria-hidden={!attachOpen} role="group" aria-label="Opções de anexo"><button type="button" onClick={()=>{setAttachOpen(false);media.current?.click()}}><ImageIcon size={18}/>Fotos e vídeos</button><button type="button" onClick={()=>{setAttachOpen(false);input.current?.click()}}><FileText size={18}/>Arquivos e áudios</button><button type="button" disabled={listening||requesting||stopping} onClick={()=>{setAttachOpen(false);record()}}><Mic size={18}/>{recording?'Parar gravação':'Gravar mensagem de áudio'}</button></div>}</div><div className="pg11-composer-right"><button type="button" className={'pg11-round '+(listening?'is-capturing':'')} disabled={recording||requesting||stopping} aria-label={listening?'Parar ditado':'Ditado por voz'} aria-pressed={listening} title="Ditado por voz" onClick={()=>dictate()}>{listening?<Square size={17}/>:<Mic size={20}/>}</button>{recording||requesting||stopping?<button type="button" className="pg11-send is-capturing" disabled={requesting||stopping} onClick={record} aria-label="Parar gravação de áudio"><Square size={18}/></button>:<button type="submit" className="pg11-send" aria-label={liveMary?(files[0]?.kind==='audio'?'Transcrever áudio':'Consultar Mary'):"Adicionar mensagem local"} title="Enviar mensagem" disabled={loadingHistory||sending||listening||(!draft.trim()&&!files.length)}><ArrowUp size={21} strokeWidth={2.4}/></button>}</div></div>{askConsent&&<div className="pg9-voice-consent"><p>O reconhecimento de voz pode utilizar o serviço do navegador. Evite dados confidenciais.</p><button type="button" onClick={()=>{setConsent(true);setAskConsent(false);dictate(true)}}>Autorizar ditado</button><button type="button" onClick={()=>setAskConsent(false)}>Cancelar</button></div>}</div></form></div>;
}
export function FloatingChat({open,onOpenChange,mode='preview',kind='agent',conversationId='mary',title='Mary',initial,launcher=true}:{open:boolean;onOpenChange:(v:boolean)=>void;mode?:'preview'|'erp';kind?:'agent'|'internal';conversationId?:string;title?:string;initial?:string;launcher?:boolean}){
 const [pos,setPos]=useState<{x:number;y:number}|null>(null);const [full,setFull]=useState(kind==='agent');const wasOpen=useRef(false);useEffect(()=>{if(open&&!wasOpen.current&&kind==='agent')setFull(true);wasOpen.current=open},[open,kind]);const {present,phase}=useSurface(open);const panel=useRef<HTMLElement>(null);const launch=useRef<HTMLButtonElement>(null);const [viewport,setViewport]=useState<{height:number;top:number;bottom:number}|null>(null);
 useLayer({open,ref:panel,onClose:()=>onOpenChange(false),priority:40,focus:true,modal:kind==='agent'&&full});const drag=useRef<{x:number;y:number;left:number;top:number;moved:boolean}|null>(null);const suppress=useRef(false);
 const clamp=(x:number,y:number)=>({x:Math.max(8,Math.min(window.innerWidth-52,x)),y:Math.max(8,Math.min(window.innerHeight-(window.innerWidth<=800?112:52),y))});
 useEffect(()=>{const resize=()=>{setPos(p=>p?clamp(p.x,p.y):p);const v=window.visualViewport;setViewport(v?{height:v.height,top:v.offsetTop,bottom:Math.max(0,window.innerHeight-v.height-v.offsetTop)}:null)};resize();window.addEventListener('resize',resize);window.visualViewport?.addEventListener('resize',resize);window.visualViewport?.addEventListener('scroll',resize);return()=>{window.removeEventListener('resize',resize);window.visualViewport?.removeEventListener('resize',resize);window.visualViewport?.removeEventListener('scroll',resize)}},[]);
 
 function down(e:ReactPointerEvent<HTMLButtonElement>){if(e.button!==0)return;const r=e.currentTarget.getBoundingClientRect();drag.current={x:e.clientX,y:e.clientY,left:r.left,top:r.top,moved:false};suppress.current=false;e.currentTarget.setPointerCapture(e.pointerId)}
 function move(e:ReactPointerEvent<HTMLButtonElement>){const d=drag.current;if(!d)return;const dx=e.clientX-d.x,dy=e.clientY-d.y;if(Math.hypot(dx,dy)>5)d.moved=true;if(d.moved)setPos(clamp(d.left+dx,d.top+dy))}
 function up(){suppress.current=Boolean(drag.current?.moved);drag.current=null}
 return <Portal>{launcher&&<button ref={launch} type="button" className="pg9-fab pg11-fab" aria-expanded={open} aria-label={kind==='agent'?'Abrir chat da Mary (arraste para mover)':'Abrir chat interno (arraste para mover)'} title="Arraste para mover ou clique para abrir" style={pos?{left:pos.x,top:pos.y,right:'auto',bottom:'auto'}:undefined} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} onLostPointerCapture={()=>{if(drag.current)up()}} onClick={e=>{if(e.detail!==0&&suppress.current){suppress.current=false;return}onOpenChange(!open)}}>{kind==='agent'?<Bot size={23}/>:<MessageCircle size={23}/>}</button>}<section ref={panel} tabIndex={-1} data-layer-autofocus className={'pg9-floating-chat pg11-chat '+(kind==='agent'?(full?'pg12-agent-full ':'pg12-agent-small '):'')+(present?phase:'is-closed')} hidden={!present} inert={!open} aria-hidden={!open} role="dialog" aria-modal={open&&kind==='agent'&&full?true:undefined} aria-label={title} style={viewport?{'--pg11-vh':viewport.height+'px','--pg12-top':viewport.top+'px','--pg11-keyboard':viewport.bottom+'px'} as React.CSSProperties:undefined}><PopupHeading extra={kind==='agent'?<button type="button" className="pg9-icon" title={full?'Minimizar':'Expandir'} aria-label={full?'Minimizar chat':'Expandir chat'} onClick={()=>{if(full&&document.activeElement instanceof HTMLElement)document.activeElement.blur();setFull(v=>!v)}}>{full?<Minus size={20}/>:<Maximize2 size={18}/>}</button>:undefined} eyebrow={kind==='agent'?'ASSISTENTE DE IA':'COMUNICAÇÃO INTERNA'} title={title} description={kind==='agent'?(mode==='erp'?'Consultas autorizadas ao ERP e conhecimento publicado.':'Seu assistente de operações. Integração de IA pendente.'):'Converse e compartilhe arquivos com sua equipe.'} help={mode==="erp"&&kind==="agent"?"Consulte reservas, tarefas, obrigações, rascunhos, liquidações verificadas e conhecimento aprovado, conforme seu perfil. Experimente reservas hoje, depois e amanhã. Anexos de até 3,5 MB geram resultados para revisão. Áudio e visão externos exigem aprovação. Nenhuma ação automática.":"Digite uma mensagem, anexe mídia ou documentos, grave áudio ou use o ditado. Esta versão guarda apenas a conversa localmente, sem entrega, leitura remota ou resposta da IA."} onClose={()=>onOpenChange(false)}/><ChatConversation conversationId={conversationId} title={title} initial={initial} active={open} mode={mode}/></section></Portal>;
}
