import Link from 'next/link';
import {randomUUID} from 'node:crypto';
import {access} from '../../../../lib/access';
import {runPixOperation} from '../../sprint04-actions';
import {PendingSubmit} from '../../pending-submit';
import {moneyMinor} from '../../../../lib/mary-sales.mjs';

type Charge={id:string;customer_id:string;status:string;mode:string;amount_minor:number;due_date:string;
 own_request:boolean;own_submission:boolean;eligible:boolean;lines?:{description:string;amount_minor:number}[]};
type Assignment={id:string;customer_id:string;description:string;amount_minor:number;own_request:boolean;evidence_ref:string};
const labels:Record<string,string>={
 draft:'Aguardando aprovação',approved:'Aprovado',creating:'Processando no provedor',pending:'Aguardando pagamento',
 receipt_evidence:'Recebimento verificado no provedor',submitted:'Aguardando conciliação',settled:'Conciliado',
 rejected:'Recusado',expired:'Expirado',uncertain:'Envio incerto',review_required:'Revisão necessária',
};
export default async function PixPage({searchParams}:{searchParams:Promise<{customer?:string;result?:string}>}){
 const {db,membership}=await access();
 if(!membership||!['admin','finance'].includes(membership.role))return <p>Sem acesso ao financeiro.</p>;
 const {customer,result}=await searchParams;
 const selected=/^[a-f0-9-]{36}$/i.test(customer??'')?customer!:null;
 const {data,error}=await db.rpc('mary_pix_workspace',{p_customer:selected});
 function command(action:string,id:string,child:React.ReactNode){
  return <form action={runPixOperation} className="form-grid">
   <input type="hidden" name="action" value={action}/>{action!=='request'&&<input type="hidden" name="id" value={id}/>}
   <input type="hidden" name="customer" value={selected??''}/><input type="hidden" name="key" value={randomUUID()}/>
   {child}
  </form>;
 }
 return <>
  <Link href="/erp/financeiro">Voltar ao financeiro</Link>
  <h1>Pix e conciliação</h1>
  {result&&<p role="status">{result==='saved'?'Registro atualizado.':'A operação precisa de revisão. Confira as permissões, o saldo e o estado atual.'}</p>}
  <form className="form-grid" method="get">
   <label>Identificador do cliente<input name="customer" defaultValue={selected??''} placeholder="UUID do cliente" pattern="[A-Fa-f0-9-]{36}" required/></label>
   <button>Consultar</button>
  </form>
  {error?<p role="alert">Não foi possível consultar o financeiro no seu escopo.</p>:<>
   {selected&&<section className="panel">
    <h2>Pendências do cliente</h2>
    <p>{data?.account?.complete?'Saldo em aberto · '+moneyMinor(data.account.total_minor):'Vínculos financeiros exigem revisão.'}</p>
    <ul>{(data?.account?.items??[]).map((item:{id:string;description?:string;amount_minor:number;paid_minor:number})=>
     <li key={item.id}>{item.description??item.id} · {moneyMinor(item.amount_minor-item.paid_minor)} em aberto</li>)}</ul>
    {data?.mode&&data?.account?.complete&&Number(data.account.total_minor)>0&&command('request','',<>
      <label>Composição<select name="id"><option value="">Total em aberto</option>
       {(data.account.items as {id:string;amount_minor:number;paid_minor:number}[]).filter(item=>item.amount_minor>item.paid_minor).map(item=><option key={item.id} value={item.id}>{item.id.slice(-8)} · {moneyMinor(item.amount_minor-item.paid_minor)}</option>)}
      </select></label>
      <label>Vencimento<input name="due" type="date" min={data.today} defaultValue={data.today} required/></label>
      <PendingSubmit className="primary">Solicitar Pix para revisão</PendingSubmit>
    </>)}
    {(data?.unassigned as {id:string;description:string;amount_minor:number}[]??[]).map(item=><article key={item.id}>
     <p>{item.description} · {moneyMinor(item.amount_minor)}</p>
     {command('assign',item.id,<><label>Evidência do vínculo<input name="evidence" minLength={3} maxLength={160} required/></label><PendingSubmit>Propor vínculo</PendingSubmit></>)}
    </article>)}
   </section>}
   <section className="panel">
    <h2>Vínculos em revisão</h2>
    {!data?.assignments?.length&&<p>Nenhum vínculo aguardando revisão.</p>}
    {(data?.assignments as Assignment[]??[]).map(item=><article key={item.id}>
     <p>{item.description} · {moneyMinor(item.amount_minor)} · {item.evidence_ref}</p>
     {!item.own_request&&command('verify',item.id,<><button name="decision" value="approve">Aprovar vínculo</button><button name="decision" value="reject">Recusar vínculo</button></>)}
    </article>)}
   </section>
   <section className="panel">
    <h2>Cobranças</h2>
    {!data?.charges?.length&&<p>Nenhuma cobrança no escopo.</p>}
    {(data?.charges as Charge[]??[]).map(item=><article key={item.id}>
     <h3>{moneyMinor(item.amount_minor)} · {labels[item.status]??item.status}</h3>
     <p>{item.mode==='sandbox'?'Ambiente de testes':'Ambiente autorizado'} · Vencimento {item.due_date}</p>
     <ul>{item.lines?.map((line,index)=><li key={index}>{line.description} · {moneyMinor(line.amount_minor)}</li>)}</ul>
     {item.status==='draft'&&!item.own_request&&command('review',item.id,<>{item.eligible&&<button name="decision" value="approve">Aprovar cobrança</button>}<button name="decision" value="reject">Recusar cobrança</button></>)}
     {item.status==='receipt_evidence'&&item.mode==='live'&&item.eligible&&command('submit',item.id,<PendingSubmit>Encaminhar para conciliação</PendingSubmit>)}
     {item.status==='submitted'&&!item.own_submission&&command('reconcile',item.id,<><label>Nota da conferência<input name="note" required minLength={3} maxLength={500}/></label>
      {item.eligible&&<button name="decision" value="approve">Conciliar recebimento</button>}<button name="decision" value="reject">Recusar conciliação</button></>)}
    </article>)}
   </section>
  </>}
 </>;
}
