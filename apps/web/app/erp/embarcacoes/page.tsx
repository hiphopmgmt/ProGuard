import {access} from '../../../lib/access';
import {NauticalBoard} from './workspace';
import './nautica.css';
export const dynamic='force-dynamic';
export default async function Vessels({searchParams}:{searchParams:Promise<{create?:string}>}){
 const {db,membership}=await access();
 if(!membership||!['admin','manager','operator'].includes(membership.role))return <p role="alert">Acesso restrito à operação náutica.</p>;
 const r=await db.rpc('nautical_board');
 if(r.error||!r.data||!Array.isArray(r.data.vessels))return <p role="alert">Operação náutica indisponível.</p>;
 return <NauticalBoard data={r.data} admin={membership.role==='admin'} initialCreate={(await searchParams).create==='1'}/>;
}
