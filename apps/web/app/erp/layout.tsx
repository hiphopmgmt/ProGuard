import {FontSwitch} from './font-switch';
import './shell.css';
import '../components/polish.css';
import '../../components/ui/finance-bento.css';
import './workspace-polish.css';
import './crm/crm.css';
import {access} from '../../lib/access';import {logout} from '../login/actions';import {Shell} from './shell';import {AuthShell} from '../components/auth-shell';
import {validateAlerts} from '../../lib/ops-alerts.mjs';import type {OpsAlerts} from '../../lib/ops-alerts.mjs';import {toLiveNotices} from './notification-data';
export const dynamic='force-dynamic';
export default async function ERPLayout({children}:{children:React.ReactNode}){const {user,membership,db}=await access();if(!membership)return <AuthShell title="Acesso não autorizado" description="Sua conta ainda não possui permissão para acessar o ERP. Solicite a liberação ao administrador."><form action={logout}><button className="pg-auth-secondary">Sair da conta</button></form></AuthShell>;let alerts:OpsAlerts|null=null;try{const r=await db.rpc('staff_ops_alerts');if(!r.error)alerts=validateAlerts(r.data)}catch{}const email=user.email||'';const rawName=user.user_metadata?.full_name||user.user_metadata?.name;const name=typeof rawName==='string'&&rawName.trim()?rawName.trim().slice(0,80):email.split('@')[0]||'Minha conta';return <><FontSwitch/><Shell email={email} name={name} role={membership.role} notices={toLiveNotices(alerts)} scan={alerts?.last_scan||null} alertsAvailable={alerts!==null}>{children}</Shell></>}
