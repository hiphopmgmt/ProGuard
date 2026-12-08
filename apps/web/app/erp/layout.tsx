import './shell.css';
import '../components/polish.css';
import '../../components/ui/finance-bento.css';
import {access} from '../../lib/access';import {logout} from '../login/actions';import {Shell} from './shell';import {AuthShell} from '../components/auth-shell';
export const dynamic='force-dynamic';
export default async function ERPLayout({children}:{children:React.ReactNode}){const {user,membership}=await access();if(!membership)return <AuthShell title="Acesso não autorizado" description="Sua conta ainda não possui permissão para acessar o ERP. Solicite a liberação ao administrador."><form action={logout}><button className="pg-auth-secondary">Sair da conta</button></form></AuthShell>;return <Shell email={user.email||''} role={membership.role}>{children}</Shell>}
