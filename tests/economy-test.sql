BEGIN;
DO $test$
DECLARE g jsonb;d jsonb;p jsonb;bad jsonb;denied boolean;req uuid:=gen_random_uuid();row_data jsonb;gid uuid;
BEGIN
 PERFORM set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
 PERFORM set_config('request.jwt.claims','{"sub":"c1471010-7afd-4f5f-98b1-04006d7943bc","role":"authenticated"}',true);
 IF (public.nexus_portale_pdv('avvio')->>'puo_gestire_economia')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'Carlo permission missing';END IF;
 d:='{"righe":[{"persona":4,"intervalli":[{"inizio":"2027-10-25T08:00","fine":"2027-10-25T18:00"}]}],"colli":300,"allineamento":true,"ore_economia":2,"note":"ROLLBACK economia"}';
 p:=jsonb_build_object('pdv',12,'giorno','2027-10-25','revisione',0,'dati',d);
 g:=public.nexus_portale_pdv('conferma',p,req);gid:=(g->>'id')::uuid;
 IF public.nexus_portale_pdv('conferma',p,req)<>g THEN RAISE EXCEPTION 'Idempotence failed';END IF;
 SELECT to_jsonb(c) INTO row_data FROM public."ColliRete" c WHERE "NexusGiornata"=gid;
 IF (row_data->>'OreEconomia')::numeric<>2 OR (row_data->>'OreSenzaAllineamento')::numeric<>3 OR (row_data->>'Produttivita')::numeric<>100 THEN RAISE EXCEPTION 'Wrong net calculation: %',row_data;END IF;
 IF (SELECT sum("OreTotali") FROM public."PresenzeRete" WHERE "NexusGiornata"=gid)<>10 THEN RAISE EXCEPTION 'Economy changed gross hours';END IF;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(public.nexus_portale_pdv('archivio','{"pdv":12,"dal":"2027-10-25","al":"2027-10-25"}')) entry(value) WHERE (entry.value->>'ore_economia')::numeric=2) THEN RAISE EXCEPTION 'Archive allocation missing';END IF;
 PERFORM set_config('request.jwt.claim.sub','ec6fda9f-6be7-48de-bc56-17abacdc0b9b',true);
 IF (public.nexus_portale_pdv('avvio')->>'puo_gestire_economia')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'Filippo permission missing';END IF;
 d:=g->'dati';d:=jsonb_set(d,'{ore_economia}','1');
 g:=public.nexus_portale_pdv('correggi',jsonb_build_object('pdv',12,'giorno','2027-10-25','giornata_id',gid,'revisione',g->'revisione','dati',d,'motivo','ROLLBACK'),gen_random_uuid());
 -- Old clients omit the field: preserve the recorded allocation.
 d:=(g->'dati')-'ore_economia';
 g:=public.nexus_portale_pdv('correggi',jsonb_build_object('pdv',12,'giorno','2027-10-25','giornata_id',gid,'revisione',g->'revisione','dati',d,'motivo','ROLLBACK old client'),gen_random_uuid());
 IF (g#>>'{dati,ore_economia}')::numeric<>1 THEN RAISE EXCEPTION 'Old client erased allocation';END IF;
 FOR bad IN SELECT value FROM jsonb_array_elements('[-1,6,1.111,"2",null]'::jsonb) LOOP
  denied:=false;
  BEGIN
   PERFORM public.nexus_portale_pdv('correggi',jsonb_build_object('pdv',12,'giorno','2027-10-25','giornata_id',gid,'revisione',g->'revisione','dati',jsonb_set(g->'dati','{ore_economia}',bad),'motivo','ROLLBACK invalid'),gen_random_uuid());
  EXCEPTION WHEN SQLSTATE '22023' THEN denied:=true;END;
  IF NOT denied THEN RAISE EXCEPTION 'Invalid value accepted: %',bad;END IF;
 END LOOP;
 g:=public.nexus_portale_pdv('sblocca',jsonb_build_object('pdv',12,'giorno','2027-10-25','revisione',g->'revisione','motivo','ROLLBACK'),gen_random_uuid());
 IF (SELECT "OreEconomia" FROM public."ColliRete" WHERE "NexusGiornata"=gid)<>1 THEN RAISE EXCEPTION 'Reopening changed official value';END IF;
 PERFORM set_config('request.jwt.claim.sub','84343048-1ce7-49bd-a17d-498f6835bd6f',true);
 IF (public.nexus_portale_pdv('avvio')->>'puo_gestire_economia')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'Supervisor got economy permission';END IF;
 FOR bad IN SELECT value FROM jsonb_array_elements('[0,2]'::jsonb) LOOP
  denied:=false;
  BEGIN
   PERFORM public.nexus_portale_pdv('conferma',jsonb_build_object('pdv',12,'giorno','2027-10-25','revisione',g->'revisione','dati',jsonb_set(g->'dati','{ore_economia}',bad)),gen_random_uuid());
  EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
  IF NOT denied THEN RAISE EXCEPTION 'Supervisor altered economy';END IF;
 END LOOP;
 g:=public.nexus_portale_pdv('conferma',jsonb_build_object('pdv',12,'giorno','2027-10-25','revisione',g->'revisione','dati',(g->'dati')-'ore_economia'),gen_random_uuid());
 IF (g#>>'{dati,ore_economia}')::numeric<>1 THEN RAISE EXCEPTION 'Supervisor confirmation erased economy';END IF;
 PERFORM set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
 -- Equality is allowed: no division by zero.
 g:=public.nexus_portale_pdv('correggi',jsonb_build_object('pdv',12,'giorno','2027-10-25','giornata_id',gid,'revisione',g->'revisione','dati',jsonb_set(g->'dati','{ore_economia}','5'),'motivo','ROLLBACK zero net'),gen_random_uuid());
 IF (SELECT "OreSenzaAllineamento" FROM public."ColliRete" WHERE "NexusGiornata"=gid)<>0 OR (SELECT "Produttivita" FROM public."ColliRete" WHERE "NexusGiornata"=gid) IS NOT NULL THEN RAISE EXCEPTION 'Zero net not handled';END IF;
 g:=public.nexus_portale_pdv('correggi',jsonb_build_object('pdv',12,'giorno','2027-10-25','giornata_id',gid,'revisione',g->'revisione','nuovo_pdv',13,'dati',g->'dati','motivo','ROLLBACK store move'),gen_random_uuid());
 IF (SELECT count(*) FROM public."ColliRete" WHERE "NexusGiornata"=gid)<>1 OR (SELECT "ID_PDV" FROM public."ColliRete" WHERE "NexusGiornata"=gid)<>13 OR (SELECT "OreEconomia" FROM public."ColliRete" WHERE "NexusGiornata"=gid)<>5 THEN RAISE EXCEPTION 'Move duplicated/lost allocation';END IF;
 PERFORM public.nexus_portale_pdv('elimina',jsonb_build_object('pdv',13,'giorno','2027-10-25','giornata_id',gid,'revisione',g->'revisione','motivo','ROLLBACK','conferma_eliminazione',true),gen_random_uuid());
 IF EXISTS(SELECT 1 FROM public."ColliRete" WHERE "NexusGiornata"=gid) THEN RAISE EXCEPTION 'Delete left economy';END IF;
END $test$;

SELECT 'PASS economy allocation lifecycle and permissions' AS result;
ROLLBACK;
