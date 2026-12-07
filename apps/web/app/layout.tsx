import type { Metadata } from 'next';
import { GeistSans } from 'geist/font/sans';
import { GeistMono } from 'geist/font/mono';
import './globals.css';
import './design-system.css';
export const metadata: Metadata = {title:'ProGuard | ERP',description:'Central de operações ProGuard'};
export default function Layout({children}:{children:React.ReactNode}) {return <html lang="pt-BR" className={GeistSans.variable+' '+GeistMono.variable}><body>{children}</body></html>;}
