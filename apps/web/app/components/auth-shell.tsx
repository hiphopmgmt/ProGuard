import Image from 'next/image';
import {ShieldCheck} from 'lucide-react';
import type {ReactNode} from 'react';
import './auth.css';
export function AuthShell({title,description,children,footer}:{title:string;description:string;children:ReactNode;footer?:ReactNode}){return <main className="pg-auth-page"><div className="pg-auth-frame"><section className="pg-auth-card" aria-labelledby="auth-title"><div className="pg-auth-brand"><Image src="/brand/proguard.webp" alt="ProGuard — Marina, esportes náuticos e lazer" width={144} height={142} className="pg-auth-logo" priority unoptimized/></div><div className="pg-auth-heading"><h1 id="auth-title">{title}</h1><p>{description}</p></div><div className="pg-auth-content">{children}</div>{footer&&<div className="pg-auth-footer-action">{footer}</div>}</section><footer className="pg-auth-footer"><ShieldCheck size={14} aria-hidden="true"/><span>Acesso restrito à equipe ProGuard</span></footer></div></main>;}
export function AuthNotice({children}:{children:ReactNode}){return <div role="alert" className="pg-auth-notice">{children}</div>;}
