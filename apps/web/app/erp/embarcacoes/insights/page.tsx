import {access} from '../../../../lib/access';
import {InsightsWorkspace,usageFrom} from './workspace';
import '../nautica.css';
export const dynamic='force-dynamic';
export default async function Insights({searchParams}:{searchParams:Promise<{days?:string}>}){
 const {db,membership}=await access();
 if(!membership)return <p role="alert">Acesso restrito.</p>;
 const value=Number((await searchParams).days||30),days=[7,15,30,60,90].includes(value)?value:30;
 const [r,u]=await Promise.all([db.rpc('nautical_insights',{p_days:days}),db.rpc('nautical_usage_digest',{p_days:days})]);
 if(r.error||!r.data||!Array.isArray(r.data.alerts))return <p role="alert">Insights indisponíveis. Não foi possível consultar os dados.</p>;
 return <InsightsWorkspace data={r.data} usage={u.error?null:usageFrom(u.data)}/>;
}
