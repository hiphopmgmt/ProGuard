-- Bounded natural-language aliases for the previously reviewed Marina services FAQ.
-- No expansion to sensitive requests or unreviewed answer content.
CREATE OR REPLACE FUNCTION proguard_private.mary_external_faq(p_department uuid, p_question text)
 RETURNS TABLE(id uuid, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with matches as (
 select k.id,k.answer from public.mary_knowledge k
 where k.department_id=p_department and k.status='published' and k.audience='external_review'
 and char_length(trim(p_question)) between 3 and 160 and char_length(k.answer)<=2000
 and ( regexp_replace(lower(trim(k.title)),'[?.! ]+$','')=regexp_replace(lower(trim(p_question)),'[?.! ]+$','') or (
 k.title='O que tem na Marina ProGuard?'
 and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a'
 and regexp_replace(regexp_replace(translate(lower(trim(p_question)), 'áàâãäéèêëíìîïóòôõöúùûüç','aaaaaeeeeiiiiooooouuuuc'),'[?.! ]+$',''),'^(oi|ola|bom dia|boa tarde|boa noite)[,!. ]+','') in (
 'o que tem na marina proguard','o que tem na marina','o que tem na proguard','quais os servicos da marina','quais sao os servicos da marina','quais servicos voces oferecem','quais sao os servicos da proguard','o que voces oferecem','o que a marina oferece','o que a proguard oferece','quais as atividades da marina','quais sao as atividades da marina','o que posso fazer na marina','quero conhecer a marina','me fale sobre a marina','me fala sobre a marina','me conte sobre a marina','quero saber mais sobre a marina','como funciona a marina','o que tem para fazer na marina','o que fazer na marina','quais sao as opcoes de lazer na marina'
 )
 ) )
 ) select m.id,m.answer from matches m where (select count(*) from matches)=1;
$function$;
