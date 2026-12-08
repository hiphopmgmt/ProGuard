import {BRAND_NAVY} from '../lib/brand';
import type { Metadata, Viewport } from 'next';
import { GeistSans } from 'geist/font/sans';
import { GeistMono } from 'geist/font/mono';
import './globals.css';
import './design-system.css';
export const viewport:Viewport={width:'device-width',initialScale:1,themeColor:BRAND_NAVY,viewportFit:'cover'};
export const metadata: Metadata = {title:'ProGuard | ERP',description:'Central de operações ProGuard',manifest:'/manifest.webmanifest',appleWebApp:{capable:true,statusBarStyle:'default',title:'ProGuard'}};
export default function Layout({children}:{children:React.ReactNode}) {return <html lang="pt-BR" className={GeistSans.variable+' '+GeistMono.variable}><body>{children}</body></html>;}
