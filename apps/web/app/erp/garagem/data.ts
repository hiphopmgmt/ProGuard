import {Clock, Droplets, FileWarning, Fuel, RotateCw, TriangleAlert, Wallet, Wrench, type LucideIcon} from 'lucide-react';
import type {Slot} from '../../../lib/garage.mjs';
export * from '../../../lib/garage.mjs';

export function noticeCount(s:Slot) {
  return (s.pending || 0) + (s.maintenance || 0) + (s.overdue || 0) + (s.expired || 0) + (s.finance_pending || 0)
    + (s.fuel_alert ? 1 : 0) + (s.engine_due ? 1 : 0) + (s.incompatible ? 1 : 0);
}

export function alerts(s:Slot) {
  const items:{icon:LucideIcon;label:string}[]=[];
  if(s.incompatible) items.push({icon:TriangleAlert,label:s.incompatible});
  if(s.fuel_alert) items.push({icon:Fuel,label:'Abastecimento'});
  if(s.engine_due) items.push({icon:RotateCw,label:'Giro de motor'});
  if(s.expired) items.push({icon:FileWarning,label:`Documentos vencidos: ${s.expired}`});
  if(s.pending) items.push({icon:Droplets,label:`Serviços pendentes: ${s.pending}`});
  if(s.maintenance) items.push({icon:Wrench,label:`Manutenções solicitadas: ${s.maintenance}`});
  if(s.overdue) items.push({icon:Clock,label:`Serviços atrasados: ${s.overdue}`});
  if(s.finance_pending) items.push({icon:Wallet,label:`Pendências financeiras: ${s.finance_pending}`});
  return items;
}
