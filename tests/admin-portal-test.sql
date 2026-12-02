BEGIN;
SELECT set_config('request.jwt.claim.sub','ec6fda9f-6be7-48de-bc56-17abacdc0b9b',true);
SELECT set_config('request.jwt.claims','{"sub":"ec6fda9f-6be7-48de-bc56-17abacdc0b9b","role":"authenticated"}',true);
SET LOCAL ROLE authenticated;
DO $test$
DECLARE g jsonb;p jsonb;info jsonb;denied boolean;
BEGIN
 info:=public.nexus_portale_pdv('avvio');
 IF info->>'ruolo'<>'admin' OR jsonb_array_length(info->'negozi')<>16 THEN RAISE EXCEPTION 'Missing portal admin scope';END IF;
 PERFORM public.nexus_portale_pdv('gestione');
 PERFORM public.nexus_portale_pdv('squadre_elenco','{"pdv":8}');
 g:=public.nexus_portale_pdv('conferma','{"pdv":8,"giorno":"2027-10-10","revisione":0,"dati":{"righe":[],"colli":0,"allineamento":false,"note":"ROLLBACK"}}',gen_random_uuid());
 p:=jsonb_build_object('pdv',8,'giorno','2027-10-10','giornata_id',g->'id','revisione',1,'nuovo_pdv',13,'nuovo_giorno','2027-10-11','dati',g->'dati','motivo','ROLLBACK admin locale');
 g:=public.nexus_portale_pdv('correggi',p,gen_random_uuid());
 IF g->>'pdv'<>'13' OR g->>'giorno'<>'2027-10-11' THEN RAISE EXCEPTION 'Correction failed';END IF;
 g:=public.nexus_portale_pdv('sblocca',jsonb_build_object('pdv',13,'giorno','2027-10-11','revisione',2,'motivo','ROLLBACK'),gen_random_uuid());
 IF g->>'stato'<>'bozza' THEN RAISE EXCEPTION 'Unlock failed';END IF;
 PERFORM public.nexus_portale_pdv('elimina',jsonb_build_object('pdv',13,'giorno','2027-10-11','giornata_id',g->'id','revisione',3,'motivo','ROLLBACK','conferma_eliminazione',true),gen_random_uuid());
 denied:=false;BEGIN UPDATE nexus_pdv_pilot.amministratori_portale SET attivo=false WHERE user_id=auth.uid();EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Client can edit role table';END IF;
END $test$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT "Ruolo" FROM public."NexusProfili" WHERE "UserID"='ec6fda9f-6be7-48de-bc56-17abacdc0b9b')<>'rete_gestore' THEN RAISE EXCEPTION 'Shared role changed';END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','84343048-1ce7-49bd-a17d-498f6835bd6f',true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE denied boolean;BEGIN
 IF public.nexus_portale_pdv('avvio')->>'ruolo'<>'caposquadra' THEN RAISE EXCEPTION 'Caposquadra elevated';END IF;
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('gestione');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Non-admin can manage accounts';END IF;
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('correggi','{"pdv":12,"giorno":"2027-10-10"}',gen_random_uuid());EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Non-admin can correct';END IF;
END $$;
RESET ROLE;
SELECT 'PASS: Filippo portal admin, all stores, correction/move/unlock/delete/account gate; shared role unchanged; role table private; ordinary supervisor denied' AS result;
ROLLBACK;
