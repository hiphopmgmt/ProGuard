import {access} from '../../../lib/access';
import {NauticalBoard} from './workspace';
import './nautica.css';
export const dynamic='force-dynamic';
export default async function Vessels({searchParams}:{searchParams:Promise<{create?:string;view?:string;descida?:string}>}){
 const {db,membership}=await access();
 if(!membership||!['admin','manager','operator'].includes(membership.role))return <p role="alert">Acesso restrito à operação náutica.</p>;
 const params=await searchParams;const [r,insight,garage]=await Promise.all([db.rpc('nautical_board'),db.rpc('nautical_insights',{p_days:30}),db.rpc('nautical_garage_read')]);
 if(r.error||!r.data||!Array.isArray(r.data.vessels))return <p role="alert">Operação náutica indisponível.</p>;
 const rawBlocks=Array.isArray(garage.data?.blocks)?garage.data.blocks:[];
 const parsedBlocks=rawBlocks.flatMap((item:unknown)=>{if(typeof item==='string'&&/^[A-Z][A-Z0-9-]{0,24}$/.test(item))return [item];if(item&&typeof item==='object'&&typeof (item as {code?:unknown}).code==='string'&&/^[A-Z][A-Z0-9-]{0,24}$/.test((item as {code:string}).code))return [(item as {code:string}).code];return [];});
 const blocks=parsedBlocks.length?parsedBlocks:['A','B','C','D','E'];
 return <NauticalBoard data={r.data} admin={membership.role==='admin'} initialCreate={params.create==='1'} initialView={params.view} initialDescent={params.descida} blocks={blocks} insightCounts={insight.error?null:insight.data?.counts??null}/>;
}
