import {BRAND_NAVY} from '../lib/brand';
import type {MetadataRoute} from 'next';
export default function manifest():MetadataRoute.Manifest{return {name:'ProGuard ERP',short_name:'ProGuard',start_url:'/erp',display:'standalone',background_color:'#fafafa',theme_color:BRAND_NAVY,lang:'pt-BR'}}
