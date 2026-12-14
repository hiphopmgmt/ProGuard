import {access} from '../../../lib/access';
import {NauticalBoard} from './workspace';
import './nautica.css';
export const dynamic='force-dynamic';
export default async function Vessels({searchParams}:{searchParams:Promise<{create?:string;view?:string}>}){
 const {db,membership}=await access();
 if(!membership||!['admin','manager','operator'].includes(membership.role))return <p role="alert">Acesso restrito à operação náutica.</p>;
 const params=await searchParams;const [r,insight]=await Promise.all([db.rpc('nautical_board'),db.rpc('nautical_insights',{p_days:30})]);
 if(r.error||!r.data||!Array.isArray(r.data.vessels))return <p role="alert">Operação náutica indisponível.</p>;
 return <><p><a href="/erp/embarcacoes/solicitacoes">Revisar descidas da Mary</a></p><NauticalBoard data={r.data} admin={membership.role==='admin'} initialCreate={params.create==='1'} initialView={params.view} insightCounts={insight.error?null:insight.data?.counts??null}/></>;
}
