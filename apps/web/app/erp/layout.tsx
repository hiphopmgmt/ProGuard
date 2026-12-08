import './shell.css';
import '../components/polish.css';
import '../../components/ui/finance-bento.css';
import {access} from '../../lib/access';import {logout} from '../login/actions';import {Shell} from './shell';
export const dynamic='force-dynamic';
export default async function ERPLayout({children}:{children:React.ReactNode}){const {user,membership}=await access();if(!membership)return <main className="auth-page"><section className="panel auth-card"><h1>Acesso não autorizado</h1><p>Solicite a liberação ao administrador.</p><form action={logout}><button>Sair</button></form></section></main>;return <Shell email={user.email||''} role={membership.role}>{children}</Shell>}
