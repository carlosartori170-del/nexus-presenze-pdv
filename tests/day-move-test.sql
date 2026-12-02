BEGIN;
SELECT set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
SELECT set_config('request.jwt.claims','{"sub":"c1471010-7afd-4f5f-98b1-04006d7943bc","role":"authenticated"}',true);
SET LOCAL ROLE authenticated;
DO $test$
DECLARE g jsonb; moved jsonb; p jsonb; q jsonb; same jsonb; id uuid; req uuid:=gen_random_uuid(); denied boolean; audit_rows jsonb;
BEGIN
 p:='{"pdv":8,"giorno":"2027-06-11","revisione":0,"dati":{"colli":650,"allineamento":true,"note":"ROLLBACK TEST","righe":[{"persona":4,"intervalli":[{"inizio":"2027-06-11T22:00","fine":"2027-06-12T02:00"},{"inizio":"2027-06-12T02:30","fine":"2027-06-12T05:00"}]}]}}';
 g:=public.nexus_portale_pdv('conferma',p,gen_random_uuid()); id:=(g->>'id')::uuid;
 p:=jsonb_set(p,'{revisione}','1')||jsonb_build_object('giornata_id',id,'nuovo_giorno','2027-06-10','motivo','Data originaria sbagliata - ROLLBACK');
 p:=jsonb_set(p,'{dati,righe,0,intervalli}','[{"inizio":"2027-06-10T22:00","fine":"2027-06-11T02:00"},{"inizio":"2027-06-11T02:30","fine":"2027-06-11T05:00"}]');
 moved:=public.nexus_portale_pdv('correggi',p,req);
 same:=public.nexus_portale_pdv('correggi',p,req);
 IF same<>moved OR moved->>'id'<>g->>'id' OR moved->>'giorno'<>'2027-06-10' OR (moved->>'revisione')::int<>2 OR moved->>'stato'<>'confermata' THEN RAISE EXCEPTION 'Move identity/revision/idempotency failed';END IF;
 IF (public.nexus_portale_pdv('giornata','{"pdv":8,"giorno":"2027-06-11"}',null)->'giornata')<>'null'::jsonb THEN RAISE EXCEPTION 'Source day still exists';END IF;
 IF jsonb_array_length(public.nexus_portale_pdv('archivio','{"pdv":8,"dal":"2027-06-10","al":"2027-06-11"}',null))<>1 THEN RAISE EXCEPTION 'Archive duplicates';END IF;
 IF (SELECT count(*) FROM public."PresenzeRete" WHERE "NexusGiornata"=id)<>1 OR NOT EXISTS(SELECT 1 FROM public."PresenzeRete" WHERE "NexusGiornata"=id AND "Data"='2027-06-10' AND "DataInizio1"='2027-06-10' AND "DataFine2"='2027-06-11' AND "OreTotali"=6.5 AND "NexusRevisione"=2) THEN RAISE EXCEPTION 'Presence projection failed';END IF;
 IF (SELECT count(*) FROM public."ColliRete" WHERE "NexusGiornata"=id)<>1 OR NOT EXISTS(SELECT 1 FROM public."ColliRete" WHERE "NexusGiornata"=id AND "Data"='2027-06-10' AND "Colli"=650 AND "OreLavorate"=6.5 AND "NexusRevisione"=2) THEN RAISE EXCEPTION 'Production projection failed';END IF;
 IF EXISTS(SELECT 1 FROM public."PresenzeRete" WHERE "NexusGiornata"=id AND "Data"='2027-06-11') OR EXISTS(SELECT 1 FROM public."ColliRete" WHERE "NexusGiornata"=id AND "Data"='2027-06-11') THEN RAISE EXCEPTION 'Old official rows remain';END IF;
 audit_rows:=public.nexus_portale_pdv('audit','{"pdv":8,"giorno":"2027-06-10"}',null);
 IF jsonb_array_length(audit_rows)<>2 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(audit_rows) a WHERE a->>'operazione'='correggi' AND a#>>'{prima,giorno}'='2027-06-11' AND a#>>'{dopo,giorno}'='2027-06-10') THEN RAISE EXCEPTION 'Audit failed';END IF;
 -- Occupied target, invalid period, stale identity and stale revision must all fail atomically.
 PERFORM public.nexus_portale_pdv('conferma','{"pdv":8,"giorno":"2027-06-12","revisione":0,"dati":{"colli":0,"allineamento":false,"note":"ROLLBACK occupied","righe":[]}}',gen_random_uuid());
 p:=jsonb_set(jsonb_set(p,'{giorno}','"2027-06-10"'),'{revisione}','2');
 q:=jsonb_set(p,'{nuovo_giorno}','"2027-06-12"');
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('correggi',q,gen_random_uuid());EXCEPTION WHEN unique_violation THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Occupied day was overwritten';END IF;
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('correggi',jsonb_set(p,'{nuovo_giorno}','"2026-11-30"'),gen_random_uuid());EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Pre-cutover move allowed';END IF;
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('correggi',jsonb_set(p,'{giornata_id}',to_jsonb(gen_random_uuid())),gen_random_uuid());EXCEPTION WHEN serialization_failure THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Wrong day identity allowed';END IF;
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('correggi',jsonb_set(p,'{revisione}','1'),gen_random_uuid());EXCEPTION WHEN serialization_failure THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Stale revision allowed';END IF;
 -- Another store already uses these hours: the move must restore all source rows on failure.
 q:=jsonb_set(jsonb_set(p,'{pdv}','7'),'{giorno}','"2027-06-14"')-'nuovo_giorno'-'giornata_id'-'motivo';
 q:=jsonb_set(q,'{revisione}','0');
 q:=jsonb_set(q,'{dati,righe,0,intervalli}','[{"inizio":"2027-06-14T22:00","fine":"2027-06-15T02:00"},{"inizio":"2027-06-15T02:30","fine":"2027-06-15T05:00"}]');
 PERFORM public.nexus_portale_pdv('conferma',q,gen_random_uuid());
 q:=jsonb_set(jsonb_set(p,'{nuovo_giorno}','"2027-06-14"'),'{dati}',q->'dati');
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('correggi',q,gen_random_uuid());EXCEPTION WHEN raise_exception THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Overlap move allowed';END IF;
 IF public.nexus_portale_pdv('giornata','{"pdv":8,"giorno":"2027-06-10"}',null)->'giornata'<>moved THEN RAISE EXCEPTION 'Failed move changed source';END IF;
 IF NOT EXISTS(SELECT 1 FROM public."PresenzeRete" WHERE "NexusGiornata"=id AND "Data"='2027-06-10' AND "NexusRevisione"=2) THEN RAISE EXCEPTION 'Failure damaged projection';END IF;
 -- Ordinary corrections (same date) still work.
 p:=jsonb_set(p,'{dati,colli}','700');
 moved:=public.nexus_portale_pdv('correggi',p,gen_random_uuid());
 IF NOT EXISTS(SELECT 1 FROM public."ColliRete" WHERE "NexusGiornata"=id AND "Data"='2027-06-10' AND "Colli"=700 AND "NexusRevisione"=3) THEN RAISE EXCEPTION 'Same-date correction failed';END IF;
 denied:=false;BEGIN UPDATE public."PresenzeRete" SET "Data"='2027-06-09' WHERE "NexusGiornata"=id;EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Direct legacy update allowed';END IF;
END $test$;
RESET ROLE;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM nexus_pdv_pilot.pubblicazione_in_corso) THEN RAISE EXCEPTION 'Publication context leaked';END IF;
 IF NOT EXISTS(SELECT 1 FROM nexus_pdv_pilot.intervalli i JOIN nexus_pdv_pilot.giornate g ON g.id=i.giornata WHERE g.pdv=8 AND g.giorno='2027-06-10' AND i.inizio='2027-06-10 22:00 Europe/Rome'::timestamptz) THEN RAISE EXCEPTION 'Internal intervals did not move';END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','ec6fda9f-6be7-48de-bc56-17abacdc0b9b',true);
SELECT set_config('request.jwt.claims','{"sub":"ec6fda9f-6be7-48de-bc56-17abacdc0b9b","role":"authenticated"}',true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE denied boolean:=false; BEGIN
 BEGIN PERFORM public.nexus_portale_pdv('correggi','{"pdv":8,"giorno":"2027-06-10","nuovo_giorno":"2027-06-09","revisione":3,"motivo":"ROLLBACK"}',gen_random_uuid());EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Non-admin date move allowed';END IF;
END $$;
RESET ROLE;
SELECT 'PASS: whole-day move, dates and hours, atomic official publication, audit, idempotency, conflicts, overlap rollback, stale edits, same-day corrections, administrator-only permissions and legacy protection' AS result;
ROLLBACK;
