// Aggregate-only staff queries for the supervised learning loop.
const labels={jetski:'Jet ski',boat:'Passeios e embarcações',lodging:'Hospedagem',restaurant:'Restaurante',event:'Eventos',license:'Habilitação',storage:'Garagem e zeladoria',hours:'Horários',location:'Localização',other:'Outros',audio:'Áudio',image:'Imagem',video:'Vídeo',document:'Documento',other_media:'Outras mídias'};
const norm=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim().replace(/[?.!]+$/,'');
export function learningCommand(message){
 const m=/^(?:mary,? )?(?:lacunas de conhecimento|relatorio de aprendizado)(?:\s*\|\s*(\d{1,2}))?$/.exec(norm(message));
 if(!m)return null;const days=m[1]===undefined?7:Number(m[1]);return {days,valid:days>=1&&days<=30};
}
export function learningReply(v,days,now=new Date()){
 if(!v||v.days!==days||!Number.isInteger(days)||days<1||days>30||typeof v.as_of!=='string'||!Array.isArray(v.topics)||v.topics.length>60)throw Error('Invalid learning report');
 const age=now.valueOf()-Date.parse(v.as_of);if(!Number.isFinite(age)||age<-5000||age>300000)throw Error('Stale learning report');
 const count=n=>Number.isSafeInteger(n)&&n>=0;
 const seen=new Set();
 for(const t of v.topics){
  if(typeof t.department!=='string'||!t.department.trim()||t.department.length>160||/[\x00-\x1f]/.test(t.department)||!Object.hasOwn(labels,t.topic)||!count(t.cases)||!count(t.pending)||t.pending>t.cases)throw Error('Invalid learning topic');
  const key=JSON.stringify([t.department,t.topic]);if(seen.has(key))throw Error('Duplicate topic');seen.add(key);
 }
 const rows=v.topics.slice().sort((a,b)=>b.pending-a.pending||b.cases-a.cases||a.department.localeCompare(b.department));
 return ['Aprendizado supervisionado · últimos '+days+' dias',rows.length?rows.slice(0,20).map(t=>labels[t.topic]+' · '+t.department+' — '+t.pending+' pendente(s), '+t.cases+' caso(s)').join('\n'):'Nenhum grupo de casos retornado no escopo e período.',rows.length>20?'Exibindo 20 grupos priorizados.':'','Fonte: casos de atendimento escalonados no ERP (até 60 grupos). Não são todas as conversas nem prova de lacuna real. Revisar evidências e publicar conhecimento somente após aprovação independente. Nenhuma publicação executada.'].filter(Boolean).join('\n\n');
}
