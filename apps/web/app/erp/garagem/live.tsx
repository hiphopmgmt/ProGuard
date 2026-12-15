'use client';

import {createBrowserClient} from '@supabase/ssr';
import {useEffect, useState} from 'react';
import {useRouter} from 'next/navigation';
import type {GarageData} from './data';
import {GarageMap} from './map';

export function LiveGarage({initial}:{initial:GarageData|null}){
  const router=useRouter();
  const [live,setLive]=useState(false);
  useEffect(()=>{
    const url=process.env.NEXT_PUBLIC_SUPABASE_URL, key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
    if(!url || !key)return;
    const db=createBrowserClient(url,key);
    let timeout:number|undefined, connected=false, active=true;
    function refresh(){
      if(!active || document.hidden || !navigator.onLine)return;
      window.clearTimeout(timeout);
      timeout=window.setTimeout(()=>router.refresh(),350);
    }
    const channel=db.channel('garage:changes')
      .on('postgres_changes',{schema:'public',table:'garage_revision',event:'UPDATE'},refresh)
      .subscribe(status=>{
        if(!active)return;
        connected=status==='SUBSCRIBED';
        setLive(connected);
        if(connected)refresh();
      });
    // A heartbeat also rolls the schedule past midnight and updates time-based alerts.
    let ticks=0;
    const heartbeat=window.setInterval(()=>{if(!connected || ++ticks%4===0)refresh();},15000);
    document.addEventListener('visibilitychange',refresh);
    window.addEventListener('online',refresh);
    return ()=>{
      active=false;
      window.clearTimeout(timeout);
      window.clearInterval(heartbeat);
      document.removeEventListener('visibilitychange',refresh);
      window.removeEventListener('online',refresh);
      void db.removeChannel(channel);
    };
  },[router]);
  return <>
    {initial?<GarageMap initial={initial}/>:<p role="alert">Mapa indisponível. Não foi possível confirmar a ocupação. <button type="button" onClick={()=>router.refresh()}>Tentar novamente</button></p>}
    {initial&&<small>{live?'Sincronização em tempo real':'Atualização periódica'} · Horário de Fortaleza</small>}
  </>;
}
