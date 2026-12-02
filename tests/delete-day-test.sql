BEGIN;
SELECT set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
SELECT set_config('request.jwt.claims','{"sub":"c1471010-7afd-4f5f-98b1-04006d7943bc","role":"authenticated"}',true);
SET LOCAL ROLE authenticated;
DO $test$
DECLARE p jsonb;g jsonb;other jsonb;deleted jsonb;again jsonb;history jsonb;q jsonb;denied boolean;req uuid:=gen_random_uuid();
BEGIN
 p:='{"pdv":8,"giorno":"2027-08-10","revisione":0,"dati":{"colli":526,"allineamento":false,"note":"ROLLBACK TEST","righe":[{"persona":4,"intervalli":[{"inizio":"2027-08-10T20:30","fine":"2027-08-11T00:45"}]}]}}';
 g:=public.nexus_portale_pdv('conferma',p,gen_random_uuid());
 other:=public.nexus_portale_pdv('conferma','{"pdv":13,"giorno":"2027-08-10","revisione":0,"dati":{"colli":10,"allineamento":false,"note":"ROLLBACK untouched","righe":[]}}',gen_random_uuid());
 p:=jsonb_build_object('pdv',8,'giorno','2027-08-10','giornata_id',g->'id','revisione',1,'motivo','ROLLBACK giornata errata','conferma_eliminazione',true);
 -- Required identity, revision, reason and explicit consent; each rejected request is atomic.
 FOR q IN SELECT value FROM jsonb_array_elements(jsonb_build_array(p-'giornata_id',jsonb_set(p,'{revisione}','0'),jsonb_set(p,'{giornata_id}',to_jsonb(gen_random_uuid())),p-'motivo',p-'conferma_eliminazione')) LOOP
  denied:=false;BEGIN PERFORM public.nexus_portale_pdv('elimina',q,gen_random_uuid());EXCEPTION WHEN serialization_failure OR invalid_parameter_value THEN denied:=true;END;
  IF NOT denied THEN RAISE EXCEPTION 'Invalid delete was accepted';END IF;
 END LOOP;
 IF public.nexus_portale_pdv('giornata','{"pdv":8,"giorno":"2027-08-10"}',null)->'giornata'<>g THEN RAISE EXCEPTION 'Rejected delete changed original';END IF;
 -- Database authorization cannot be bypassed by calling the RPC as area manager.
 PERFORM set_config('request.jwt.claim.sub','ec6fda9f-6be7-48de-bc56-17abacdc0b9b',true);
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('elimina',p,gen_random_uuid());EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Area manager deletion accepted';END IF;
 PERFORM set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
 deleted:=public.nexus_portale_pdv('elimina',p,req);
 IF deleted->>'eliminata'<>'true' OR deleted->'id'<>g->'id' THEN RAISE EXCEPTION 'Invalid delete response';END IF;
 IF public.nexus_portale_pdv('giornata','{"pdv":8,"giorno":"2027-08-10"}',null)->'giornata'<>'null'::jsonb THEN RAISE EXCEPTION 'Day remains';END IF;
 IF EXISTS(SELECT 1 FROM public."PresenzeRete" WHERE "NexusGiornata"=(g->>'id')::uuid) OR EXISTS(SELECT 1 FROM public."ColliRete" WHERE "NexusGiornata"=(g->>'id')::uuid) THEN RAISE EXCEPTION 'Official rows remain';END IF;
 IF public.nexus_portale_pdv('archivio','{"pdv":8,"dal":"2027-08-10","al":"2027-08-10"}',null)<>'[]'::jsonb THEN RAISE EXCEPTION 'Deleted day in archive';END IF;
 history:=public.nexus_portale_pdv('audit','{"pdv":8,"giorno":"2027-08-10"}',null);
 IF jsonb_array_length(history)<>2 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(history) x WHERE x->>'operazione'='elimina' AND x->'prima'=g AND x->>'motivo'='ROLLBACK giornata errata' AND x->>'email'='carlo.sartori@nexus-srl.it') THEN RAISE EXCEPTION 'Audit lost';END IF;
 IF public.nexus_portale_pdv('giornata','{"pdv":13,"giorno":"2027-08-10"}',null)->'giornata'<>other THEN RAISE EXCEPTION 'Other store changed';END IF;
 -- Recreate same day and same interval, proving interval occupancy was removed.
 again:=public.nexus_portale_pdv('conferma',jsonb_build_object('pdv',8,'giorno','2027-08-10','revisione',0,'dati',g->'dati'),gen_random_uuid());
 IF again->'id'=g->'id' THEN RAISE EXCEPTION 'Recreated identity reused';END IF;
 IF public.nexus_portale_pdv('elimina',p,req)<>deleted THEN RAISE EXCEPTION 'Delete retry is not idempotent';END IF;
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('elimina',p,gen_random_uuid());EXCEPTION WHEN serialization_failure THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Stale request deleted replacement';END IF;
 -- A reopened day still has an official projection: remove both draft and published data.
 again:=public.nexus_portale_pdv('sblocca',jsonb_build_object('pdv',8,'giorno','2027-08-10','revisione',1,'motivo','ROLLBACK reopen'),gen_random_uuid());
 PERFORM public.nexus_portale_pdv('elimina',jsonb_build_object('pdv',8,'giorno','2027-08-10','giornata_id',again->'id','revisione',2,'motivo','ROLLBACK reopened delete','conferma_eliminazione',true),gen_random_uuid());
 IF EXISTS(SELECT 1 FROM public."PresenzeRete" WHERE "NexusGiornata"=(again->>'id')::uuid) OR EXISTS(SELECT 1 FROM public."ColliRete" WHERE "NexusGiornata"=(again->>'id')::uuid) THEN RAISE EXCEPTION 'Reopened projection remains';END IF;
END $test$;
RESET ROLE;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM nexus_pdv_pilot.pubblicazione_in_corso) THEN RAISE EXCEPTION 'Leaked publication context';END IF;
 IF EXISTS(SELECT 1 FROM nexus_pdv_pilot.intervalli i WHERE NOT EXISTS(SELECT 1 FROM nexus_pdv_pilot.giornate g WHERE g.id=i.giornata)) THEN RAISE EXCEPTION 'Orphan interval';END IF;
END $$;
SELECT 'PASS: admin-only deletion, required confirmation/reason/identity/revision, official cleanup, preserved audit, unchanged neighbor, idempotency, recreated-day safety, reopened-day deletion, no context leak' AS result;
ROLLBACK;
