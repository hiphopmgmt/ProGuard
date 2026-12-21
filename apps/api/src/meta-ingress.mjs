import {createHash,timingSafeEqual} from 'node:crypto';
import {envelopeMetadata} from './mary-policy.mjs';
const hash=v=>createHash('sha256').update(v).digest();
export function validChallenge(mode,token,challenge,expected){
 return mode==='subscribe'&&typeof token==='string'&&typeof expected==='string'&&expected.length>=16&&token.length<=512&&typeof challenge==='string'&&/^[0-9]{1,128}$/.test(challenge)&&timingSafeEqual(hash(token),hash(expected));
}
const identifier=(s,max)=>{if(typeof s!=='string'||!s||s.length>max||/[\x00-\x1f]/.test(s))throw Error('Invalid provider id');return s;};
const messageText=v=>typeof v==='string'?Array.from(v).slice(0,4000).join(''):null;
const phoneKey=value=>{const digits=String(value||'').replace(/\D/g,'');return /^55[1-9][0-9]9[0-9]{8}$/.test(digits)?digits.slice(0,4)+digits.slice(5):digits;};
const profileName=value=>{
 if(typeof value!=='string')return null;
 const name=Array.from(value.replace(/[\u0000-\u001f\u007f]/g,'').replace(/[*_~`]/g,'')).join('').replace(/\s+/g,' ').trim();
 const clipped=Array.from(name).slice(0,80).join('').trim();
 return clipped||null;
};
const contactName=(contacts,from)=>{
 if(!Array.isArray(contacts))return null;
 const key=phoneKey(from);
 const hit=contacts.find(contact=>contact&&typeof contact==='object'&&phoneKey(contact.wa_id)===key);
 return profileName(hit?.profile?.name);
};
export function parseMetaBatch(raw,signature,secret,channel,account,recipient){
 const metadata=envelopeMetadata(raw,signature,secret,account);
 if(metadata.channel!==channel||typeof recipient!=='string'||!recipient)throw Error('Unexpected channel');
 const payload=JSON.parse(raw.toString('utf8'));const events=[];
 if(channel==='whatsapp'){
  for(const entry of payload.entry)for(const change of entry.changes||[]){
   if(change.field!=='messages')continue;
   const value=change.value;if(!value||value.metadata?.phone_number_id!==recipient)throw Error('Unexpected recipient');
   for(const m of value.messages||[]){
    const kind=['text','image','audio','video','document','interactive'].includes(m.type)?m.type:'other';
    const media=['image','audio','video','document'].includes(kind)?m[kind]?.id:null;
    const buttonId=kind==='interactive'&&m.interactive?.type==='button_reply'?m.interactive?.button_reply?.id:null;
    const rawGroup=m.group_id;
    const groupRef=rawGroup==null||rawGroup===''?null:identifier(String(rawGroup),128);
    if(groupRef&&!/^\d{5,32}(@g\.us)?$/.test(groupRef))throw Error('Invalid group');
    events.push({event_id:identifier(m.id,255),sender_ref:identifier(m.from,128),kind,text:kind==='text'?messageText(m.text?.body):typeof buttonId==='string'?messageText(buttonId):null,media_ref:media==null?null:identifier(media,255),group_ref:groupRef,profile_name:contactName(value.contacts,m.from)});
   }
  }
 }else if(channel==='instagram'){
  for(const entry of payload.entry)for(const item of entry.messaging||[]){
   if(!item.message||item.message.is_echo===true)continue;
   if(item.recipient?.id!==recipient)throw Error('Unexpected recipient');
   const attachment=item.message.attachments?.[0]?.type;
   const kind=typeof item.message.text==='string'?'text':['image','audio','video','document'].includes(attachment)?attachment:'other';
   events.push({event_id:identifier(item.message.mid,255),sender_ref:identifier(item.sender?.id,128),kind,text:messageText(item.message.text),media_ref:null});
  }
 }else throw Error('Invalid channel');
 if(events.length>1000)throw Error('Batch too large');
 return {...metadata,events};
}
