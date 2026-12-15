-- Demonstração do ERP. Não altera cadastros anteriores, exceto ativar os serviços DRAFT
-- que já existiam inativos. A reversão está em revert-demo-mock.sql.
begin;

create or replace function proguard_private.demo_mock_id(n integer) returns uuid
language sql immutable as $$
 select ('d1111111-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

create table if not exists proguard_private.demo_mock_registry(
 loaded_at timestamptz not null default now(),
 note text not null
);

do $$
declare
 actor uuid;
 reviewer uuid := 'd0000000-0000-4000-8000-0000000000aa';
 marina uuid := '68ceaa28-c29c-4a36-8d1c-4e3ad2dc4570';
 garagem uuid := 'bb2dafa0-df13-417f-a0cc-393d2b2dd706';
 zeladoria uuid := '04dea78b-8e67-4494-9e45-a903bb7ea4f4';
 aluguel uuid := '9e2caf00-39c3-4bf5-a764-188a3becf1fa';
 venda uuid := '7b60ac26-180f-4ac3-a704-9336a14aafda';
 restaurante uuid := 'e29ea033-8cfb-4e18-aa11-517dadb5b160';
 pousada uuid := '0e857efe-dc07-48d1-bde7-0bb0e83e649a';
 eventos uuid := '53acdba6-dcfb-4517-b5c4-69cc80df596d';
 habilitacao uuid := '92c4bb0b-9635-4ce6-a9ab-cce62750a797';
 comercial uuid := '63b63d1e-74ef-4581-82c8-a5545e51bd06';
 day0 timestamptz := (date_trunc('day', timezone('America/Fortaleza', now()))) at time zone 'America/Fortaleza';
 i integer;
 perola uuid; valentina uuid; viva uuid; jean uuid; jet uuid; pousada_svc uuid; late uuid; evento_svc uuid;
begin
 if exists (select 1 from proguard_private.demo_mock_registry) then
  raise exception 'A demonstração já está carregada. Rode revert-demo-mock.sql antes de carregar de novo.';
 end if;
 select user_id into actor from public.memberships where role='admin' and active order by user_id limit 1;
 if actor is null or actor=reviewer then raise exception 'Conta administrativa indisponível para a demonstração.'; end if;
 if exists (select 1 from proguard_private.services where code like 'DRAFT-%' and active) then
  raise exception 'Há serviço DRAFT já ativo. A reversão não saberia o valor anterior.';
 end if;

 insert into proguard_private.demo_mock_registry(note) values ('demo-2026-12-15');

 insert into public.customers(id,name,email,phone,department_id) values
 (proguard_private.demo_mock_id(10),'Helena Duarte','helena.duarte.demo@example.com','+5585988001010',garagem),
 (proguard_private.demo_mock_id(11),'Ricardo Belmonte','ricardo.belmonte.demo@example.com','+5585988001011',garagem),
 (proguard_private.demo_mock_id(12),'Marina Costa','marina.costa.demo@example.com','+5585988001012',garagem),
 (proguard_private.demo_mock_id(13),'Paulo Neri','paulo.neri.demo@example.com','+5585988001013',garagem),
 (proguard_private.demo_mock_id(14),'Livia Sampaio','livia.sampaio.demo@example.com','+5585988001014',garagem),
 (proguard_private.demo_mock_id(15),'Otavio Lima','otavio.lima.demo@example.com','+5585988001015',garagem),
 (proguard_private.demo_mock_id(16),'Clara Viana','clara.viana.demo@example.com','+5585988001016',garagem),
 (proguard_private.demo_mock_id(17),'Familia Andrade','familia.andrade.demo@example.com','+5585988001017',aluguel),
 (proguard_private.demo_mock_id(18),'Grupo Sol Nascente','sol.nascente.demo@example.com','+5585988001018',aluguel),
 (proguard_private.demo_mock_id(19),'Mesa Alves','mesa.alves.demo@example.com','+5585988001019',restaurante),
 (proguard_private.demo_mock_id(20),'Casal Ferreira','casal.ferreira.demo@example.com','+5585988001020',pousada),
 (proguard_private.demo_mock_id(21),'Empresa Horizonte','horizonte.demo@example.com','+5585988001021',eventos),
 (proguard_private.demo_mock_id(22),'Thiago Mendes','thiago.mendes.demo@example.com','+5585988001022',habilitacao),
 (proguard_private.demo_mock_id(23),'Sergio Paiva','sergio.paiva.demo@example.com','+5585988001023',venda),
 (proguard_private.demo_mock_id(24),'Isabela Rocha','isabela.rocha.demo@example.com','+5585988001024',comercial),
 (proguard_private.demo_mock_id(25),'Hotel das Dunas','hotel.dunas.demo@example.com','+5585988001025',comercial),
 (proguard_private.demo_mock_id(26),'Joao Barreto','joao.barreto.demo@example.com','+5585988001026',zeladoria),
 (proguard_private.demo_mock_id(27),'Ana Pires','ana.pires.demo@example.com','+5585988001027',marina),
 (proguard_private.demo_mock_id(29),'Frota de locação','frota.demo@example.com','+5585988001029',aluguel);

 insert into proguard_private.crm_profiles(id,department_id,entity_type,lifecycle,source,company_name,city,region,country,preferred_channel,interests,tags,next_followup,created_by,request_key)
 select c.id,c.department_id,
  case when c.id=proguard_private.demo_mock_id(25) then 'company' else 'person' end,
  case c.id
   when proguard_private.demo_mock_id(24) then 'lead'
   when proguard_private.demo_mock_id(25) then 'qualified'
   when proguard_private.demo_mock_id(23) then 'qualified'
   when proguard_private.demo_mock_id(17) then 'recurring'
   else 'customer' end,
  case when c.department_id=comercial then 'referral' when c.department_id=aluguel then 'whatsapp' else 'walk_in' end,
  case when c.id=proguard_private.demo_mock_id(25) then 'Hotel das Dunas' else null end,
  'Fortaleza','CE','Brasil',
  case when c.department_id in (aluguel,comercial) then 'whatsapp' else 'phone' end,
  case c.department_id
   when garagem then array['garagem','marina']
   when aluguel then array['aluguel']
   when restaurante then array['restaurante']
   when pousada then array['pousada']
   when eventos then array['eventos']
   when habilitacao then array['habilitacao']
   when venda then array['venda']
   else array['marina'] end,
  array['demonstração'],
  case when c.id in (proguard_private.demo_mock_id(24),proguard_private.demo_mock_id(23)) then (timezone('America/Fortaleza', now()))::date else null end,
  actor, c.id
 from public.customers c where c.id::text like 'd1111111-0000-4000-8000-%';

 insert into public.crm_notes(id,customer_id,author_id,body) values
 (proguard_private.demo_mock_id(30),proguard_private.demo_mock_id(12),actor,'Coral está com combustível baixo e a apólice vence. Demonstração do acompanhamento do proprietário.'),
 (proguard_private.demo_mock_id(31),proguard_private.demo_mock_id(23),actor,'Sergio pediu proposta de lancha. O valor ainda não foi publicado no catálogo.'),
 (proguard_private.demo_mock_id(32),proguard_private.demo_mock_id(17),actor,'Família Andrade repete o passeio da Pérola do Bonfim.');

 insert into proguard_private.crm_activities(id,customer_id,department_id,kind,channel,occurred_at,note,created_by,request_key) values
 (proguard_private.demo_mock_id(33),proguard_private.demo_mock_id(24),comercial,'contact','whatsapp',now()-interval '1 day','Lead pediu disponibilidade de jet ski para o fim de semana.',actor,proguard_private.demo_mock_id(33)),
 (proguard_private.demo_mock_id(34),proguard_private.demo_mock_id(20),pousada,'visit','in_person',now()-interval '3 days','Visita ao quarto de demonstração da pousada.',actor,proguard_private.demo_mock_id(34));

 insert into proguard_private.nautical_vessels(id,department_id,department_ids,owner_id,name,registration,capacity,fuel_liters,fuel_percent,trailer,last_engine_turn,last_launch,last_ascent,notes,engine_interval_days,fuel_warning_percent,technical_profile,created_at)
 values
 (proguard_private.demo_mock_id(100),garagem,array[garagem],proguard_private.demo_mock_id(10),'Aurora','CE-4100',10,180,100,'own',now()-interval '1 day',now()-interval '5 days',now()-interval '5 days','Demonstração. Lancha do proprietário, uso recente.',14,25,'{"vessel_type":"Lancha","manufacturer":"Fibrafort","model":"Focker 240","build_year":"2019","title_kind":"TIE","title_expiry":"2027-08-12","insurance_company":"Seguradora Demo","insurance_policy":"APL-4100","insurance_expiry":"2027-04-01","dpem_expiry":"2027-03-01","extinguishers_expiry":"2027-02-01","lifejackets_adult":"8","lifejackets_expiry":"2027-06-01"}'::jsonb,now()-interval '40 days'),
 (proguard_private.demo_mock_id(101),garagem,array[garagem],proguard_private.demo_mock_id(11),'Bruma','CE-4101',8,90,50,'own',now()-interval '3 days',now()-interval '9 days',now()-interval '9 days','Demonstração. Saída em preparação.',14,25,'{"vessel_type":"Lancha","manufacturer":"Phantom","model":"300","build_year":"2021","title_kind":"TIE","title_expiry":"2027-01-20","insurance_company":"Seguradora Demo","insurance_policy":"APL-4101","insurance_expiry":"2027-01-18","lifejackets_adult":"8","lifejackets_expiry":"2027-05-01"}'::jsonb,now()-interval '50 days'),
 (proguard_private.demo_mock_id(102),garagem,array[garagem],proguard_private.demo_mock_id(12),'Coral','CE-4102',9,40,20,'own',now()-interval '20 days',now()-interval '80 days',now()-interval '80 days','Demonstração. Parada e com combustível baixo.',14,25,'{"vessel_type":"Lancha","manufacturer":"Real","model":"26","build_year":"2016","title_kind":"TIE","title_expiry":"2026-12-01","insurance_company":"Seguradora Demo","insurance_policy":"APL-4102","insurance_expiry":"2026-12-10","dpem_expiry":"2026-12-05","extinguishers_expiry":"2026-11-30","lifejackets_adult":"6"}'::jsonb,now()-interval '90 days'),
 (proguard_private.demo_mock_id(103),garagem,array[garagem],proguard_private.demo_mock_id(13),'Duna','CE-4103',12,220,75,'own',now()-interval '2 days',now()-interval '4 days',now()-interval '4 days','Demonstração. Embarcação mais usada da garagem.',14,25,'{"vessel_type":"Lancha","manufacturer":"Schaefer","model":"375","build_year":"2022","title_kind":"TIE","title_expiry":"2027-09-01","insurance_company":"Seguradora Demo","insurance_policy":"APL-4103","insurance_expiry":"2027-01-04","lifejackets_adult":"12","lifejackets_expiry":"2027-07-01","fuel_tank_l":"300"}'::jsonb,now()-interval '70 days'),
 (proguard_private.demo_mock_id(104),garagem,array[garagem],proguard_private.demo_mock_id(14),'Estela','CE-4104',7,120,100,'proguard',null,null,null,'Demonstração. Sem saída registrada desde o cadastro.',14,25,'{"vessel_type":"Lancha","manufacturer":"Intermarine","model":"440","build_year":"2014","title_kind":"TIEM (documento anterior)","title_expiry":"2027-02-15","insurance_company":"Seguradora Demo","insurance_policy":"APL-4104","insurance_expiry":"2027-06-20","lifejackets_adult":"6"}'::jsonb,now()-interval '140 days'),
 (proguard_private.demo_mock_id(105),garagem,array[garagem],proguard_private.demo_mock_id(15),'Maré','CE-4105',2,18,25,'none',now()-interval '10 days',now()-interval '12 days',now()-interval '12 days','Demonstração. Jet ski no plano avulso.',7,25,'{"vessel_type":"Jet ski","manufacturer":"Sea-Doo","model":"GTI 130","build_year":"2023","title_kind":"TIE","title_expiry":"2027-05-01","insurance_company":"Seguradora Demo","insurance_policy":"APL-4105","insurance_expiry":"2027-03-15","fuel_request":"Solicitado","fuel_tank_l":"60","lifejackets_adult":"2","lifejackets_expiry":"2027-04-01"}'::jsonb,now()-interval '30 days'),
 (proguard_private.demo_mock_id(106),garagem,array[garagem],proguard_private.demo_mock_id(16),'Vento','CE-4106',2,30,50,'none',now()-interval '6 days',now()-interval '40 days',now()-interval '40 days','Demonstração. Jet ski no plano anual.',7,25,'{"vessel_type":"Jet ski","manufacturer":"Yamaha","model":"VX","build_year":"2020","title_kind":"TIE","title_expiry":"2027-04-12","insurance_company":"Seguradora Demo","insurance_policy":"APL-4106","insurance_expiry":"2027-02-28","lifejackets_adult":"2","lifejackets_expiry":"2027-08-01"}'::jsonb,now()-interval '60 days'),
 (proguard_private.demo_mock_id(107),aluguel,array[aluguel],proguard_private.demo_mock_id(29),'Pérola do Bonfim','CE-4200',12,200,75,'none',now()-interval '1 day',now()-interval '2 hours',null,'Demonstração. Frota de locação, sessão publicada a R$ 4.000,00.',14,25,'{"vessel_type":"Lancha","manufacturer":"Fibrafort","model":"Focker 272","build_year":"2018","title_kind":"TIE","title_expiry":"2027-10-01","insurance_company":"Seguradora Demo","insurance_policy":"APL-4200","insurance_expiry":"2027-05-01","lifejackets_adult":"12","lifejackets_expiry":"2027-05-01"}'::jsonb,now()-interval '80 days'),
 (proguard_private.demo_mock_id(108),aluguel,array[aluguel],proguard_private.demo_mock_id(29),'Valentina','CE-4201',8,110,100,'none',now()-interval '2 days',now()-interval '7 days',now()-interval '7 days','Demonstração. Frota de locação, sessão publicada a R$ 1.700,00.',14,25,'{"vessel_type":"Lancha","manufacturer":"FS","model":"205","build_year":"2017","title_kind":"TIE","title_expiry":"2027-06-01","insurance_company":"Seguradora Demo","insurance_policy":"APL-4201","insurance_expiry":"2027-06-01","lifejackets_adult":"8","lifejackets_expiry":"2027-06-01"}'::jsonb,now()-interval '80 days'),
 (proguard_private.demo_mock_id(109),aluguel,array[aluguel],proguard_private.demo_mock_id(29),'Viva a Vida','CE-4202',10,140,50,'none',now()-interval '4 days',now()-interval '90 days',now()-interval '90 days','Demonstração. Frota de locação, sessão publicada a R$ 2.400,00.',14,25,'{"vessel_type":"Lancha","manufacturer":"Real","model":"31","build_year":"2015","title_kind":"TIE","title_expiry":"2027-03-01","insurance_company":"Seguradora Demo","insurance_policy":"APL-4202","insurance_expiry":"2027-03-20","lifejackets_adult":"10","lifejackets_expiry":"2027-03-01"}'::jsonb,now()-interval '100 days'),
 (proguard_private.demo_mock_id(110),aluguel,array[aluguel],proguard_private.demo_mock_id(29),'Jean Mermoz','CE-4203',20,260,100,'none',now()-interval '1 day',now()-interval '6 days',now()-interval '6 days','Demonstração. Catamarã, sessão publicada a R$ 4.000,00.',14,25,'{"vessel_type":"Catamarã","manufacturer":"Estaleiro Demo","model":"Cat 42","build_year":"2019","title_kind":"TIE","title_expiry":"2027-11-01","insurance_company":"Seguradora Demo","insurance_policy":"APL-4203","insurance_expiry":"2027-09-01","lifejackets_adult":"20","lifejackets_expiry":"2027-09-01"}'::jsonb,now()-interval '80 days'),
 (proguard_private.demo_mock_id(111),aluguel,array[aluguel],proguard_private.demo_mock_id(29),'Refúgio','CE-4204',16,null,null,'unknown',now()-interval '8 days',now()-interval '3 days',null,'Demonstração. Catamarã sob consulta, sem preço publicado.',14,25,'{"vessel_type":"Catamarã","manufacturer":"Estaleiro Demo","model":"Cat 38","build_year":"2013","title_kind":"TIE","insurance_company":"Seguradora Demo","insurance_policy":"APL-4204","lifejackets_adult":"16"}'::jsonb,now()-interval '80 days');

 for i in 1..8 loop
  insert into proguard_private.nautical_cycles(id,vessel_id,stage,requested_at,planned_departure,planned_return,actual_departure,actual_return,completed_at,occupancy,responsible,destination)
  values (proguard_private.demo_mock_id(410+i),proguard_private.demo_mock_id(103),'returned',now()-((8+i*3)||' days')::interval,now()-((8+i*3)||' days')::interval,now()-((8+i*3)||' days')::interval+interval '5 hours',now()-((8+i*3)||' days')::interval,now()-((8+i*3)||' days')::interval+interval '5 hours',now()-((8+i*3)||' days')::interval+interval '6 hours',6,'Paulo Neri','Passeio de demonstração');
 end loop;
 insert into proguard_private.nautical_cycles(id,vessel_id,stage,requested_at,actual_departure,actual_return,completed_at,occupancy,responsible,destination) values
 (proguard_private.demo_mock_id(420),proguard_private.demo_mock_id(100),'returned',now()-interval '20 days',now()-interval '20 days',now()-interval '20 days'+interval '4 hours',now()-interval '20 days'+interval '5 hours',4,'Helena Duarte','Meireles'),
 (proguard_private.demo_mock_id(421),proguard_private.demo_mock_id(100),'returned',now()-interval '12 days',now()-interval '12 days',now()-interval '12 days'+interval '4 hours',now()-interval '12 days'+interval '5 hours',5,'Helena Duarte','Meireles'),
 (proguard_private.demo_mock_id(422),proguard_private.demo_mock_id(100),'returned',now()-interval '5 days',now()-interval '5 days',now()-interval '5 days'+interval '3 hours',now()-interval '5 days'+interval '4 hours',3,'Helena Duarte','Ponte dos Ingleses'),
 (proguard_private.demo_mock_id(430),proguard_private.demo_mock_id(102),'returned',now()-interval '80 days',now()-interval '80 days',now()-interval '80 days'+interval '3 hours',now()-interval '80 days'+interval '4 hours',2,'Marina Costa','Barra do Ceará'),
 (proguard_private.demo_mock_id(440),proguard_private.demo_mock_id(110),'returned',now()-interval '18 days',now()-interval '18 days',now()-interval '18 days'+interval '4 hours',now()-interval '18 days'+interval '5 hours',14,'Frota de locação','Passeio publicado'),
 (proguard_private.demo_mock_id(441),proguard_private.demo_mock_id(110),'returned',now()-interval '6 days',now()-interval '6 days',now()-interval '6 days'+interval '4 hours',now()-interval '6 days'+interval '5 hours',16,'Frota de locação','Passeio publicado'),
 (proguard_private.demo_mock_id(450),proguard_private.demo_mock_id(107),'returned',now()-interval '15 days',now()-interval '15 days',now()-interval '15 days'+interval '4 hours',now()-interval '15 days'+interval '5 hours',8,'Frota de locação','Passeio publicado'),
 (proguard_private.demo_mock_id(451),proguard_private.demo_mock_id(107),'returned',now()-interval '8 days',now()-interval '8 days',now()-interval '8 days'+interval '4 hours',now()-interval '8 days'+interval '5 hours',9,'Frota de locação','Passeio publicado'),
 (proguard_private.demo_mock_id(460),proguard_private.demo_mock_id(106),'returned',now()-interval '40 days',now()-interval '40 days',now()-interval '40 days'+interval '2 hours',now()-interval '40 days'+interval '3 hours',2,'Clara Viana','Beira-mar'),
 (proguard_private.demo_mock_id(470),proguard_private.demo_mock_id(111),'returned',now()-interval '21 days',now()-interval '21 days',now()-interval '21 days'+interval '4 hours',now()-interval '21 days'+interval '5 hours',10,'Frota de locação','Passeio sob consulta'),
 (proguard_private.demo_mock_id(471),proguard_private.demo_mock_id(101),'returned',now()-interval '9 days',now()-interval '9 days',now()-interval '9 days'+interval '3 hours',now()-interval '9 days'+interval '4 hours',4,'Ricardo Belmonte','Meireles');

 insert into proguard_private.nautical_cycles(id,vessel_id,stage,requested_at,planned_departure,planned_return,actual_departure,occupancy,responsible,destination) values
 (proguard_private.demo_mock_id(480),proguard_private.demo_mock_id(101),'preparing',now()-interval '2 hours',day0+interval '1 day 9 hours',day0+interval '1 day 13 hours',null,4,'Ricardo Belmonte','Meireles'),
 (proguard_private.demo_mock_id(481),proguard_private.demo_mock_id(107),'navigating',now()-interval '3 hours',day0+interval '9 hours',day0+interval '13 hours',now()-interval '2 hours',8,'Frota de locação','Meireles'),
 (proguard_private.demo_mock_id(482),proguard_private.demo_mock_id(108),'ready',now()-interval '5 hours',day0+interval '1 day 10 hours',day0+interval '1 day 14 hours',null,6,'Frota de locação','Ponte dos Ingleses'),
 (proguard_private.demo_mock_id(483),proguard_private.demo_mock_id(109),'requested',now()-interval '1 hour',day0+interval '2 days 9 hours',day0+interval '2 days 13 hours',null,5,'Frota de locação','Aguardando saída'),
 (proguard_private.demo_mock_id(484),proguard_private.demo_mock_id(111),'ascent',now()-interval '4 hours',day0+interval '8 hours',day0+interval '12 hours',day0+interval '8 hours',10,'Frota de locação','Retorno à garagem'),
 (proguard_private.demo_mock_id(485),proguard_private.demo_mock_id(105),'requested',now()-interval '30 minutes',day0+interval '1 day 15 hours',day0+interval '1 day 17 hours',null,2,'Otavio Lima','Beira-mar');

 insert into proguard_private.nautical_events(id,vessel_id,cycle_id,source,operation,next_stage,evidence) values
 (proguard_private.demo_mock_id(490),proguard_private.demo_mock_id(107),proguard_private.demo_mock_id(481),'system','advance','navigating','Saída de demonstração'),
 (proguard_private.demo_mock_id(491),proguard_private.demo_mock_id(101),proguard_private.demo_mock_id(480),'system','request','preparing','Preparação de demonstração');

 insert into proguard_private.nautical_slips(code,block_code,vessel_id) values
 ('A1','A',proguard_private.demo_mock_id(100)),('A2','A',proguard_private.demo_mock_id(101)),('A3','A',null),('A4','A',proguard_private.demo_mock_id(102)),
 ('A5','A',null),('A6','A',null),('A7','A',null),('A8','A',null),
 ('B1','B',proguard_private.demo_mock_id(103)),('B2','B',proguard_private.demo_mock_id(104)),('B3','B',null),('B4','B',null),
 ('B5','B',null),('B6','B',null),('B7','B',null),('B8','B',null),
 ('C2','C',null),('C3','C',null),('C4','C',null),
 ('D1','D',null),('D2','D',null),('E1','E',null),('F1','F',null),
 ('C1','C',proguard_private.demo_mock_id(109)),('MPB-1','MPB',proguard_private.demo_mock_id(111)),
 ('LE1','LANCHA-ESTACAO',proguard_private.demo_mock_id(107)),
 ('LM1','LANCHAS-MPB',proguard_private.demo_mock_id(108)),('RB1','RESERVA-BONFIM',proguard_private.demo_mock_id(110)),
 ('JF1','JET-FORA',proguard_private.demo_mock_id(105)),('BOX-1','BOX',proguard_private.demo_mock_id(106));

 insert into proguard_private.nautical_pilots(id,department_id,name,role_label,created_by,request_key) values
 (proguard_private.demo_mock_id(150),garagem,'Helena Duarte','owner',actor,proguard_private.demo_mock_id(150)),
 (proguard_private.demo_mock_id(151),marina,'Marcos Vieira','employee',actor,proguard_private.demo_mock_id(151)),
 (proguard_private.demo_mock_id(152),aluguel,'Patricia Nunes','contractor',actor,proguard_private.demo_mock_id(152));
 insert into proguard_private.nautical_credentials(id,pilot_id,kind,category,document_number,issuer,issued_on,expires_on,expiry_status,evidence,updated_by) values
 (proguard_private.demo_mock_id(153),proguard_private.demo_mock_id(150),'CHA','Arrais Amador','CHA-DEMO-150','Marinha','2024-01-10',(timezone('America/Fortaleza', now()))::date+20,'dated','Carteira de demonstração',actor),
 (proguard_private.demo_mock_id(154),proguard_private.demo_mock_id(151),'CIR','Mestre Amador','CIR-DEMO-151','Marinha','2023-06-01',(timezone('America/Fortaleza', now()))::date+5,'dated','Carteira de demonstração',actor),
 (proguard_private.demo_mock_id(155),proguard_private.demo_mock_id(152),'CHA','Motonauta','CHA-DEMO-152','Marinha','2022-02-01',(timezone('America/Fortaleza', now()))::date-10,'dated','Carteira de demonstração vencida',actor);

 insert into public.company_assets(id,department_id,code,name,category,status,created_by) values
 (proguard_private.demo_mock_id(170),garagem,'AURORA','Aurora','vessel','active',actor),
 (proguard_private.demo_mock_id(171),garagem,'BRUMA','Bruma','vessel','active',actor),
 (proguard_private.demo_mock_id(172),garagem,'CORAL','Coral','vessel','maintenance',actor),
 (proguard_private.demo_mock_id(173),garagem,'DUNA','Duna','vessel','active',actor),
 (proguard_private.demo_mock_id(174),garagem,'ESTELA','Estela','vessel','active',actor),
 (proguard_private.demo_mock_id(175),garagem,'MARE','Maré','vessel','active',actor),
 (proguard_private.demo_mock_id(176),garagem,'VENTO','Vento','vessel','active',actor),
 (proguard_private.demo_mock_id(177),aluguel,'PEROLA','Pérola do Bonfim','vessel','active',actor),
 (proguard_private.demo_mock_id(178),marina,'GUINCHO-01','Guincho da rampa','equipment','active',actor),
 (proguard_private.demo_mock_id(179),zeladoria,'LAVADORA-01','Lavadora de alta pressão','equipment','active',actor),
 (proguard_private.demo_mock_id(180),pousada,'QUARTO-01','Quarto 1','facility','active',actor);
 insert into public.maintenance_orders(id,department_id,asset_id,title,kind,priority,planned_start,planned_end,status,created_by,request_key) values
 (proguard_private.demo_mock_id(181),garagem,proguard_private.demo_mock_id(172),'Bomba de porão','corrective','high',now()-interval '1 day',now()+interval '2 days','in_progress',actor,proguard_private.demo_mock_id(181)),
 (proguard_private.demo_mock_id(182),garagem,proguard_private.demo_mock_id(173),'Troca de impulsor','corrective','normal',now()-interval '20 days',now()-interval '19 days','completed',actor,proguard_private.demo_mock_id(182)),
 (proguard_private.demo_mock_id(183),garagem,proguard_private.demo_mock_id(170),'Revisão de 100 horas','preventive','normal',day0+interval '6 days 8 hours',day0+interval '6 days 12 hours','planned',actor,proguard_private.demo_mock_id(183)),
 (proguard_private.demo_mock_id(184),marina,proguard_private.demo_mock_id(178),'Inspeção do cabo do guincho','inspection','high',day0+interval '2 days 8 hours',day0+interval '2 days 10 hours','planned',actor,proguard_private.demo_mock_id(184));

 select id into perola from proguard_private.services where code='DRAFT-PEROLA';
 select id into valentina from proguard_private.services where code='DRAFT-VALENTINA';
 select id into viva from proguard_private.services where code='DRAFT-VIVA-VIDA';
 select id into jean from proguard_private.services where code='DRAFT-JEAN-MERMOZ';
 select id into jet from proguard_private.services where code='DRAFT-JETSKI';
 select id into pousada_svc from proguard_private.services where code='DRAFT-POUSADA';
 select id into late from proguard_private.services where code='DRAFT-LATE28';
 select id into evento_svc from proguard_private.services where code='DRAFT-EVENTOS';

 insert into proguard_private.booking_resources(id,department_id,name,kind,active) values
 (proguard_private.demo_mock_id(200),aluguel,'Pérola do Bonfim','lancha',true),
 (proguard_private.demo_mock_id(201),aluguel,'Valentina','lancha',true),
 (proguard_private.demo_mock_id(202),aluguel,'Viva a Vida','lancha',true),
 (proguard_private.demo_mock_id(203),aluguel,'Jean Mermoz','catamaran',true),
 (proguard_private.demo_mock_id(204),aluguel,'Jet ski 01','jetski',true),
 (proguard_private.demo_mock_id(205),pousada,'Quarto 1','pousada',true),
 (proguard_private.demo_mock_id(206),restaurante,'Salão Laté 28','restaurante',true),
 (proguard_private.demo_mock_id(207),eventos,'Deck de eventos','evento',true);
 insert into proguard_private.service_resources(service_id,resource_id) values
 (perola,proguard_private.demo_mock_id(200)),(valentina,proguard_private.demo_mock_id(201)),(viva,proguard_private.demo_mock_id(202)),
 (jean,proguard_private.demo_mock_id(203)),(jet,proguard_private.demo_mock_id(204)),(pousada_svc,proguard_private.demo_mock_id(205)),
 (late,proguard_private.demo_mock_id(206)),(evento_svc,proguard_private.demo_mock_id(207));

 insert into proguard_private.bookings(id,customer_id,department_id,kind,status,service_start,service_end,hold_expires_at,service_id,version) values
 (proguard_private.demo_mock_id(320),proguard_private.demo_mock_id(17),aluguel,'lancha','CONFIRMED',day0+interval '9 hours',day0+interval '13 hours',null,perola,1),
 (proguard_private.demo_mock_id(321),proguard_private.demo_mock_id(18),aluguel,'lancha','CONFIRMED',day0+interval '1 day 10 hours',day0+interval '1 day 14 hours',null,valentina,1),
 (proguard_private.demo_mock_id(322),proguard_private.demo_mock_id(18),aluguel,'jetski','CHECKED_IN',day0+interval '15 hours',day0+interval '17 hours',null,jet,1),
 (proguard_private.demo_mock_id(323),proguard_private.demo_mock_id(18),aluguel,'catamaran','CONFIRMED',day0+interval '1 day 9 hours',day0+interval '1 day 13 hours',null,jean,1),
 (proguard_private.demo_mock_id(324),proguard_private.demo_mock_id(20),pousada,'pousada','CONFIRMED',day0+interval '3 days 15 hours',day0+interval '4 days 12 hours',null,pousada_svc,1),
 (proguard_private.demo_mock_id(325),proguard_private.demo_mock_id(19),restaurante,'restaurante','CONFIRMED',day0+interval '4 days 12 hours',day0+interval '4 days 15 hours',null,late,1),
 (proguard_private.demo_mock_id(326),proguard_private.demo_mock_id(21),eventos,'evento','HELD',day0+interval '5 days 18 hours',day0+interval '5 days 23 hours',now()+interval '2 days',evento_svc,1),
 (proguard_private.demo_mock_id(327),proguard_private.demo_mock_id(17),aluguel,'lancha','COMPLETED',day0-interval '3 days'+interval '9 hours',day0-interval '3 days'+interval '13 hours',null,perola,1),
 (proguard_private.demo_mock_id(328),proguard_private.demo_mock_id(18),aluguel,'jetski','COMPLETED',day0-interval '1 day'+interval '10 hours',day0-interval '1 day'+interval '12 hours',null,jet,1);
 insert into proguard_private.booking_codes(code,booking_id,is_current) values
 ('#RL000000101',proguard_private.demo_mock_id(320),true),('#RL000000102',proguard_private.demo_mock_id(321),true),
 ('#RJ000000101',proguard_private.demo_mock_id(322),true),('#RC000000101',proguard_private.demo_mock_id(323),true),
 ('#RP000000101',proguard_private.demo_mock_id(324),true),('#RR000000101',proguard_private.demo_mock_id(325),true),
 ('#RE000000101',proguard_private.demo_mock_id(326),true),('#RL000000103',proguard_private.demo_mock_id(327),true),
 ('#RJ000000102',proguard_private.demo_mock_id(328),true);
 insert into proguard_private.booking_allocations(id,booking_id,resource_id,reason,slot) values
 (proguard_private.demo_mock_id(330),proguard_private.demo_mock_id(320),proguard_private.demo_mock_id(200),'booking',tstzrange(day0+interval '9 hours',day0+interval '13 hours','[)')),
 (proguard_private.demo_mock_id(331),proguard_private.demo_mock_id(321),proguard_private.demo_mock_id(201),'booking',tstzrange(day0+interval '1 day 10 hours',day0+interval '1 day 14 hours','[)')),
 (proguard_private.demo_mock_id(332),proguard_private.demo_mock_id(322),proguard_private.demo_mock_id(204),'booking',tstzrange(day0+interval '15 hours',day0+interval '17 hours','[)')),
 (proguard_private.demo_mock_id(333),proguard_private.demo_mock_id(323),proguard_private.demo_mock_id(203),'booking',tstzrange(day0+interval '1 day 9 hours',day0+interval '1 day 13 hours','[)')),
 (proguard_private.demo_mock_id(334),proguard_private.demo_mock_id(324),proguard_private.demo_mock_id(205),'booking',tstzrange(day0+interval '3 days 15 hours',day0+interval '4 days 12 hours','[)')),
 (proguard_private.demo_mock_id(335),proguard_private.demo_mock_id(325),proguard_private.demo_mock_id(206),'booking',tstzrange(day0+interval '4 days 12 hours',day0+interval '4 days 15 hours','[)')),
 (proguard_private.demo_mock_id(336),proguard_private.demo_mock_id(326),proguard_private.demo_mock_id(207),'booking',tstzrange(day0+interval '5 days 18 hours',day0+interval '5 days 23 hours','[)')),
 (proguard_private.demo_mock_id(337),proguard_private.demo_mock_id(327),proguard_private.demo_mock_id(200),'booking',tstzrange(day0-interval '3 days'+interval '9 hours',day0-interval '3 days'+interval '13 hours','[)')),
 (proguard_private.demo_mock_id(338),proguard_private.demo_mock_id(328),proguard_private.demo_mock_id(204),'booking',tstzrange(day0-interval '1 day'+interval '10 hours',day0-interval '1 day'+interval '12 hours','[)'));

 insert into public.finance_drafts(id,department_id,direction,amount_minor,description,due_date,status,created_by) values
 (proguard_private.demo_mock_id(500),garagem,'receivable',60000,'Mensalidade avulsa de jet ski Maré — R$ 600,00 por mês',(timezone('America/Fortaleza', now()))::date+5,'draft',actor),
 (proguard_private.demo_mock_id(501),garagem,'receivable',42000,'Mensalidade anual de jet ski Vento — R$ 420,00 por mês',(timezone('America/Fortaleza', now()))::date-2,'review_required',actor),
 (proguard_private.demo_mock_id(502),aluguel,'receivable',400000,'Sessão da lancha Pérola do Bonfim — R$ 4.000,00',(timezone('America/Fortaleza', now()))::date,'review_required',actor),
 (proguard_private.demo_mock_id(503),aluguel,'receivable',75000,'Hora de jet ski — R$ 750,00',(timezone('America/Fortaleza', now()))::date+1,'draft',actor),
 (proguard_private.demo_mock_id(504),aluguel,'receivable',170000,'Sessão da lancha Valentina — R$ 1.700,00',(timezone('America/Fortaleza', now()))::date+1,'draft',actor),
 (proguard_private.demo_mock_id(505),aluguel,'receivable',240000,'Sessão da lancha Viva a Vida — R$ 2.400,00',(timezone('America/Fortaleza', now()))::date+2,'draft',actor),
 (proguard_private.demo_mock_id(506),aluguel,'receivable',400000,'Sessão do catamarã Jean Mermoz — R$ 4.000,00',(timezone('America/Fortaleza', now()))::date+1,'draft',actor),
 (proguard_private.demo_mock_id(507),garagem,'receivable',60000,'Pendência de demonstração da embarcação Coral',(timezone('America/Fortaleza', now()))::date-3,'review_required',actor),
 (proguard_private.demo_mock_id(508),zeladoria,'payable',35000,'Reposição de material de zeladoria — demonstração',(timezone('America/Fortaleza', now()))::date+7,'draft',actor);
 insert into public.finance_obligations(id,draft_id,department_id,direction,amount_minor,currency,description,due_date,approved_by) values
 (proguard_private.demo_mock_id(510),proguard_private.demo_mock_id(501),garagem,'receivable',42000,'BRL','Mensalidade anual de jet ski Vento — R$ 420,00 por mês',(timezone('America/Fortaleza', now()))::date-2,reviewer),
 (proguard_private.demo_mock_id(511),proguard_private.demo_mock_id(502),aluguel,'receivable',400000,'BRL','Sessão da lancha Pérola do Bonfim — R$ 4.000,00',(timezone('America/Fortaleza', now()))::date,reviewer),
 (proguard_private.demo_mock_id(512),proguard_private.demo_mock_id(507),garagem,'receivable',60000,'BRL','Pendência de demonstração da embarcação Coral',(timezone('America/Fortaleza', now()))::date-3,reviewer);
 insert into public.finance_settlement_requests(id,obligation_id,department_id,amount_minor,settlement_date,method,evidence_reference,request_key,status,created_by,reviewed_by,reviewed_at,review_reason) values
 (proguard_private.demo_mock_id(520),proguard_private.demo_mock_id(510),garagem,42000,(timezone('America/Fortaleza', now()))::date-1,'pix','Comprovante de demonstração PIX-VENTO',proguard_private.demo_mock_id(520),'verified',actor,reviewer,now(),'Baixa de demonstração conferida.');
 insert into public.finance_cash_movements(id,settlement_id,obligation_id,department_id,direction,amount_minor,currency,settlement_date,verified_by) values
 (proguard_private.demo_mock_id(521),proguard_private.demo_mock_id(520),proguard_private.demo_mock_id(510),garagem,'receivable',42000,'BRL',(timezone('America/Fortaleza', now()))::date-1,reviewer);
 insert into proguard_private.nautical_finance_links(vessel_id,obligation_id,linked_by,evidence) values
 (proguard_private.demo_mock_id(102),proguard_private.demo_mock_id(512),actor,'Pendência de demonstração vinculada à Coral.');

 insert into public.suppliers(id,department_id,name,tax_id,contact,created_by) values
 (proguard_private.demo_mock_id(540),marina,'Náutica Combustíveis Demo','99999999000191','combustivel.demo@example.com',actor),
 (proguard_private.demo_mock_id(541),zeladoria,'Casa do Casco Demo','99999999000192','casco.demo@example.com',actor),
 (proguard_private.demo_mock_id(542),restaurante,'Distribuidora Laté Demo','99999999000193','late.demo@example.com',actor);
 insert into public.inventory_items(id,department_id,sku,name,unit,minimum_stock,stock,created_by) values
 (proguard_private.demo_mock_id(550),marina,'OLEO-2T','Óleo 2 tempos','liter',20,48,actor),
 (proguard_private.demo_mock_id(551),marina,'DIESEL-TANQUE','Diesel do tanque da marina','liter',500,820,actor),
 (proguard_private.demo_mock_id(552),zeladoria,'CERA-CASCO','Cera de casco','unit',6,2,actor),
 (proguard_private.demo_mock_id(553),restaurante,'AGUA-500','Água 500 ml','bottle',24,80,actor),
 (proguard_private.demo_mock_id(554),pousada,'ENXOVAL','Jogo de enxoval','pack',10,18,actor);
 insert into public.inventory_movements(id,department_id,item_id,kind,quantity,balance_after,reference,request_key,created_by) values
 (proguard_private.demo_mock_id(560),marina,proguard_private.demo_mock_id(550),'opening',48,48,'Saldo inicial de demonstração',proguard_private.demo_mock_id(560),actor),
 (proguard_private.demo_mock_id(561),marina,proguard_private.demo_mock_id(551),'opening',820,820,'Saldo inicial de demonstração',proguard_private.demo_mock_id(561),actor),
 (proguard_private.demo_mock_id(562),zeladoria,proguard_private.demo_mock_id(552),'opening',2,2,'Saldo inicial de demonstração',proguard_private.demo_mock_id(562),actor),
 (proguard_private.demo_mock_id(563),restaurante,proguard_private.demo_mock_id(553),'opening',80,80,'Saldo inicial de demonstração',proguard_private.demo_mock_id(563),actor),
 (proguard_private.demo_mock_id(564),pousada,proguard_private.demo_mock_id(554),'opening',18,18,'Saldo inicial de demonstração',proguard_private.demo_mock_id(564),actor);
 insert into public.purchase_orders(id,department_id,supplier_id,item_id,quantity,unit_minor,received_quantity,status,request_key,created_by) values
 (proguard_private.demo_mock_id(570),zeladoria,proguard_private.demo_mock_id(541),proguard_private.demo_mock_id(552),12,2500,0,'pending',proguard_private.demo_mock_id(570),actor),
 (proguard_private.demo_mock_id(571),restaurante,proguard_private.demo_mock_id(542),proguard_private.demo_mock_id(553),40,200,0,'pending',proguard_private.demo_mock_id(571),actor);

 insert into public.business_partners(id,department_id,name,category,contact,agreement_reference,created_by) values
 (proguard_private.demo_mock_id(580),marina,'Capitania dos Portos — demonstração','licensing','capitania.demo@example.com','Convênio de demonstração',actor),
 (proguard_private.demo_mock_id(581),comercial,'Agência Maré Alta','tourism','marealta.demo@example.com','Indicação de passeios',actor),
 (proguard_private.demo_mock_id(582),zeladoria,'Oficina do Casco','service','oficina.demo@example.com','Manutenção de casco',actor);
 insert into public.sales_opportunities(id,department_id,customer_id,partner_id,title,estimated_minor,stage,next_followup,version,created_by,request_key) values
 (proguard_private.demo_mock_id(590),aluguel,proguard_private.demo_mock_id(17),proguard_private.demo_mock_id(581),'Temporada da Pérola do Bonfim',400000,'proposal',(timezone('America/Fortaleza', now()))::date+2,2,actor,proguard_private.demo_mock_id(590)),
 (proguard_private.demo_mock_id(591),aluguel,proguard_private.demo_mock_id(18),null,'Hora de jet ski',75000,'won',null,2,actor,proguard_private.demo_mock_id(591)),
 (proguard_private.demo_mock_id(592),venda,proguard_private.demo_mock_id(23),null,'Proposta de lancha sem preço publicado',null,'negotiation',(timezone('America/Fortaleza', now()))::date,2,actor,proguard_private.demo_mock_id(592)),
 (proguard_private.demo_mock_id(593),eventos,proguard_private.demo_mock_id(21),null,'Confraternização no deck',null,'qualified',(timezone('America/Fortaleza', now()))::date+4,1,actor,proguard_private.demo_mock_id(593)),
 (proguard_private.demo_mock_id(594),pousada,proguard_private.demo_mock_id(20),null,'Fim de semana na pousada',null,'new',(timezone('America/Fortaleza', now()))::date+3,1,actor,proguard_private.demo_mock_id(594)),
 (proguard_private.demo_mock_id(595),comercial,proguard_private.demo_mock_id(25),proguard_private.demo_mock_id(581),'Pacote do Hotel das Dunas',null,'qualified',(timezone('America/Fortaleza', now()))::date+1,1,actor,proguard_private.demo_mock_id(595));
 insert into public.sales_stage_events(id,opportunity_id,department_id,version,stage,note,actor_id) values
 (proguard_private.demo_mock_id(600),proguard_private.demo_mock_id(590),aluguel,1,'new','Oportunidade de demonstração aberta.',actor),
 (proguard_private.demo_mock_id(601),proguard_private.demo_mock_id(590),aluguel,2,'proposal','Proposta no valor publicado da sessão, R$ 4.000,00.',actor),
 (proguard_private.demo_mock_id(602),proguard_private.demo_mock_id(591),aluguel,1,'new','Pedido de hora de jet ski.',actor),
 (proguard_private.demo_mock_id(603),proguard_private.demo_mock_id(591),aluguel,2,'won','Fechado no preço publicado de R$ 750,00 a hora.',actor),
 (proguard_private.demo_mock_id(604),proguard_private.demo_mock_id(592),venda,1,'new','Interesse de compra.',actor),
 (proguard_private.demo_mock_id(605),proguard_private.demo_mock_id(592),venda,2,'negotiation','Negociação sem valor de tabela.',actor),
 (proguard_private.demo_mock_id(606),proguard_private.demo_mock_id(593),eventos,1,'qualified','Evento qualificado, serviço sob consulta.',actor),
 (proguard_private.demo_mock_id(607),proguard_private.demo_mock_id(594),pousada,1,'new','Pedido inicial de hospedagem.',actor),
 (proguard_private.demo_mock_id(608),proguard_private.demo_mock_id(595),comercial,1,'qualified','Hotel indicado pela agência parceira.',actor);

 insert into public.service_work_orders(id,department_id,customer_id,asset_id,title,description,priority,due_at,status,version,created_by,request_key) values
 (proguard_private.demo_mock_id(610),zeladoria,proguard_private.demo_mock_id(26),proguard_private.demo_mock_id(179),'Lavagem da Bruma','Lavagem completa de casco e convés depois do passeio.', 'normal',day0+interval '1 day 16 hours','in_progress',2,actor,proguard_private.demo_mock_id(610)),
 (proguard_private.demo_mock_id(611),marina,proguard_private.demo_mock_id(27),proguard_private.demo_mock_id(178),'Teste do guincho','Conferir o guincho antes do movimento de subida da Refúgio.','high',day0+interval '8 hours','open',1,actor,proguard_private.demo_mock_id(611)),
 (proguard_private.demo_mock_id(612),pousada,proguard_private.demo_mock_id(20),proguard_private.demo_mock_id(180),'Preparar quarto 1','Trocar enxoval e revisar ar-condicionado para o Casal Ferreira.','normal',day0+interval '3 days 14 hours','open',1,actor,proguard_private.demo_mock_id(612));
 insert into public.service_work_events(id,order_id,department_id,version,event,note,actor_id) values
 (proguard_private.demo_mock_id(613),proguard_private.demo_mock_id(610),zeladoria,1,'created','Ordem de demonstração aberta.',actor),
 (proguard_private.demo_mock_id(614),proguard_private.demo_mock_id(610),zeladoria,2,'started','Lavagem em andamento.',actor),
 (proguard_private.demo_mock_id(615),proguard_private.demo_mock_id(611),marina,1,'created','Ordem de demonstração aberta.',actor),
 (proguard_private.demo_mock_id(616),proguard_private.demo_mock_id(612),pousada,1,'created','Ordem de demonstração aberta.',actor);

 insert into public.business_documents(id,department_id,title,category,document_reference,issued_on,expires_on,status,created_by,reviewed_by,reviewed_at,review_note,request_key) values
 (proguard_private.demo_mock_id(620),marina,'Alvará de funcionamento — demonstração','license','ALVARA-DEMO-2026','2026-01-15','2027-01-15','approved',actor,reviewer,now(),'Documento de demonstração aprovado.',proguard_private.demo_mock_id(620)),
 (proguard_private.demo_mock_id(621),garagem,'Apólice guarda-náutica — demonstração','insurance','APL-GUARDA-DEMO','2026-03-01','2027-03-01','approved',actor,reviewer,now(),'Documento de demonstração aprovado.',proguard_private.demo_mock_id(621)),
 (proguard_private.demo_mock_id(622),aluguel,'Contrato de locação padrão','contract','CTR-LOC-DEMO','2026-02-01',null,'draft',actor,null,null,null,proguard_private.demo_mock_id(622)),
 (proguard_private.demo_mock_id(623),habilitacao,'Credenciamento do curso','certificate','CURSO-HAB-DEMO','2026-01-01','2026-12-31','approved',actor,reviewer,now(),'Documento de demonstração aprovado.',proguard_private.demo_mock_id(623));

 insert into public.operational_tasks(id,department_id,title,description,due_at,status,created_by) values
 (proguard_private.demo_mock_id(630),garagem,'Abastecer Coral','Solicitação de abastecimento registrada no cadastro da embarcação.',day0+interval '18 hours','open',actor),
 (proguard_private.demo_mock_id(631),garagem,'Giro motor da Estela','O intervalo de giro venceu e não há saída registrada.',day0+interval '1 day 9 hours','open',actor),
 (proguard_private.demo_mock_id(632),aluguel,'Preparar Pérola do Bonfim','Conferir coletes e combustível antes da sessão das 9h.',day0+interval '8 hours','in_progress',actor),
 (proguard_private.demo_mock_id(633),pousada,'Conferir enxoval do quarto 1','Separar o jogo de cama da reserva do Casal Ferreira.',day0+interval '3 days 11 hours','open',actor),
 (proguard_private.demo_mock_id(634),restaurante,'Fechar cardápio do fim de semana','Confirmar com a cozinha o menu de demonstração.',day0-interval '1 day','done',actor),
 (proguard_private.demo_mock_id(635),habilitacao,'Aula prática do Thiago','Saída acompanhada na área de habilitação.',day0+interval '2 days 8 hours','open',actor);

 insert into public.mary_knowledge(id,department_id,title,answer,source_reference,audience,status,created_by,reviewed_by,reviewed_at) values
 (proguard_private.demo_mock_id(640),marina,'Horário da marina na demonstração','A marina de demonstração funciona todos os dias, das 8h às 18h, no horário de Fortaleza.','Roteiro de demonstração','internal','published',actor,reviewer,now()),
 (proguard_private.demo_mock_id(641),aluguel,'O que o passageiro leva no passeio','Levar documento com foto, protetor solar e uma muda de roupa. O colete é fornecido a bordo.','Roteiro de demonstração','internal','published',actor,reviewer,now()),
 (proguard_private.demo_mock_id(642),garagem,'Planos de jet ski já cadastrados','O plano avulso é R$ 600,00 por mês e o plano anual é R$ 420,00 por mês.','Tabela já cadastrada no ERP','internal','published',actor,reviewer,now());

 insert into public.mary_review_requests(id,department_id,channel,action_type,summary,status,created_by) values
 (proguard_private.demo_mock_id(650),aluguel,'whatsapp','booking_request','Família Andrade pediu a Pérola do Bonfim para amanhã cedo. Aguardando confirmação humana.', 'pending',actor),
 (proguard_private.demo_mock_id(651),comercial,'instagram','customer_support','Hotel das Dunas perguntou sobre um pacote de fim de semana.','pending',actor),
 (proguard_private.demo_mock_id(652),garagem,'erp','financial_question','Proprietária da Coral quer saber a pendência em aberto.','pending',actor);

 insert into proguard_private.marketing_plans(id,department_id,title,channel,objective,start_on,end_on,budget_minor,status,created_by,request_key,reviewed_by,reviewed_at,review_note) values
 (proguard_private.demo_mock_id(660),aluguel,'Temporada de passeios — demonstração','instagram','Mostrar a frota já publicada no catálogo, sem criar preço novo.',(timezone('America/Fortaleza', now()))::date,(timezone('America/Fortaleza', now()))::date+30,0,'approved',actor,proguard_private.demo_mock_id(660),reviewer,now(),'Plano de demonstração sem verba.'),
 (proguard_private.demo_mock_id(661),pousada,'Fim de semana na pousada — rascunho','whatsapp','Convidar hóspedes já cadastrados. Não envia mensagem.',(timezone('America/Fortaleza', now()))::date+7,(timezone('America/Fortaleza', now()))::date+21,0,'draft',actor,proguard_private.demo_mock_id(661),null,null,null);
 insert into proguard_private.marketing_daily(id,plan_id,report_date,spend_minor,impressions,clicks,conversions,evidence,created_by) values
 (proguard_private.demo_mock_id(662),proguard_private.demo_mock_id(660),(timezone('America/Fortaleza', now()))::date-1,0,1200,48,3,'Print de demonstração do gerenciador, sem gasto.',actor);

 update proguard_private.services set active=true where code like 'DRAFT-%';
end $$;

drop function proguard_private.demo_mock_id(integer);
commit;
