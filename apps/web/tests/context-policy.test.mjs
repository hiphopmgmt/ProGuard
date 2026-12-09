import test from 'node:test';import assert from 'node:assert/strict';import {titleCase,dateKey,monthShift,swipeDirection,contextualActions,exactCustomerRows,erpSubItems,hasSecondaryNav,erpContextActions} from '../app/components/context-policy.mjs';
test('Portuguese sidebar case preserves articles and acronyms',()=>{assert.equal(titleCase('Aluguel de embarcações e CRM'),'Aluguel de Embarcações e CRM')});
test('calendar date parsing and month crossing',()=>{assert.equal(dateKey('07/12 · 10:00'),'2026-12-07');assert.equal(dateKey('2026-12-07 · 10:00'),'2026-12-07');assert.equal(dateKey('31/02/2026'),null);assert.equal(monthShift('2026-12-07',1),'2027-01-01')});
test('calendar swipe ignores vertical movements',()=>{assert.equal(swipeDirection(-100,12),1);assert.equal(swipeDirection(100,12),-1);assert.equal(swipeDirection(100,120),0)});
test('first calendar and finance actions are contextual and unique',()=>{assert.deepEqual(contextualActions('calendar',[]).slice(0,3).map(x=>x.label),['Compromisso','Reserva','Bloqueio']);assert.deepEqual(contextualActions('finance',[]).slice(0,3).map(x=>x.kind),['record','record','scan']);const a=contextualActions('crm',[]);assert.equal(new Set(a.map(x=>x.module+'|'+x.view)).size,a.length)});
test('customer fixtures never match a partial name',()=>{const rows=[{cells:['Cliente demo A']},{cells:['Cliente demo AB']}];assert.equal(exactCustomerRows(rows,0,'Cliente demo A').length,1)});

test('secondary navigation only opens for multiple links',()=>{
 assert.equal(hasSecondaryNav([]),false);
 assert.equal(hasSecondaryNav(['Visão geral']),false);
 assert.equal(hasSecondaryNav(['Visão geral','Histórico']),true);
 for(const section of ['','configuracoes','auditoria']){
  const links=erpSubItems(section);assert.equal(links.length,1);assert.equal(links[0].url,section?'/erp/'+section:'/erp');assert.equal(hasSecondaryNav(links),false);
 }
 for(const section of ['crm','reservas','financeiro','integracoes','inbox'])assert.equal(hasSecondaryNav(erpSubItems(section)),true);
});

test('secondary navigation uses actual routes and role scope',()=>{assert.equal(erpSubItems('financeiro','operator').length,1);assert.equal(erpSubItems('integracoes','manager').length,1);assert.equal(erpSubItems('inbox','operator').some(x=>x.url.endsWith('/escalonamentos')),false);assert.ok(erpSubItems('financeiro','finance').some(x=>x.url==='/erp/financeiro/conciliacao'));});

test('context actions prioritize actual page and role',()=>{assert.equal(erpContextActions('/erp/crm','operator')[0].url,'/erp/crm?create=1');assert.equal(erpContextActions('/erp/reservas/espera','manager')[0].url,'/erp/reservas/espera#nova-solicitacao');assert.equal(erpContextActions('/erp/financeiro/conciliacao','finance')[0].label,'Registrar linha do extrato');assert.deepEqual(erpContextActions('/erp/financeiro','operator'),[]);assert.deepEqual(erpContextActions('/erp/estoque','finance'),[]);assert.equal(erpContextActions('/erp/auditoria','admin').length,0);assert.equal(erpContextActions('/erp/crm/12345678-1234-4123-8123-123456789abc','operator')[0].url.endsWith('?activity=1'),true);});
