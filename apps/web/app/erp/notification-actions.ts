'use server';
import {access} from '../../lib/access';
export async function saveNoticeState(keys:string[],read:boolean|null,archived:boolean|null):Promise<boolean>{
 if(!Array.isArray(keys)||keys.length<1||keys.length>300||keys.some(k=>typeof k!=='string'||k.length>130)||(read!==null&&typeof read!=='boolean')||(archived!==null&&typeof archived!=='boolean')||(read===null&&archived===null))return false;
 const {db,membership}=await access();if(!membership)return false;
 const r=await db.rpc('mary_notice_state_write',{p_keys:keys,p_read:read,p_archived:archived});
 return !r.error&&r.data===true;
}
