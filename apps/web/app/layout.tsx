import type { Metadata } from 'next';
import './globals.css';
export const metadata: Metadata = {title:'ProGuard | ERP',description:'Central de operações ProGuard'};
export default function Layout({children}:{children:React.ReactNode}) {return <html lang="pt-BR"><body>{children}</body></html>;}