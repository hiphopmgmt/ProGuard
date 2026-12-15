
-- No provider calls. Execute inside a rolled-back transaction.
do $test$
declare c record; actual text;
begin
 for c in select * from (values
 ('Bom dia','Olá! Como posso ajudar?','Bom dia! Como posso ajudar?'),
 ('BOA TARDE!','Olá! Estávamos conversando sobre os passeios.','Boa tarde! Estávamos conversando sobre os passeios.'),
 ('Boa noite, quanto custa o jet ski?','O passeio custa R$ 750,00 por hora.','Boa noite! O passeio custa R$ 750,00 por hora.'),
 ('Oi, bom dia! Quero reservar.','Olá! Como posso ajudar?','Bom dia! Como posso ajudar?'),
 ('Olá, boa tarde Mary!','Boa tarde! Como posso ajudar?','Boa tarde! Como posso ajudar?'),
 ('Boa noite','Boa noite! Boa tarde! Como posso ajudar?','Boa noite! Como posso ajudar?'),
 ('Valores?','O valor é R$ 750,00.','O valor é R$ 750,00.'),
 ('Quero saber o horário de amanhã de manhã','Vou consultar.','Vou consultar.'),
 ('Bom dia','Olá!','Bom dia!'),
 ('Boa tarde',null,null)
 ) as v(message,reply,expected) loop
 actual:=proguard_private.mary_mirror_greeting(c.message,c.reply);
 if actual is distinct from c.expected then raise exception 'Greeting regression: % / %',c.message,actual;end if;
 end loop;
 if has_function_privilege('anon','proguard_private.mary_mirror_greeting(text,text)','EXECUTE') or has_function_privilege('authenticated','proguard_private.mary_mirror_greeting(text,text)','EXECUTE') then raise exception 'Greeting helper unexpectedly exposed';end if;
end;$test$;
