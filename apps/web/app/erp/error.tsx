'use client';
import {AlertCircle} from 'lucide-react';
import {State} from '../components/ui-states';
export default function ErrorView({reset}:{error:Error;reset:()=>void}){return <State icon={<AlertCircle size={24}/>} title="Não foi possível carregar esta seção" description="Tente novamente. Se o problema persistir, procure a equipe responsável." action={<button className="primary" onClick={reset}>Tentar novamente</button>}/>;}
