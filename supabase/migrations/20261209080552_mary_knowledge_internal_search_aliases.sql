create or replace function public.search_mary_knowledge(p_query text)
returns table(id uuid,title text,answer text,source_reference text)
language sql stable set search_path to '' as $$
 with q as (
  select pg_catalog.plainto_tsquery('portuguese',p_query) as terms,
    pg_catalog.regexp_replace(pg_catalog.lower(pg_catalog.btrim(p_query)), '[?.! ]+$', '') as normalized
 ), aliases(phrase,article) as (
  values ('endereço','Onde fica a Marina ProGuard?'),
         ('qual é o endereço','Onde fica a Marina ProGuard?'),
         ('que horas abre sábado','Qual é o horário da Marina ProGuard?'),
         ('qual é o horário de sábado','Qual é o horário da Marina ProGuard?'),
         ('quero uma lancha para 12 pessoas','Como é a lancha Valentina?')
 )
 select k.id,k.title,k.answer,k.source_reference
 from public.mary_knowledge k cross join q
 left join aliases a on a.phrase=q.normalized and a.article=k.title
 where k.status='published' and pg_catalog.char_length(pg_catalog.btrim(p_query)) between 3 and 200
 and (a.article is not null or pg_catalog.to_tsvector('portuguese',k.title||' '||k.answer) @@ q.terms)
 order by (a.article is not null) desc,
 pg_catalog.ts_rank(pg_catalog.to_tsvector('portuguese',k.title||' '||k.answer),q.terms) desc,k.id limit 5;
$$;
