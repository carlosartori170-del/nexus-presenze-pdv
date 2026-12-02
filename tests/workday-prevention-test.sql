BEGIN;
SELECT set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
SELECT set_config('request.jwt.claims','{"sub":"c1471010-7afd-4f5f-98b1-04006d7943bc","role":"authenticated"}',true);
SET LOCAL ROLE authenticated;
DO $test$
DECLARE p jsonb;g jsonb;denied boolean;history jsonb;
BEGIN
 p:='{"pdv":8,"giorno":"2027-09-11","revisione":0,"dati":{"colli":100,"allineamento":false,"note":"ROLLBACK","righe":[{"persona":4,"intervalli":[{"inizio":"2027-09-10T20:30","fine":"2027-09-11T00:45"}]}]}}';
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('conferma',p,gen_random_uuid());EXCEPTION WHEN invalid_parameter_value THEN
  IF SQLERRM NOT LIKE 'Gli ingressi sono del%' THEN RAISE;END IF;denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Incorrect workday accepted';END IF;
 IF public.nexus_portale_pdv('giornata','{"pdv":8,"giorno":"2027-09-11"}',null)->'giornata'<>'null'::jsonb THEN RAISE EXCEPTION 'Rejected write created a day';END IF;
 IF EXISTS(SELECT 1 FROM public."ColliRete" WHERE "ID_PDV"=8 AND "Data"='2027-09-11') THEN RAISE EXCEPTION 'Rejected write published production';END IF;
 -- Supervisors and older clients are subject to the same guard.
 PERFORM set_config('request.jwt.claim.sub','84343048-1ce7-49bd-a17d-498f6835bd6f',true);
 denied:=false;BEGIN PERFORM public.nexus_portale_pdv('conferma',jsonb_set(p,'{pdv}','12'),gen_random_uuid());EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Supervisor bypassed workday validation';END IF;
 PERFORM set_config('request.jwt.claim.sub','c1471010-7afd-4f5f-98b1-04006d7943bc',true);
 -- Same cross-midnight times accepted on the correct workday.
 p:=jsonb_set(p,'{giorno}','"2027-09-10"');
 g:=public.nexus_portale_pdv('conferma',p,gen_random_uuid());
 IF NOT EXISTS(SELECT 1 FROM public."PresenzeRete" WHERE "NexusGiornata"=(g->>'id')::uuid AND "Data"='2027-09-10' AND "DataInizio1"='2027-09-10' AND "DataFine1"='2027-09-11' AND "OreTotali"=4.25) THEN RAISE EXCEPTION 'Valid cross-midnight interval changed';END IF;
 denied:=false;BEGIN
  PERFORM public.nexus_portale_pdv('correggi',p||jsonb_build_object('giornata_id',g->'id','revisione',1,'nuovo_giorno','2027-09-11','motivo','ROLLBACK invalid relabel'),gen_random_uuid());
 EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied OR public.nexus_portale_pdv('giornata','{"pdv":8,"giorno":"2027-09-10"}',null)->'giornata'<>g THEN RAISE EXCEPTION 'Invalid correction changed original';END IF;
 history:=public.nexus_portale_pdv('audit','{"pdv":8,"giorno":"2027-09-10"}',null);
 IF jsonb_array_length(history)<>1 THEN RAISE EXCEPTION 'Rejected correction wrote audit';END IF;
END $test$;
RESET ROLE;
SELECT 'PASS: wrong-day confirmation and correction rejected, area manager/old-client guard, valid overnight work unchanged, rejected requests atomic' AS result;
ROLLBACK;
