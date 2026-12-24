-- Remove somente a demonstração carregada por scripts/demo/load-demo-mock.sql.
-- Devolve os serviços DRAFT ao estado inativo fotografado em 15/12/2026.
begin;

delete from proguard_private.nautical_finance_links where vessel_id::text like 'd1111111-0000-4000-8000-%' or obligation_id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.nautical_events where vessel_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.nautical_cycles where vessel_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
update proguard_private.nautical_slips set vessel_id=null where vessel_id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.nautical_slips where code in (
 'A1','A2','A3','A4','A5','A6','A7','A8',
 'B1','B2','B3','B4','B5','B6','B7','B8',
 'C1','C2','C3','C4','D1','D2','E1','F1',
 'MPB-1','LE1','LM1','RB1','JF1','BOX-1'
);
delete from proguard_private.nautical_credentials where pilot_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.nautical_pilot_events where pilot_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.nautical_pilots where id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.nautical_vessels where id::text like 'd1111111-0000-4000-8000-%';

delete from proguard_private.booking_allocations where booking_id::text like 'd1111111-0000-4000-8000-%' or resource_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.booking_events where booking_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.booking_codes where booking_id::text like 'd1111111-0000-4000-8000-%' or code in ('#RL000000101','#RL000000102','#RL000000103','#RJ000000101','#RJ000000102','#RC000000101','#RP000000101','#RR000000101','#RE000000101');
delete from proguard_private.bookings where id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.service_resources where resource_id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.booking_resources where id::text like 'd1111111-0000-4000-8000-%';

delete from public.finance_cash_movements where id::text like 'd1111111-0000-4000-8000-%' or settlement_id::text like 'd1111111-0000-4000-8000-%' or obligation_id::text like 'd1111111-0000-4000-8000-%';
delete from public.finance_settlement_requests where id::text like 'd1111111-0000-4000-8000-%' or obligation_id::text like 'd1111111-0000-4000-8000-%';
delete from public.finance_obligations where id::text like 'd1111111-0000-4000-8000-%' or draft_id::text like 'd1111111-0000-4000-8000-%';
delete from public.finance_drafts where id::text like 'd1111111-0000-4000-8000-%';

delete from public.inventory_movements where id::text like 'd1111111-0000-4000-8000-%' or item_id::text like 'd1111111-0000-4000-8000-%';
delete from public.purchase_orders where id::text like 'd1111111-0000-4000-8000-%';
delete from public.inventory_items where id::text like 'd1111111-0000-4000-8000-%';
delete from public.suppliers where id::text like 'd1111111-0000-4000-8000-%';

delete from public.maintenance_orders where id::text like 'd1111111-0000-4000-8000-%' or asset_id::text like 'd1111111-0000-4000-8000-%';
delete from public.service_work_events where order_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from public.service_work_orders where id::text like 'd1111111-0000-4000-8000-%';
delete from public.company_assets where id::text like 'd1111111-0000-4000-8000-%';

delete from public.sales_stage_events where opportunity_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from public.sales_opportunities where id::text like 'd1111111-0000-4000-8000-%';
delete from public.business_partners where id::text like 'd1111111-0000-4000-8000-%';
delete from public.business_documents where id::text like 'd1111111-0000-4000-8000-%';

delete from proguard_private.crm_activities where customer_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from public.crm_notes where customer_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.crm_profiles where id::text like 'd1111111-0000-4000-8000-%';
delete from public.mary_review_requests where id::text like 'd1111111-0000-4000-8000-%';
delete from public.mary_knowledge where id::text like 'd1111111-0000-4000-8000-%';
delete from public.operational_tasks where id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.marketing_daily where plan_id::text like 'd1111111-0000-4000-8000-%' or id::text like 'd1111111-0000-4000-8000-%';
delete from proguard_private.marketing_plans where id::text like 'd1111111-0000-4000-8000-%';
delete from public.customers where id::text like 'd1111111-0000-4000-8000-%';

update proguard_private.services set active=false where code like 'DRAFT-%';
drop table if exists proguard_private.demo_mock_registry;

commit;
