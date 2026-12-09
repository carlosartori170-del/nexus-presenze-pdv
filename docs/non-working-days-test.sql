begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
do $test$
declare r jsonb; req uuid:=gen_random_uuid(); payload jsonb:='{"pdv":1,"giorno":"2027-12-30","non_lavorativa":true}';
begin
 r:=public.nexus_portale_pdv('non_lavorativa_salva',payload,req);
 if r->>'non_lavorativa'<>'true' then raise exception 'mark failed';end if;
 if public.nexus_portale_pdv('non_lavorativa_salva',payload,req)<>r then raise exception 'idempotency failed';end if;
 r:=public.nexus_portale_pdv('non_lavorative_elenco','{"dal":"2027-12-30","al":"2027-12-30"}');
 if jsonb_array_length(r)<>1 then raise exception 'list failed';end if;
 perform set_config('request.jwt.claim.sub','ec6fda9f-6be7-48de-bc56-17abacdc0b9b',true);
 r:=public.nexus_portale_pdv('non_lavorative_elenco','{"dal":"2027-12-30","al":"2027-12-30"}');
 if jsonb_array_length(r)<>1 then raise exception 'shared list failed';end if;
 perform public.nexus_portale_pdv('non_lavorativa_salva','{"pdv":1,"giorno":"2027-12-30","non_lavorativa":false}',gen_random_uuid());
 r:=public.nexus_portale_pdv('non_lavorative_elenco','{"dal":"2027-12-30","al":"2027-12-30"}');
 if jsonb_array_length(r)<>0 then raise exception 'restore failed';end if;
 perform set_config('request.jwt.claim.sub','e19e264a-9ce9-4537-8e2c-78d30eb238a1',true);
 begin
  perform public.nexus_portale_pdv('non_lavorativa_salva',payload,gen_random_uuid());
  raise exception 'unauthorized write allowed';
 exception when insufficient_privilege then null;end;
 begin
  perform public.nexus_portale_pdv('non_lavorative_elenco','{}');
  raise exception 'unauthorized read allowed';
 exception when insufficient_privilege then null;end;
end $test$;
rollback;
