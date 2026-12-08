import {login} from './actions';
import {configured} from '../../lib/supabase';
import {AuthShell,AuthNotice} from '../components/auth-shell';
import {AuthSubmit,PasswordField} from '../components/auth-controls';
export const dynamic='force-dynamic';
export default async function Login({searchParams}:{searchParams:Promise<{error?:string}>}){const {error}=await searchParams;return <AuthShell title="Acesse sua conta" description="Entre no ERP para acessar a central de operações da ProGuard.">{error&&<AuthNotice>Não foi possível entrar. Verifique seu e-mail e senha e tente novamente.</AuthNotice>}{!configured()?<AuthNotice>O ambiente de autenticação está indisponível. Procure o administrador.</AuthNotice>:<form action={login} className="pg-auth-form"><label className="pg-auth-field" htmlFor="auth-email"><span>E-mail corporativo</span><input id="auth-email" name="email" type="email" required autoComplete="username" autoCapitalize="none" autoCorrect="off" spellCheck={false} maxLength={254} placeholder="nome@empresa.com"/></label><PasswordField/><AuthSubmit label="Entrar" pendingLabel="Entrando..."/></form>}</AuthShell>;}
