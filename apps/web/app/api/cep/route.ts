import {supabase} from '../../../lib/supabase';
export const dynamic='force-dynamic';

export async function GET(request:Request){
 const db=await supabase();
 const auth=await db.auth.getUser();
 if(auth.error||!auth.data.user)return Response.json({ok:false,message:'Acesso restrito.'},{status:401});
 const cep=(new URL(request.url).searchParams.get('cep')||'').replace(/\D/g,'');
 if(!/^\d{8}$/.test(cep))return Response.json({ok:false,message:'Informe um CEP com 8 dígitos.'},{status:400});
 try{
  const response=await fetch('https://viacep.com.br/ws/'+cep+'/json/',{headers:{Accept:'application/json'},cache:'no-store'});
  if(!response.ok)return Response.json({ok:false,message:'Não foi possível consultar o CEP.'},{status:502});
  const data=await response.json() as {erro?:boolean;logradouro?:string;bairro?:string;localidade?:string;uf?:string};
  if(data.erro)return Response.json({ok:false,message:'CEP não encontrado.'},{status:404});
  return Response.json({ok:true,cep,street:String(data.logradouro||'').trim(),district:String(data.bairro||'').trim(),city:String(data.localidade||'').trim(),region:String(data.uf||'').trim().toUpperCase().slice(0,2)});
 }catch{
  return Response.json({ok:false,message:'Não foi possível consultar o CEP.'},{status:502});
 }
}
