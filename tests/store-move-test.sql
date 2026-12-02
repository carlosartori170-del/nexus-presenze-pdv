BEGIN;
SELECT set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
SELECT set_config('request.jwt.claims','{"sub":"c1471010-7afd-4f5f-98b1-04006d7943bc","role":"authenticated"}',true);
SET LOCAL ROLE authenticated;
DO $test$
DECLARE p jsonb;g jsonb;moved jsonb;same jsonb;q jsonb;id uuid;req uuid:=gen_random_uuid();denied boolean;history jsonb;
BEGIN
 p:='{"pdv":8,"giorno":"2027-07-12","revisione":0,"dati":{"colli":526,"allineamento":false,"note":"ROLLBACK TEST","righe":[{"persona":4,"intervalli":[{"inizio":"2027-07-12T20:30","fine":"2027-07-13T00:45"}]}]}}';
 g:=public.nexus_portale_pdv('conferma',p,gen_random_uuid());id:=(g->>'id')::uuid;
 p:=jsonb_set(p,'{revisione}','1')||jsonb_build_object('giornata_id',id,'nuovo_pdv',13,'nuovo_giorno','2027-07-11','motivo','ROLLBACK: negozio e giornata errati, date effettive corrette');
 moved:=public.nexus_portale_pdv('correggi',p,req);
 same:=public.nexus_portale_pdv('correggi',p,req);
 IF same<>moved OR moved->>'id'<>g->>'id' OR (moved->>'pdv')::int<>13 OR moved->>'giorno'<>'2027-07-11' OR moved->'dati'<>g->'dati' THEN RAISE EXCEPTION 'Store/date move changed data or identity';END IF;
 IF public.nexus_portale_pdv('giornata','{"pdv":8,"giorno":"2027-07-12"}',null)->'giornata'<>'null'::jsonb THEN RAISE EXCEPTION 'Source row remains';END IF;
 IF (SELECT count(*) FROM public."PresenzeRete" WHERE "NexusGiornata"=id)<>1 OR NOT EXISTS(SELECT 1 FROM public."PresenzeRete" WHERE "NexusGiornata"=id AND "ID_PDV"=13 AND "PuntoVendita"='Lonate Pozzolo' AND "Data"='2027-07-11' AND "DataInizio1"='2027-07-12' AND "DataFine1"='2027-07-13' AND "OreTotali"=4.25) THEN RAISE EXCEPTION 'Presence move failed';END IF;
 IF (SELECT count(*) FROM public."ColliRete" WHERE "NexusGiornata"=id)<>1 OR NOT EXISTS(SELECT 1 FROM public."ColliRete" WHERE "NexusGiornata"=id AND "ID_PDV"=13 AND "PuntoVendita"='Lonate Pozzolo' AND "Data"='2027-07-11' AND "Colli"=526 AND "OreLavorate"=4.25) THEN RAISE EXCEPTION 'Production move failed';END IF;
 history:=public.nexus_portale_pdv('audit','{"pdv":13,"giorno":"2027-07-11"}',null);
 IF jsonb_array_length(history)<>2 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(history) x WHERE x#>>'{prima,pdv}'='8' AND x#>>'{dopo,pdv}'='13' AND x#>>'{prima,giorno}'='2027-07-12' AND x#>>'{dopo,giorno}'='2027-07-11') THEN RAISE EXCEPTION 'Move audit failed';END IF;
 -- Occupied store/date must not merge or replace existing work.
 PERFORM public.nexus_portale_pdv('conferma','{"pdv":12,"giorno":"2027-07-11","revisione":0,"dati":{"colli":0,"allineamento":false,"note":"ROLLBACK target","righe":[]}}',gen_random_uuid());
 p:=jsonb_set(jsonb_set(jsonb_set(p,'{pdv}','13'),'{giorno}','"2027-07-11"'),'{revisione}','2');
 q:=jsonb_set(p,'{nuovo_pdv}','12');
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('correggi',q,gen_random_uuid());EXCEPTION WHEN unique_violation THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Occupied target allowed';END IF;
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('correggi',jsonb_set(p,'{nuovo_pdv}','999999'),gen_random_uuid());EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Inactive/unknown destination allowed';END IF;
 IF public.nexus_portale_pdv('giornata','{"pdv":13,"giorno":"2027-07-11"}',null)->'giornata'<>moved THEN RAISE EXCEPTION 'Rejected move damaged source';END IF;
 -- Store-only correction keeps dates and original payload.
 p:=jsonb_set(p,'{nuovo_pdv}','8');
 moved:=public.nexus_portale_pdv('correggi',p,gen_random_uuid());
 IF moved->'dati'<>g->'dati' OR moved->>'giorno'<>'2027-07-11' OR (moved->>'pdv')::int<>8 THEN RAISE EXCEPTION 'Store-only correction failed';END IF;
 IF NOT EXISTS(SELECT 1 FROM public."PresenzeRete" WHERE "NexusGiornata"=id AND "ID_PDV"=8 AND "Data"='2027-07-11' AND "NexusRevisione"=3) THEN RAISE EXCEPTION 'Store-only official projection failed';END IF;
END $test$;
RESET ROLE;
DO $$ BEGIN IF EXISTS(SELECT 1 FROM nexus_pdv_pilot.pubblicazione_in_corso) THEN RAISE EXCEPTION 'Leaked publication context';END IF;END $$;
SELECT set_config('request.jwt.claim.sub','ec6fda9f-6be7-48de-bc56-17abacdc0b9b',true);
SELECT set_config('request.jwt.claims','{"sub":"ec6fda9f-6be7-48de-bc56-17abacdc0b9b","role":"authenticated"}',true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE denied boolean:=false;BEGIN
 BEGIN PERFORM public.nexus_portale_pdv('correggi','{"pdv":8,"giorno":"2027-07-11","nuovo_pdv":13,"revisione":3,"motivo":"ROLLBACK"}',gen_random_uuid());EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Non-admin relocation allowed';END IF;
END $$;
RESET ROLE;
SELECT 'PASS: combined/store-only relocation, unchanged actual times and amounts, both official tables, audit and idempotency, occupied/invalid targets, rollback and admin-only permissions' AS result;
ROLLBACK;
