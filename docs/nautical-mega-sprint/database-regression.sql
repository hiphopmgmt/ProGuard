
do $test$
declare x jsonb;
begin
 x:=proguard_private.nautical_mary_edit_payload('{"fuel_percent":75}'::jsonb,'{"fuel_tank_l":200}'::jsonb);
 if (x->>'fuel_liters')::numeric<>150 then raise exception 'Percent conversion failed';end if;
 x:=proguard_private.nautical_mary_edit_payload('{"fuel_liters":80}'::jsonb,'{"fuel_tank_l":200}'::jsonb);
 if x->>'fuel_percent'<>'40' then raise exception 'Liter conversion failed';end if;
 x:=proguard_private.nautical_mary_edit_payload('{"fuel_percent":75}'::jsonb,'{}'::jsonb);
 if x->'fuel_liters' is distinct from 'null'::jsonb then raise exception 'Unknown tank must clear stale measurement';end if;
 begin perform proguard_private.nautical_mary_edit_payload('{"fuel_liters":201}','{"fuel_tank_l":200}');raise exception 'Overcapacity accepted';exception when check_violation then null;end;
 begin perform proguard_private.nautical_mary_edit_payload('{"fuel_percent":101}','{}');raise exception 'Invalid percent accepted';exception when check_violation then null;end;
 begin perform proguard_private.nautical_mary_edit_payload('{"registration":"NEW"}','{}');raise exception 'Registration accepted';exception when insufficient_privilege then null;end;
 begin perform proguard_private.nautical_mary_edit_payload('{"owner_id":"x"}','{}');raise exception 'Ownership accepted';exception when insufficient_privilege then null;end;
 begin perform proguard_private.nautical_mary_edit_payload('{"technical_profile":{"fuel_tank_l":200}}','{}');raise exception 'Tank capacity accepted';exception when insufficient_privilege then null;end;
 begin perform proguard_private.nautical_mary_edit_payload('{"technical_profile":{"motor_1_hours":99}}','{"motor_1_hours":100}');raise exception 'Decreasing hours accepted';exception when check_violation then null;end;
 x:=proguard_private.nautical_mary_edit_payload('{"technical_profile":{"motor_2_hours":"101.5"}}','{"motor_2_hours":100}');
 if x->'technical_profile'->>'motor_2_hours'<>'101.5' then raise exception 'Hours edit failed';end if;
 if proguard_private.nautical_mary_command('Atualize o combustível da Ventura 250 para 75%')<>'atualizar embarcação | Ventura 250 | gasolina percentual | 75' then raise exception 'Fuel alias failed';end if;
 if proguard_private.nautical_mary_command('Registre o horímetro do motor 2 da Ventura 250 para 327 horas')<>'atualizar embarcação | Ventura 250 | horimetro motor 2 | 327' then raise exception 'Hours alias failed';end if;
 if proguard_private.nautical_mary_command('Agende a descida da Ventura 250 para 2027-01-01T09:00-03:00')<>'agendar descida | Ventura 250 | 2027-01-01T09:00-03:00' then raise exception 'Schedule alias failed';end if;
 if proguard_private.nautical_mary_command('não atualize o combustível da Ventura 250 para 75%')<>'não atualize o combustível da Ventura 250 para 75%' then raise exception 'Negative request matched';end if;
 if proguard_private.nautical_mary_command('marcar pronta | X | 1 | inspeção | CONFIRMO')<>'marcar pronta | X | 1 | inspeção | CONFIRMO' then raise exception 'Existing physical confirmation changed';end if;
 if has_function_privilege('anon','proguard_private.nautical_mary_edit_payload(jsonb,jsonb)','EXECUTE') or has_function_privilege('authenticated','proguard_private.nautical_mary_edit_payload(jsonb,jsonb)','EXECUTE') or has_function_privilege('service_role','proguard_private.nautical_mary_edit_payload(jsonb,jsonb)','EXECUTE') then raise exception 'Internal helper exposed';end if;
end;$test$;
