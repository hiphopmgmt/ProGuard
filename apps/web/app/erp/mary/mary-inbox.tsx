'use client';
import Link from 'next/link';
import {useState, type FormEvent} from 'react';
import {centerAction} from './actions';
import {
  channel, ownerLabel, person, subject, teamLabel, verbs, when, globalActions,
  type CenterResult, type Decision, type Verb,
} from '../../../lib/mary-center';

export function MaryInbox({initial}:{initial:CenterResult}) {
  const [state,setState]=useState(initial);
  const [busy,setBusy]=useState(false);
  const [retry,setRetry]=useState<Decision>();
  const snapshot=state.data;
  const detail=snapshot?.detail;
  const selected=snapshot?.queue.find(row=>row.id===detail?.id);

  async function submit(decision?:Decision) {
    if(!snapshot||busy)return;
    setBusy(true);
    try {
      const result=await centerAction({thread:detail?.id??null,page:snapshot.page,decision});
      if(result.data)setState(result);
      else setState({data:snapshot,problem:result.problem});
      setRetry(result.problem?decision:undefined);
    } catch {
      setState({data:snapshot,problem:'Não foi possível confirmar o resultado. Atualize ou tente com a mesma referência.'});
      setRetry(decision);
    } finally {
      setBusy(false);
    }
  }

  function decide(event:FormEvent<HTMLFormElement>, verb:Verb, values:Record<string,unknown>={}) {
    event.preventDefault();
    const version=globalActions.has(verb)?snapshot?.settings.version:detail?.version;
    if(version)void submit({verb,version,request:crypto.randomUUID(),input:values});
  }

  return <div className="operational-page">
    <h1>Central Mary</h1>
    <p>Acompanhe conversas, revise casos e gerencie o atendimento.</p>
    {state.problem&&<p role="alert">{state.problem}</p>}
    {snapshot&&<>
      <button disabled={busy} onClick={()=>void submit()}>Atualizar central</button>
      {retry&&<button disabled={busy} onClick={()=>void submit(retry)}>Tentar com a mesma referência</button>}
      <p>{snapshot.metrics.waiting} na fila · {snapshot.metrics.urgent} prioritários · {snapshot.metrics.human} com a equipe</p>
      {snapshot.role==='admin'&&<form onSubmit={event=>decide(event,snapshot.settings.paused?'unpause':'pause')}>
        <button disabled={busy}>{snapshot.settings.paused?'Retirar pausa geral':'Pausar automações'}</button>
      </form>}
      {snapshot.health&&<section className="panel">
        <h2>Saúde dos envios</h2>
        <p>{snapshot.health.queued} na fila · {snapshot.health.overdue} agendamentos atrasados · {snapshot.health.uncertain} sem confirmação</p>
        <p>{snapshot.health.delivered_24h} entregas · {snapshot.health.failed_24h} falhas nas últimas 24 horas</p>
        {snapshot.health.p95_accept_ms!==null&&<p>95% dos envios aceitos em até {(snapshot.health.p95_accept_ms/1000).toLocaleString('pt-BR',{maximumFractionDigits:1})} s após a aprovação.</p>}
        <p>Valor reservado nas últimas 24 horas · {new Intl.NumberFormat('pt-BR',{style:'currency',currency:'BRL'}).format(snapshot.health.reserved_minor_24h/100)}</p>
        {snapshot.health.uncertain>0&&<p role="status">Confira a entrega no histórico antes de decidir sobre um novo envio.</p>}
      </section>}
      <section className="panel">
        <h2>Conversas</h2>
        {!snapshot.queue.length&&<p>Nenhuma conversa nesta página.</p>}
        <ul>{snapshot.queue.map(row=><li key={row.id}>
          <Link href={'/erp/mary?thread='+row.id+'&page='+snapshot.page} aria-current={detail?.id===row.id?'true':undefined}>
            {person(row)} · {subject(row)}
          </Link>
          <small> · {channel(row)} · {ownerLabel(row,snapshot.actor)}{row.urgent?' · Prioritário':''}</small>
        </li>)}</ul>
        {snapshot.page>0&&<Link href={'/erp/mary?page='+(snapshot.page-1)}>Página anterior</Link>}
        {snapshot.queue.length===30&&<Link href={'/erp/mary?page='+(snapshot.page+1)}>Próxima página</Link>}
      </section>
      {detail&&<section className="panel" aria-busy={busy}>
        <h2>{selected?person(selected):'Conversa selecionada'}</h2>
        {selected&&<p>{subject(selected)} · {ownerLabel(selected,snapshot.actor)}</p>}
        {!selected?.owner&&<form onSubmit={event=>decide(event,'take')}>
          <button disabled={busy}>{verbs.take}</button>
        </form>}
        {selected?.owner&&snapshot.role!=='operator'&&detail.team.some(p=>p.id!==selected.owner)&&
          <form onSubmit={event=>{
            const target=new FormData(event.currentTarget).get('target');
            decide(event,'transfer',{target});
          }}>
            <label>Transferir para <select name="target" required defaultValue="">
              <option value="" disabled>Selecione</option>
              {detail.team.filter(p=>p.id!==selected.owner).map(p=><option key={p.id} value={p.id}>{teamLabel(snapshot.actor,p.id)}</option>)}
            </select></label>
            <button disabled={busy}>{verbs.transfer}</button>
          </form>}
        {detail.actions.map(item=><div key={item.id}>
          <p>{subject(item)} · {when(item.at)}{item.urgent?' · Prioritário':''}</p>
          {item.mine&&<form onSubmit={event=>{
            const note=new FormData(event.currentTarget).get('note');
            decide(event,'resolve',{case:item.id,note,confirmed:true});
          }}>
            <label>Resultado da revisão <input name="note" required minLength={3} maxLength={500}/></label>
            <button disabled={busy}>{verbs.resolve}</button>
          </form>}
        </div>)}
        {selected?.owner===snapshot.actor&&!detail.actions.length&&<form onSubmit={event=>decide(event,'resume')}>
          <button disabled={busy}>{verbs.resume}</button>
        </form>}
        <Link href={'/erp/inbox/outbound/'+detail.id}>Histórico de envios e revisão</Link>
        {state.launchNote&&<><h3>Rascunho da descida</h3><p>{state.launchNote}</p></>}
        {!!state.mediaReviews?.length&&<section>
          <h3>Mídias para revisão</h3>
          <ul>{state.mediaReviews.map((review,index)=><li key={index}>
            <p style={{whiteSpace:'pre-wrap'}}>{review.summary}</p>
            <p>{review.clarification}</p>
          </li>)}</ul>
        </section>}
        <h3>Preferências registradas</h3>
        {detail.preferences.length===0&&<p>Nenhuma preferência disponível.</p>}
        <ul>{detail.preferences.map(pref=><li key={pref.field}>{pref.field} · {pref.value}</li>)}</ul>
        <h3>Mensagens recentes</h3>
        {!detail.messages.length&&<p>Nenhuma mensagem disponível.</p>}
        <ol>{detail.messages.map(message=><li key={message.id}>
          <small>{message.side==='in'?'Recebida':'Enviada'} · {when(message.at)}</small>
          <p>{message.body??'Conteúdo indisponível para visualização'}</p>
        </li>)}</ol>
      </section>}
    </>}
  </div>;
}
