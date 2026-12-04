-- Economy is a non-additive allocation of existing worked hours, per store/workday.
ALTER TABLE public."ColliRete" ADD COLUMN IF NOT EXISTS "OreEconomia" numeric NOT NULL DEFAULT 0;
ALTER TABLE public."ColliRete" ADD CONSTRAINT colli_rete_ore_economia_valide CHECK ("OreEconomia">=0 AND "OreEconomia"<>'NaN'::numeric AND "OreEconomia"<>'Infinity'::numeric);
COMMENT ON COLUMN public."ColliRete"."OreEconomia" IS 'Ore della squadra attribuite a economia: sottratte alle ore nette produttive, non aggiunte alle presenze. Fonte: conferma del portale PDV.';
CREATE OR REPLACE FUNCTION nexus_pdv_pilot.run(p_op text, p_data jsonb, p_request uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_variable
declare
 uid uuid:=auth.uid(); mail text; amministratore boolean:=false; gestore boolean:=false; profilo nexus_pdv_pilot.accessi%rowtype;
 pdv integer; giorno date; nuovo_giorno date; nuovo_pdv integer; gid uuid; g nexus_pdv_pilot.giornate%rowtype; prima jsonb; dati jsonb;
 risposta jsonb; richiesta jsonb; precedente nexus_pdv_pilot.richieste%rowtype;
 r jsonb; seg jsonb; righe jsonb:='[]'; normalizzati jsonb; inter jsonb;
 persone integer[]:='{}'; persona integer; nome text; a timestamp; b timestamp; az timestamptz; bz timestamptz;
 minuti numeric:=0; totale numeric:=0; completo boolean:=true; n integer:=0; colli integer; allin boolean;
 modifica boolean; confermare boolean; motivo text; x record; payload jsonb;
 puo_economia boolean:=false; economia numeric:=0; economia_precedente numeric:=0; ore_allin numeric:=0;
begin
 if uid is null then raise exception 'Accesso richiesto' using errcode='42501';end if;
 select lower(u.email) into mail from auth.users u where u.id=uid and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now());
 if mail is null then raise exception 'Conferma la tua email prima di accedere' using errcode='42501';end if;
 select exists(select 1 from public."NexusProfili" p where p."UserID"=uid and p."Attivo" and (p."Ruolo"='admin' or exists(select 1 from nexus_pdv_pilot.amministratori_portale ap where ap.user_id=uid and ap.attivo))) into amministratore;
 puo_economia:=amministratore and mail in ('carlo.sartori@nexus-srl.it','filippo.palermo@nexus-srl.it');
 select exists(select 1 from nexus_pdv_pilot.gestori_squadre z join public."NexusProfili" p on p."UserID"=z.user_id and p."Attivo" where z.user_id=uid and z.attivo) into gestore;
 if not amministratore and not gestore then
   select * into profilo from nexus_pdv_pilot.accessi where email=mail and attivo and (user_id=uid or user_id is null);
   if not found then raise exception 'Profilo non abilitato al portale' using errcode='42501';end if;
   update nexus_pdv_pilot.accessi set user_id=uid where email=mail and user_id is null;
 end if;
 p_data:=coalesce(p_data,'{}'::jsonb);
 if pg_column_size(p_data)>200000 then raise exception 'Richiesta troppo grande';end if;
 if p_op in ('gestione','profilo_aggiungi','profilo_elimina','negozio_aggiungi','negozio_elimina','accesso_salva','assegnazione_salva') then return nexus_pdv_pilot.accessi_run(p_op,p_data,p_request);end if;
 if p_op in ('squadre_elenco','squadra_salva','squadre_audit','squadra_aggiungi','squadra_elimina') then return nexus_pdv_pilot.squadre_run(p_op,p_data,p_request);end if;
 if p_op='persone' then
   if not amministratore and not gestore and not exists(select 1 from nexus_pdv_pilot.assegnazioni z where z.email=mail and z.attivo) then raise exception 'Nessun negozio autorizzato' using errcode='42501';end if;
   return(select coalesce(jsonb_agg(jsonb_build_object(
     'id',p."ID_DipendenteEsterno",'nome',p."NomeOperatore",'attivo',
     coalesce(case when d."ID_Dipendente" is not null then coalesce(am.attivo_override,d."Attivo")
       else coalesce(ar.attivo_override,p."Attivo") end,false)) order by p."NomeOperatore"),'[]')
     from public."PersoneRete" p
     left join public."AmministrativoCollegamentiPersonale" c on c.persona_rete_id=p."ID_DipendenteEsterno"
     left join public."Dipendenti" d on d."ID_Dipendente"=c.dipendente_id
     left join public."AmministrativoDatiPersonale" am on am.persona_key='m:'||d."ID_Dipendente"::text
     left join public."AmministrativoDatiPersonale" ar on ar.persona_key='r:'||p."ID_DipendenteEsterno"::text);
 end if;
 modifica:=p_op in ('salva','conferma','sblocca','correggi','elimina','squadra_salva','accesso_salva','assegnazione_salva');
 if modifica then
   if p_request is null then raise exception 'Identificativo richiesta mancante';end if;
   -- Serializes pilot mutations: prevents both cross-store overlap races and duplicate requests.
   perform pg_advisory_xact_lock(874163290);
   richiesta:=jsonb_build_object('op',p_op,'data',p_data);
   if not amministratore then
     if p_op not in ('salva','conferma') or not exists(select 1 from nexus_pdv_pilot.assegnazioni z where z.email=mail and z.pdv=(p_data->>'pdv')::integer and z.attivo) then
       raise exception 'Operazione o periodo non autorizzato' using errcode='42501';
     end if;
   end if;
   select q.* into precedente from nexus_pdv_pilot.richieste q where q.autore=uid and q.richiesta=p_request;
   if found then
     if precedente.payload<>richiesta then raise exception 'Identificativo richiesta già usato con altri dati';end if;
     return precedente.risposta;
   end if;
 end if;

 if p_op='avvio' then
   return jsonb_build_object('email',mail,'ruolo',case when amministratore then 'admin' when gestore then 'capo_area' else 'caposquadra' end,'modalita','operativa','decorrenza','2026-12-01','puo_gestire_economia',puo_economia,
    'negozi_squadre',(select coalesce(jsonb_agg(jsonb_build_object('id',c."ID_PDV",'nome',c."PuntoVendita",'ore_allineamento',coalesce(c."OreAllineamento",0)) order by c."PuntoVendita"),'[]') from public."ConfigPDV" c where amministratore or exists(select 1 from nexus_pdv_pilot.gestori_squadre z where z.user_id=uid and z.attivo and z.pdv=c."ID_PDV") or exists(select 1 from nexus_pdv_pilot.accessi ac join nexus_pdv_pilot.assegnazioni az on az.email=ac.email where ac.email=mail and ac.attivo and(ac.user_id=uid or ac.user_id is null) and az.attivo and az.pdv=c."ID_PDV")),
    'negozi',(select coalesce(jsonb_agg(jsonb_build_object('id',c."ID_PDV",'nome',c."PuntoVendita",'ore_allineamento',coalesce(c."OreAllineamento",0)) order by c."PuntoVendita"),'[]')
      from public."ConfigPDV" c where exists(select 1 from nexus_pdv_pilot.decorrenze d where d.pdv=c."ID_PDV") and (amministratore or exists(
       select 1 from nexus_pdv_pilot.assegnazioni z where z.email=mail and z.pdv=c."ID_PDV" and z.attivo and (z.al is null or z.al>=greatest(date '2026-12-01',(now() at time zone 'Europe/Rome')::date)) and (z.accesso_fino is null or z.accesso_fino>now())))));
 elsif p_op in ('gestione','esporta') then
   if not amministratore then raise exception 'Operazione riservata all’amministratore' using errcode='42501';end if;
   risposta:=jsonb_build_object('accessi',(select coalesce(jsonb_agg(to_jsonb(t)),'[]') from nexus_pdv_pilot.accessi t),
    'assegnazioni',(select coalesce(jsonb_agg(to_jsonb(t)),'[]') from nexus_pdv_pilot.assegnazioni t),
    'squadre',(select coalesce(jsonb_agg(to_jsonb(t)||jsonb_build_object('nome',p."NomeOperatore")),'[]') from nexus_pdv_pilot.squadre t join public."PersoneRete" p on p."ID_DipendenteEsterno"=t.persona));
   if p_op='esporta' then risposta:=risposta||jsonb_build_object('versione_formato',3,'amministratori_portale',(select coalesce(jsonb_agg(to_jsonb(t)),'[]') from nexus_pdv_pilot.amministratori_portale t),'gestori_squadre',(select coalesce(jsonb_agg(to_jsonb(t)),'[]') from nexus_pdv_pilot.gestori_squadre t),'squadre_revisioni',(select coalesce(jsonb_agg(to_jsonb(t)),'[]') from nexus_pdv_pilot.squadre_revisioni t),'modalita','operativa','decorrenza','2026-12-01','giornate',(select coalesce(jsonb_agg(to_jsonb(t)),'[]') from nexus_pdv_pilot.giornate t),'audit',(select coalesce(jsonb_agg(to_jsonb(t) order by id),'[]') from nexus_pdv_pilot.audit t));end if;
   return risposta;
 end if;

 pdv:=(p_data->>'pdv')::integer;giorno:=(p_data->>'giorno')::date;
 if p_op in ('accesso_salva','assegnazione_salva','squadra_salva') then
   if not amministratore then raise exception 'Operazione riservata all’amministratore' using errcode='42501';end if;
   motivo:=nullif(trim(p_data->>'motivo'),'');
   if motivo is null then raise exception 'Specifica il motivo';end if;
   if p_op='accesso_salva' then
     if coalesce((p_data->>'attivo')::boolean,false) then raise exception 'Attivazione dei nuovi profili sospesa: completare prima la verifica dei permessi condivisi';end if;
     persona:=(p_data->>'persona')::integer;
     select p->>'nome' into nome from jsonb_array_elements(nexus_pdv_pilot.run('persone','{}',null)) p where (p->>'id')::integer=persona and (p->>'attivo')::boolean;
     if nome is null then raise exception 'Seleziona una persona attiva dall’elenco del personale' using errcode='22023';end if;
     if coalesce(trim(p_data->>'email'),'') !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Email non valida' using errcode='22023';end if;
     select to_jsonb(t) into prima from nexus_pdv_pilot.accessi t where email=lower(trim(p_data->>'email'));
     if prima->>'persona' is not null and (prima->>'persona')::integer<>persona then raise exception 'Questa email è già collegata a un’altra persona' using errcode='22023';end if;
     if exists(select 1 from nexus_pdv_pilot.accessi t where t.persona=persona and t.email<>lower(trim(p_data->>'email'))) then raise exception 'Questa persona ha già un profilo con un’altra email' using errcode='22023';end if;
     insert into nexus_pdv_pilot.accessi(email,nome,persona,attivo) values(lower(trim(p_data->>'email')),nome,persona,false)
     on conflict(email) do update set nome=excluded.nome,persona=excluded.persona,attivo=false;
   else
     if pdv is distinct from 8 then raise exception 'Il pilota è limitato a Besnate';end if;
     if p_op='assegnazione_salva' then
       select to_jsonb(t) into prima from nexus_pdv_pilot.assegnazioni t where email=lower(trim(p_data->>'email')) and t.pdv=8 and dal=(p_data->>'dal')::date;
       insert into nexus_pdv_pilot.assegnazioni(email,pdv,dal,al,accesso_fino,attivo)
       values(lower(trim(p_data->>'email')),8,(p_data->>'dal')::date,nullif(p_data->>'al','')::date,nullif(p_data->>'accesso_fino','')::timestamptz,coalesce((p_data->>'attivo')::boolean,false))
       on conflict on constraint assegnazioni_email_pdv_dal_key do update set al=excluded.al,accesso_fino=excluded.accesso_fino,attivo=excluded.attivo;
     else
       persona:=(p_data->>'persona')::integer;
       select to_jsonb(t) into prima from nexus_pdv_pilot.squadre t where t.pdv=8 and t.persona=persona and dal=(p_data->>'dal')::date;
       insert into nexus_pdv_pilot.squadre(pdv,persona,dal,al,attivo) values(8,persona,(p_data->>'dal')::date,nullif(p_data->>'al','')::date,coalesce((p_data->>'attivo')::boolean,false))
       on conflict on constraint squadre_pdv_persona_dal_key do update set al=excluded.al,attivo=excluded.attivo;
     end if;
   end if;
   risposta:=jsonb_build_object('ok',true);
   insert into nexus_pdv_pilot.audit(autore,email,operazione,motivo,prima,dopo) values(uid,mail,p_op,motivo,prima,p_data);
 else
   if pdv is null or not exists(select 1 from nexus_pdv_pilot.decorrenze d where d.pdv=pdv) then raise exception 'Punto vendita non autorizzato' using errcode='42501';end if;
   if not amministratore and not exists(select 1 from nexus_pdv_pilot.assegnazioni z where z.email=mail and z.pdv=pdv and z.attivo) then
     raise exception 'Punto vendita o periodo non autorizzato' using errcode='42501';
   end if;
   if p_op='archivio' then
     return (select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'giorno',t.giorno,'stato',t.stato,'revisione',t.revisione,'colli',t.dati->'colli','minuti',t.dati->'minuti','allineamento',t.dati->'allineamento','ore_economia',coalesce((t.dati->>'ore_economia')::numeric,0),'completo',t.dati->'completo','ore_allineamento',coalesce((select c."OreAllineamento" from public."ConfigPDV" c where c."ID_PDV"=t.pdv),0),'aggiornato_il',t.aggiornato_il) order by t.giorno desc),'[]') from nexus_pdv_pilot.giornate t where t.pdv=pdv and t.modalita='operativa' and t.giorno>=(p_data->>'dal')::date and t.giorno<=(p_data->>'al')::date and (amministratore or exists(select 1 from nexus_pdv_pilot.assegnazioni z where z.email=mail and z.pdv=t.pdv and z.attivo and t.giorno>=z.dal and (z.al is null or t.giorno<=z.al) and (z.accesso_fino is null or z.accesso_fino>now()))));
   end if;
   if giorno is null or giorno<date '2026-12-01' or giorno>date '2027-12-31' then raise exception 'Il nuovo portale gestisce le giornate dal 1 dicembre 2026. Lo storico precedente è consultabile nel gestionale.';end if;
   if not amministratore and not exists(select 1 from nexus_pdv_pilot.assegnazioni z where z.email=mail and z.pdv=pdv and z.attivo and giorno>=z.dal and (z.al is null or giorno<=z.al) and (z.accesso_fino is null or z.accesso_fino>now())) then raise exception 'Periodo non autorizzato' using errcode='42501';end if;
   select * into g from nexus_pdv_pilot.giornate t where t.pdv=pdv and t.giorno=giorno;
   gid:=g.id;prima:=case when gid is null then null else to_jsonb(g) end;
   if modifica and nullif(p_data->>'giornata_id','') is not null and (p_data->>'giornata_id')::uuid is distinct from gid then
     raise exception 'La giornata è stata spostata o modificata. Ricarica senza sovrascrivere.' using errcode='40001';
   end if;
   if (p_data ? 'nuovo_giorno' or p_data ? 'nuovo_pdv') and p_op<>'correggi' then
     raise exception 'Solo la correzione amministrativa può cambiare negozio e giornata lavorativa' using errcode='42501';
   end if;
   if p_op='giornata' then
     return jsonb_build_object('giornata',prima,'squadra',(select coalesce(jsonb_agg(jsonb_build_object('id',p."ID_DipendenteEsterno",'nome',p."NomeOperatore") order by p."NomeOperatore"),'[]') from public."PersoneRete" p where exists(select 1 from nexus_pdv_pilot.squadre s where s.pdv=pdv and s.persona=p."ID_DipendenteEsterno" and s.attivo and giorno>=s.dal and(s.al is null or giorno<=s.al))));
   elsif p_op in ('audit','confronto') then
     if not amministratore then raise exception 'Operazione riservata all’amministratore' using errcode='42501';end if;
     if p_op='audit' then return(select coalesce(jsonb_agg(to_jsonb(t) order by id desc),'[]') from nexus_pdv_pilot.audit t where t.giornata=gid or (gid is null and (t.prima->>'pdv'=pdv::text and t.prima->>'giorno'=giorno::text or t.dopo->>'pdv'=pdv::text and t.dopo->>'giorno'=giorno::text)) or (t.operazione='elimina' and t.prima->>'pdv'=pdv::text and t.prima->>'giorno'=giorno::text));end if;
     return jsonb_build_object('test',g.conferma,'presenze',(select coalesce(jsonb_agg(jsonb_build_object('persona',p."ID_DipendenteEsterno",'nome',p."NomeOperatore",'ore',p."OreTotali",'inizio1',p."OraInizio1",'fine1',p."OraFine1",'inizio2',p."OraInizio2",'fine2',p."OraFine2")),'[]') from public."PresenzeRete" p where p."ID_PDV"=pdv and p."Data"=giorno),'produzione',(select coalesce(jsonb_agg(jsonb_build_object('colli',c."Colli",'allineamento',c."Allineamento",'ore_economia',c."OreEconomia")),'[]') from public."ColliRete" c where c."ID_PDV"=pdv and c."Data"=giorno),'ore_allineamento',(select "OreAllineamento" from public."ConfigPDV" where "ID_PDV"=pdv));
   elsif p_op='elimina' then
     if not amministratore then raise exception 'Solo l’amministratore può eliminare una giornata' using errcode='42501';end if;
     if gid is null then raise exception 'Giornata già eliminata o spostata. Ricarica.' using errcode='40001';end if;
     if nullif(p_data->>'giornata_id','') is null or (p_data->>'giornata_id')::uuid is distinct from gid
       or (p_data->>'revisione')::integer is distinct from g.revisione then
       raise exception 'Giornata modificata da un altro utente. Ricarica prima di eliminarla.' using errcode='40001';
     end if;
     if g.modalita<>'operativa' then raise exception 'Eliminazione consentita solo per giornate del portale operativo' using errcode='42501';end if;
     motivo:=nullif(trim(p_data->>'motivo'),'');
     if motivo is null or length(motivo)>1000 then raise exception 'Specifica un motivo di eliminazione entro 1000 caratteri' using errcode='22023';end if;
     if (p_data->>'conferma_eliminazione')::boolean is distinct from true then
       raise exception 'Conferma esplicitamente l’eliminazione della giornata e dei dati nel gestionale' using errcode='22023';
     end if;
     -- The private publication context authorizes only this record's official rows.
     -- The global mutation lock and one transaction protect against stale edits and partial removal.
     insert into nexus_pdv_pilot.pubblicazione_in_corso values(txid_current(),uid,gid,pdv,giorno);
     delete from public."PresenzeRete" where "NexusGiornata"=gid;
     delete from public."ColliRete" where "NexusGiornata"=gid;
     delete from nexus_pdv_pilot.pubblicazione_in_corso where tx=txid_current();
     delete from nexus_pdv_pilot.intervalli where giornata=gid;
     delete from nexus_pdv_pilot.giornate where id=gid;
     risposta:=jsonb_build_object('id',gid,'pdv',pdv,'giorno',giorno,'eliminata',true,'revisione',g.revisione+1);
   elsif p_op='sblocca' then
     if not amministratore then raise exception 'Solo l’amministratore può sbloccare' using errcode='42501';end if;
     if gid is null or g.stato<>'confermata' then raise exception 'La giornata non è confermata';end if;
     if (p_data->>'revisione')::integer is distinct from g.revisione then raise exception 'Giornata modificata da un altro utente. Ricarica.' using errcode='40001';end if;
     motivo:=nullif(trim(p_data->>'motivo'),'');if motivo is null then raise exception 'Specifica il motivo dello sblocco';end if;
     update nexus_pdv_pilot.giornate set stato='bozza',revisione=revisione+1,aggiornato_il=clock_timestamp(),aggiornato_da=uid where id=gid returning to_jsonb(giornate) into risposta;
   elsif p_op in ('salva','conferma','correggi') then
     if (p_data->>'revisione')::integer is distinct from coalesce(g.revisione,0) then raise exception 'Giornata modificata da un altro utente. Ricarica senza sovrascrivere.' using errcode='40001';end if;
     if p_op='correggi' then
       if not amministratore or gid is null or g.stato<>'confermata' then raise exception 'Correzione riservata all’amministratore su giornate confermate' using errcode='42501';end if;
       motivo:=nullif(trim(p_data->>'motivo'),'');if motivo is null then raise exception 'Specifica il motivo della correzione';end if;
       nuovo_giorno:=coalesce(nullif(p_data->>'nuovo_giorno','')::date,giorno);
       nuovo_pdv:=coalesce(nullif(p_data->>'nuovo_pdv','')::integer,pdv);
       if not exists(select 1 from nexus_pdv_pilot.decorrenze d where d.pdv=nuovo_pdv) then
         raise exception 'Negozio di destinazione non abilitato al portale' using errcode='42501';
       end if;
       if nuovo_giorno<date '2026-12-01' or nuovo_giorno>date '2027-12-31' or not exists(select 1 from nexus_pdv_pilot.decorrenze d where d.pdv=nuovo_pdv and nuovo_giorno>=d.dal) then
         raise exception 'Nuova giornata fuori dal periodo operativo del portale' using errcode='22023';
       end if;
       if (nuovo_giorno<>giorno or nuovo_pdv<>pdv) and exists(select 1 from nexus_pdv_pilot.giornate t where t.pdv=nuovo_pdv and t.giorno=nuovo_giorno and t.id<>gid) then
         raise exception 'Esiste già una giornata per questo negozio nella data scelta. Nessun dato è stato spostato o sovrascritto.' using errcode='23505';
       end if;
       giorno:=nuovo_giorno;pdv:=nuovo_pdv;
     elsif g.stato='confermata' then raise exception 'Giornata confermata: modifica non consentita' using errcode='42501';end if;
     dati:=p_data->'dati';confermare:=p_op in ('conferma','correggi');
     if dati is null or jsonb_typeof(dati)<>'object' or jsonb_typeof(dati->'righe') is distinct from 'array' then raise exception 'Foglio non valido';end if;
     if jsonb_array_length(dati->'righe')>100 then raise exception 'Troppe persone';end if;
     -- Omission preserves existing values for old clients and reopened sheets.
     economia_precedente:=coalesce((g.dati->>'ore_economia')::numeric,0);
     economia:=economia_precedente;
     if dati ? 'ore_economia' then
       if jsonb_typeof(dati->'ore_economia') is distinct from 'number'
         or (dati->>'ore_economia') !~ '^[0-9]+([.][0-9]{1,2})?$' then
         raise exception 'Ore di economia non valide: inserisci un numero positivo o zero, con massimo due decimali' using errcode='22023';
       end if;
       economia:=(dati->>'ore_economia')::numeric;
       if not puo_economia and economia<>economia_precedente then
         raise exception 'Solo Carlo Sartori e Filippo Palermo possono modificare le ore di economia' using errcode='42501';
       end if;
     end if;

     -- A whole sheet whose first entries are all on the previous day cannot
     -- be confirmed against the following workday, including from old clients.
     if confermare and jsonb_array_length(dati->'righe')>0 and not exists(
       select 1 from jsonb_array_elements(dati->'righe') as entry(value)
       where coalesce(left(entry.value#>>'{intervalli,0,inizio}',10),'')<>(giorno-1)::text
     ) then
       raise exception 'Gli ingressi sono del %, ma la giornata lavorativa è il %. Se gli orari sono corretti, scegli la giornata del % senza spostare entrate e uscite.',
         to_char(giorno-1,'DD/MM/YYYY'),to_char(giorno,'DD/MM/YYYY'),to_char(giorno-1,'DD/MM/YYYY') using errcode='22023';
     end if;

     if (dati->>'colli') is not null then
       if (dati->>'colli') !~ '^[0-9]{1,7}$' then raise exception 'I colli devono essere un numero intero non negativo';end if;
       colli:=(dati->>'colli')::integer;
     end if;
     if dati->'allineamento' is not null and dati->'allineamento'<>'null'::jsonb and jsonb_typeof(dati->'allineamento')<>'boolean' then raise exception 'Allineamento non valido';end if;
     allin:=(dati->>'allineamento')::boolean;
     if length(coalesce(dati->>'note',''))>2000 then raise exception 'Note troppo lunghe';end if;
     if confermare and (colli is null or allin is null) then raise exception 'Compila colli e allineamento; zero e No sono valori validi';end if;
     if gid is null then
       insert into nexus_pdv_pilot.giornate(pdv,giorno,aggiornato_da,modalita) values(pdv,giorno,uid,'operativa') returning id into gid;
     end if;
     delete from nexus_pdv_pilot.intervalli where giornata=gid;
     for r in select value from jsonb_array_elements(dati->'righe') loop
       persona:=(r->>'persona')::integer;
       if persona is null or persona=any(persone) then raise exception 'Dipendente duplicato o mancante';end if;
       persone:=array_append(persone,persona);
       select p."NomeOperatore" into nome from public."PersoneRete" p where p."ID_DipendenteEsterno"=persona;
       if nome is null then raise exception 'Dipendente non presente nell’anagrafica della rete' using errcode='42501';end if;
       if jsonb_typeof(r->'intervalli') is distinct from 'array' or jsonb_array_length(r->'intervalli') not between 1 and 2 then raise exception 'Inserisci uno o due intervalli per persona';end if;
       normalizzati:='[]';minuti:=0;
       for seg in select value from jsonb_array_elements(r->'intervalli') loop
         a:=null;b:=null;
         if coalesce(seg->>'inizio','')<>'' then
           if(seg->>'inizio') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$' then raise exception 'Formato ingresso non valido';end if;
           a:=(seg->>'inizio')::timestamp;
           if mod(extract(minute from a)::integer,15)<>0 then raise exception 'Orari ammessi solo al quarto d’ora: minuti 00, 15, 30 o 45' using errcode='22023';end if;
         end if;
         if coalesce(seg->>'fine','')<>'' then
           if(seg->>'fine') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$' then raise exception 'Formato uscita non valido';end if;
           b:=(seg->>'fine')::timestamp;
           if mod(extract(minute from b)::integer,15)<>0 then raise exception 'Orari ammessi solo al quarto d’ora: minuti 00, 15, 30 o 45' using errcode='22023';end if;
         end if;
         if a is null or b is null then completo:=false;
         else
           if b<=a or b-a>interval '24 hours' then raise exception 'Controlla date e orari: uscita successiva all’ingresso, entro 24 ore';end if;
           if a::date<giorno-1 or b::date>giorno+2 then raise exception 'Date effettive troppo distanti dalla giornata lavorativa';end if;
           az:=a at time zone 'Europe/Rome';bz:=b at time zone 'Europe/Rome';
           if bz-az<>b-a or (az at time zone 'Europe/Rome')<>a or (bz at time zone 'Europe/Rome')<>b or
              ((az-interval '1 hour') at time zone 'Europe/Rome')=a or ((bz-interval '1 hour') at time zone 'Europe/Rome')=b then
             raise exception 'Intervallo nel cambio ora: verifica amministrativa necessaria nel pilota';end if;
           if exists(select 1 from nexus_pdv_pilot.intervalli i where i.persona=persona and i.inizio<bz and i.fine>az) then raise exception 'Intervallo sovrapposto per questa persona. Verifica gli orari o contatta l’amministratore.';end if;
           if exists(select 1 from public."PresenzeRete" pr cross join lateral nexus_pdv_pilot.intervalli_ufficiali(to_jsonb(pr)) v
             where pr."ID_DipendenteEsterno"=persona and pr."Data" between a::date-2 and b::date+1
             and pr."NexusGiornata" is null and v.inizio<bz and v.fine>az) then
             raise exception 'Intervallo sovrapposto con ore del metodo precedente. Verifica gli orari o contatta l’amministratore.';
           end if;
           insert into nexus_pdv_pilot.intervalli(giornata,persona,inizio,fine) values(gid,persona,az,bz);
           minuti:=minuti+extract(epoch from bz-az)/60;
         end if;
         normalizzati:=normalizzati||jsonb_build_array(jsonb_build_object('inizio',coalesce(seg->>'inizio',''),'fine',coalesce(seg->>'fine','')));
       end loop;
       totale:=totale+minuti;
       righe:=righe||jsonb_build_array(jsonb_build_object('persona',persona,'nome',nome,'intervalli',normalizzati,'minuti',minuti));
     end loop;
     if confermare and not completo then raise exception 'Completa tutti gli ingressi e le uscite';end if;
     if confermare and jsonb_array_length(righe)=0 and coalesce(trim(dati->>'note'),'')='' then raise exception 'Indica nelle note il motivo della giornata senza presenze';end if;
     select coalesce(c."OreAllineamento",0) into ore_allin from public."ConfigPDV" c where c."ID_PDV"=pdv;
     if economia>greatest(0,totale/60-case when allin then coalesce(ore_allin,0) else 0 end) then
       raise exception 'Le ore di economia non possono superare le ore della squadra disponibili dopo l’allineamento' using errcode='22023';
     end if;
     payload:=jsonb_build_object('colli',colli,'allineamento',allin,'ore_economia',economia,'note',coalesce(dati->>'note',''),'righe',righe,'minuti',totale,'completo',completo);
     update nexus_pdv_pilot.giornate set pdv=pdv,giorno=giorno,dati=payload,stato=case when confermare then 'confermata' else 'bozza' end,
       revisione=revisione+1,aggiornato_il=clock_timestamp(),aggiornato_da=uid,
       conferma=case when confermare then payload else conferma end,
       confermato_il=case when confermare then clock_timestamp() else confermato_il end,
       confermato_da=case when confermare then uid else confermato_da end
     where id=gid returning to_jsonb(giornate) into risposta;
   else raise exception 'Operazione non supportata';end if;
   if modifica then insert into nexus_pdv_pilot.audit(giornata,autore,email,operazione,motivo,prima,dopo) values(gid,uid,mail,p_op,motivo,prima,risposta);end if;
 end if;
 if modifica then insert into nexus_pdv_pilot.richieste(autore,richiesta,payload,risposta) values(uid,p_request,richiesta,risposta);end if;
 return risposta;
end $function$;

CREATE OR REPLACE FUNCTION nexus_pdv_pilot.pubblica_giornata()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE nome text;allin numeric;ore numeric;netto numeric;r jsonb;s1 jsonb;s2 jsonb;tipo text;
BEGIN
 IF NEW.modalita<>'operativa' OR NEW.stato<>'confermata' THEN RETURN NEW;END IF;
 IF auth.uid() IS NULL OR NEW.confermato_da IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'Conferma autenticata richiesta' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM nexus_pdv_pilot.decorrenze d WHERE d.pdv=NEW.pdv AND NEW.giorno>=d.dal) THEN RAISE EXCEPTION 'Giornata fuori decorrenza';END IF;
 SELECT c."PuntoVendita",c."OreAllineamento" INTO nome,allin FROM public."ConfigPDV" c WHERE c."ID_PDV"=NEW.pdv;
 -- Never overwrite imported history or data with a conflicting source.
 IF EXISTS(SELECT 1 FROM public."PresenzeRete" p WHERE p."Data"=NEW.giorno AND (p."ID_PDV"=NEW.pdv OR (NEW.pdv=17 AND p."ID_PDV"=78) OR lower(trim(p."PuntoVendita"))=lower(trim(nome))) AND p."NexusGiornata" IS DISTINCT FROM NEW.id)
 OR EXISTS(SELECT 1 FROM public."ColliRete" p WHERE p."Data"=NEW.giorno AND (p."ID_PDV"=NEW.pdv OR (NEW.pdv=17 AND p."ID_PDV"=78) OR lower(trim(p."PuntoVendita"))=lower(trim(nome))) AND p."NexusGiornata" IS DISTINCT FROM NEW.id) THEN RAISE EXCEPTION 'Dati già presenti da un’altra fonte: verifica amministrativa necessaria, nessun dato sovrascritto.';END IF;
 -- Authorize removal at the old date first; then publish at the new date.
 INSERT INTO nexus_pdv_pilot.pubblicazione_in_corso VALUES(txid_current(),auth.uid(),NEW.id,
  CASE WHEN TG_OP='UPDATE' THEN OLD.pdv ELSE NEW.pdv END,
  CASE WHEN TG_OP='UPDATE' THEN OLD.giorno ELSE NEW.giorno END);
 DELETE FROM public."PresenzeRete" WHERE "NexusGiornata"=NEW.id;
 DELETE FROM public."ColliRete" WHERE "NexusGiornata"=NEW.id;
 UPDATE nexus_pdv_pilot.pubblicazione_in_corso SET pdv=NEW.pdv,giorno=NEW.giorno WHERE tx=txid_current();
 tipo:=nexus_pdv_pilot.tipo_giornata(NEW.giorno);
 FOR r IN SELECT value FROM jsonb_array_elements(NEW.conferma->'righe') LOOP
  s1:=r->'intervalli'->0;s2:=r->'intervalli'->1;
  INSERT INTO public."PresenzeRete"("ID_Presenza","Data","ID_DipendenteEsterno","NomeOperatore","ID_PDV","PuntoVendita","Giornata","OrePrimoTurno","OreSecondoTurno","OreTotali","OraInizio1","OraFine1","OraInizio2","OraFine2","DataInizio1","DataFine1","DataInizio2","DataFine2","NexusGiornata","NexusRevisione")
  VALUES('nexus:'||NEW.id||':'||(r->>'persona'),NEW.giorno,(r->>'persona')::integer,r->>'nome',NEW.pdv,nome,tipo,
   extract(epoch FROM (s1->>'fine')::timestamp-(s1->>'inizio')::timestamp)/3600,
   extract(epoch FROM (s2->>'fine')::timestamp-(s2->>'inizio')::timestamp)/3600,(r->>'minuti')::numeric/60,
   to_char((s1->>'inizio')::timestamp,'HH24:MI:SS'),to_char((s1->>'fine')::timestamp,'HH24:MI:SS'),to_char((s2->>'inizio')::timestamp,'HH24:MI:SS'),to_char((s2->>'fine')::timestamp,'HH24:MI:SS'),
   (s1->>'inizio')::timestamp::date,(s1->>'fine')::timestamp::date,(s2->>'inizio')::timestamp::date,(s2->>'fine')::timestamp::date,NEW.id,NEW.revisione);
 END LOOP;
 ore:=(NEW.conferma->>'minuti')::numeric/60;netto:=greatest(0,ore-CASE WHEN (NEW.conferma->>'allineamento')::boolean THEN coalesce(allin,0) ELSE 0 END-coalesce((NEW.conferma->>'ore_economia')::numeric,0));
 INSERT INTO public."ColliRete"("ID_Progressivo","Data","ID_PDV","PuntoVendita","Colli","Allineamento","Giornata","OreLavorate","OreSenzaAllineamento","Produttivita","NexusGiornata","NexusRevisione","OreEconomia")
 VALUES('nexus:'||NEW.id,NEW.giorno,NEW.pdv,nome,(NEW.conferma->>'colli')::numeric,CASE WHEN (NEW.conferma->>'allineamento')::boolean THEN 'Si' ELSE 'No' END,tipo,ore,netto,(NEW.conferma->>'colli')::numeric/nullif(netto,0),NEW.id,NEW.revisione,coalesce((NEW.conferma->>'ore_economia')::numeric,0));
 DELETE FROM nexus_pdv_pilot.pubblicazione_in_corso WHERE tx=txid_current();
 RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION public.nexus_margini_percentuali_pdv()
 RETURNS TABLE(mese text, id_pdv integer, margine_percentuale numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF (SELECT auth.uid()) IS NULL OR NOT EXISTS (
    SELECT 1 FROM public."NexusProfili" p
    WHERE p."UserID"=(SELECT auth.uid()) AND p."Attivo" IS TRUE
      AND p."Ruolo" IN ('admin','responsabile','rete_gestore')
  ) THEN
    RAISE EXCEPTION 'Accesso non autorizzato ai margini percentuali PDV' USING ERRCODE='42501';
  END IF;
  RETURN QUERY
  WITH economia AS (
    SELECT 20 AS id
    UNION SELECT "ID_PDV" FROM public."PresenzeRete" WHERE lower(btrim("PuntoVendita"))='economia'
    UNION SELECT "ID_PDV" FROM public."ColliRete" WHERE lower(btrim("PuntoVendita"))='economia'
  ), presenze AS (
    SELECT p.* FROM public."PresenzeRete" p WHERE p."Data" IS NOT NULL AND p."ID_PDV" IS NOT NULL
      AND p."ID_PDV"<>ALL(ARRAY(SELECT e.id FROM economia e WHERE e.id IS NOT NULL))
  ), colli AS (
    SELECT c.* FROM public."ColliRete" c WHERE c."Data" IS NOT NULL AND c."ID_PDV" IS NOT NULL
      AND c."ID_PDV"<>ALL(ARRAY(SELECT e.id FROM economia e WHERE e.id IS NOT NULL))
  ), parametri AS (
    SELECT coalesce((SELECT "SogliaColliOra" FROM public."ConfigPremioProduttivita" WHERE "ID"=1),60) AS soglia,
      coalesce((SELECT "ValoreColloEccedente" FROM public."ConfigPremioProduttivita" WHERE "ID"=1),0.17) AS valore
  ), segmenti AS (
    SELECT p."ID_Presenza" AS id, s.inizio,s.fine,
      CASE WHEN s.inizio ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
        AND s.fine ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
      THEN split_part(s.inizio,':',1)::numeric*60+split_part(s.inizio,':',2)::numeric END AS a,
      CASE WHEN s.inizio ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
        AND s.fine ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
      THEN split_part(s.fine,':',1)::numeric*60+split_part(s.fine,':',2)::numeric END AS b
    FROM presenze p CROSS JOIN LATERAL (VALUES(p."OraInizio1",p."OraFine1"),(p."OraInizio2",p."OraFine2")) s(inizio,fine)
  ), intervalli AS (
    SELECT s.*,CASE WHEN b<=a THEN b+1440 ELSE b END AS z FROM segmenti s
  ), ore_segmenti AS (
    SELECT i.id,coalesce((i.z-i.a)/60,0) AS totale,
      CASE WHEN i.a IS NOT NULL THEN (
        greatest(0,least(i.z,360)-greatest(i.a,0))+
        greatest(0,least(i.z,1440)-greatest(i.a,1320))+
        greatest(0,least(i.z,1800)-greatest(i.a,1440))+
        greatest(0,least(i.z,2880)-greatest(i.a,2760)))/60 ELSE 0 END AS notte
    FROM intervalli i
  ), ore_presenza AS (
    SELECT o.id,sum(o.totale-o.notte) AS diurne,sum(o.notte) AS notturne
    FROM ore_segmenti o GROUP BY o.id
  ), manodopera AS (
    SELECT to_char(p."Data",'YYYY-MM') AS m,p."ID_PDV" AS pdv,
      sum(coalesce(CASE WHEN p."Giornata"='Festivo' THEN
        o.diurne*t."CostoOrarioDiurnoFestivo"+o.notturne*t."CostoOrarioNotturnoFestivo"
        ELSE o.diurne*t."CostoOrarioDiurno"+o.notturne*t."CostoOrarioNotturno" END,0)) AS costo
    FROM presenze p JOIN ore_presenza o ON o.id=p."ID_Presenza"
    LEFT JOIN LATERAL (
      SELECT t.* FROM public."TariffeRete" t WHERE t."DataInizio"<=p."Data"
        AND (t."DataFine" IS NULL OR t."DataFine">=p."Data")
      ORDER BY t."DataInizio" ASC,t."ID_Costo" ASC LIMIT 1
    ) t ON true GROUP BY 1,2
  ), ore_giorno AS (
    SELECT p."Data" AS data,p."ID_PDV" AS pdv,sum(coalesce(p."OreTotali",0)) AS ore
    FROM presenze p GROUP BY 1,2
  ), ricavi_riga AS (
    SELECT c."Data" AS data,c."ID_PDV" AS pdv,
      coalesce(c."Colli",0)*coalesce(CASE WHEN c."Giornata"='Festivo' THEN t."TariffaColloFestivo" ELSE t."TariffaCollo" END,0)
      +CASE WHEN c."Allineamento" IN ('Si','Sì') THEN coalesce(t."ValoreToken",0) ELSE 0 END AS ricavo
    FROM colli c LEFT JOIN LATERAL (
      SELECT t.* FROM public."TariffeColliRete" t WHERE t."ID_PDV"=c."ID_PDV" AND t."DataInizio"<=c."Data"
        AND (t."DataFine" IS NULL OR t."DataFine">=c."Data")
      ORDER BY t."DataInizio" ASC,t."ID_Tariffa" ASC LIMIT 1
    ) t ON true
  ), ricavi_giorno AS (
    SELECT r.data,r.pdv,sum(r.ricavo) AS ricavo FROM ricavi_riga r GROUP BY 1,2
  ), ricavi_mese AS (
    SELECT to_char(r.data,'YYYY-MM') AS m,r.pdv,sum(r.ricavo) AS ricavo FROM ricavi_giorno r GROUP BY 1,2
  ), premi AS (
    SELECT to_char(c."Data",'YYYY-MM') AS m,c."ID_PDV" AS pdv,
      greatest(0,sum(coalesce(c."Colli",0))-sum(greatest(0,coalesce(o.ore,0)-
        CASE WHEN c."Allineamento" IN ('Si','Sì') THEN coalesce(cfg."OreAllineamento",0) ELSE 0 END-coalesce(c."OreEconomia",0)))*v.soglia)*v.valore AS costo
    FROM colli c LEFT JOIN ore_giorno o ON o.data=c."Data" AND o.pdv=c."ID_PDV"
    LEFT JOIN public."ConfigPDV" cfg ON cfg."ID_PDV"=c."ID_PDV" CROSS JOIN parametri v
    GROUP BY 1,2,v.soglia,v.valore
  ), giorni_caposquadra AS (
    SELECT DISTINCT p."Data" AS data,p."ID_PDV" AS pdv,r."ID_Responsabile",coalesce(r."PremioGiornaliero",0) AS costo
    FROM presenze p JOIN LATERAL (
      SELECT r.* FROM public."ResponsabiliPDV" r
      WHERE r."ID_DipendenteEsterno"=p."ID_DipendenteEsterno" AND r."ID_PDV"=p."ID_PDV"
        AND r."DataInizio"<=p."Data" AND (r."DataFine" IS NULL OR r."DataFine">=p."Data")
      ORDER BY r."ID_Responsabile" ASC LIMIT 1
    ) r ON true
  ), capisquadra AS (
    SELECT to_char(g.data,'YYYY-MM') AS m,g.pdv,sum(g.costo) AS costo FROM giorni_caposquadra g GROUP BY 1,2
  ), mesi AS (
    SELECT x.m FROM manodopera x UNION SELECT x.m FROM ricavi_mese x
  ), costi_area AS (
    SELECT m.m,coalesce(c."CostoMensile",0) AS costo,
      (SELECT count(*) FROM generate_series((m.m||'-01')::date::timestamp,
        ((m.m||'-01')::date+interval '1 month - 1 day')::timestamp,interval '1 day') g(d)
        WHERE extract(dow FROM g.d)<>0) AS giorni
    FROM mesi m LEFT JOIN LATERAL (
      SELECT c.* FROM public."CostiCapoarea" c WHERE c."DataInizio"<=(m.m||'-01')::date
        AND (c."DataFine" IS NULL OR c."DataFine">=(m.m||'-01')::date)
      ORDER BY c."DataInizio" ASC,c."ID_CostoCapoarea" ASC LIMIT 1
    ) c ON true
  ), totali_giorno AS (
    SELECT r.data,sum(r.ricavo) AS ricavo FROM ricavi_giorno r GROUP BY 1
  ), capoarea AS (
    SELECT a.m,r.pdv,sum(a.costo/nullif(a.giorni,0)*r.ricavo/t.ricavo) AS costo
    FROM ricavi_giorno r JOIN totali_giorno t ON t.data=r.data
    JOIN costi_area a ON a.m=to_char(r.data,'YYYY-MM')
    WHERE extract(dow FROM r.data)<>0 AND t.ricavo>0 GROUP BY 1,2
  ), chiavi AS (
    SELECT x.m,x.pdv FROM manodopera x UNION SELECT x.m,x.pdv FROM ricavi_mese x
  )
  SELECT k.m,k.pdv,
    CASE WHEN r.ricavo>0 THEN (r.ricavo-coalesce(m.costo,0)-coalesce(cs.costo,0)-coalesce(pr.costo,0)-coalesce(ca.costo,0))/r.ricavo*100 END
  FROM chiavi k LEFT JOIN ricavi_mese r ON r.m=k.m AND r.pdv=k.pdv
    LEFT JOIN manodopera m ON m.m=k.m AND m.pdv=k.pdv
    LEFT JOIN capisquadra cs ON cs.m=k.m AND cs.pdv=k.pdv
    LEFT JOIN premi pr ON pr.m=k.m AND pr.pdv=k.pdv
    LEFT JOIN capoarea ca ON ca.m=k.m AND ca.pdv=k.pdv
  ORDER BY k.m DESC,k.pdv;
END;
$function$;

CREATE OR REPLACE FUNCTION public.nexus_margine_medio_pdv_mensile()
 RETURNS TABLE(mese text, margine_percentuale_medio numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF (SELECT auth.uid()) IS NULL OR NOT EXISTS (
    SELECT 1 FROM public."NexusProfili" p
    WHERE p."UserID"=(SELECT auth.uid()) AND p."Attivo" IS TRUE
      AND p."Ruolo" IN ('admin','responsabile','rete_gestore')
  ) THEN
    RAISE EXCEPTION 'Accesso non autorizzato ai margini percentuali PDV' USING ERRCODE='42501';
  END IF;
  RETURN QUERY
  WITH economia AS (
    SELECT 20 AS id
    UNION SELECT "ID_PDV" FROM public."PresenzeRete" WHERE lower(btrim("PuntoVendita"))='economia'
    UNION SELECT "ID_PDV" FROM public."ColliRete" WHERE lower(btrim("PuntoVendita"))='economia'
  ), presenze AS (
    SELECT p.* FROM public."PresenzeRete" p WHERE p."Data" IS NOT NULL AND p."ID_PDV" IS NOT NULL
      AND p."ID_PDV"<>ALL(ARRAY(SELECT e.id FROM economia e WHERE e.id IS NOT NULL))
  ), colli AS (
    SELECT c.* FROM public."ColliRete" c WHERE c."Data" IS NOT NULL AND c."ID_PDV" IS NOT NULL
      AND c."ID_PDV"<>ALL(ARRAY(SELECT e.id FROM economia e WHERE e.id IS NOT NULL))
  ), parametri AS (
    SELECT coalesce((SELECT "SogliaColliOra" FROM public."ConfigPremioProduttivita" WHERE "ID"=1),60) AS soglia,
      coalesce((SELECT "ValoreColloEccedente" FROM public."ConfigPremioProduttivita" WHERE "ID"=1),0.17) AS valore
  ), segmenti AS (
    SELECT p."ID_Presenza" AS id, s.inizio,s.fine,
      CASE WHEN s.inizio ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
        AND s.fine ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
      THEN split_part(s.inizio,':',1)::numeric*60+split_part(s.inizio,':',2)::numeric END AS a,
      CASE WHEN s.inizio ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
        AND s.fine ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$'
      THEN split_part(s.fine,':',1)::numeric*60+split_part(s.fine,':',2)::numeric END AS b
    FROM presenze p CROSS JOIN LATERAL (VALUES(p."OraInizio1",p."OraFine1"),(p."OraInizio2",p."OraFine2")) s(inizio,fine)
  ), intervalli AS (
    SELECT s.*,CASE WHEN b<=a THEN b+1440 ELSE b END AS z FROM segmenti s
  ), ore_segmenti AS (
    SELECT i.id,coalesce((i.z-i.a)/60,0) AS totale,
      CASE WHEN i.a IS NOT NULL THEN (
        greatest(0,least(i.z,360)-greatest(i.a,0))+
        greatest(0,least(i.z,1440)-greatest(i.a,1320))+
        greatest(0,least(i.z,1800)-greatest(i.a,1440))+
        greatest(0,least(i.z,2880)-greatest(i.a,2760)))/60 ELSE 0 END AS notte
    FROM intervalli i
  ), ore_presenza AS (
    SELECT o.id,sum(o.totale-o.notte) AS diurne,sum(o.notte) AS notturne
    FROM ore_segmenti o GROUP BY o.id
  ), manodopera AS (
    SELECT to_char(p."Data",'YYYY-MM') AS m,p."ID_PDV" AS pdv,
      sum(coalesce(CASE WHEN p."Giornata"='Festivo' THEN
        o.diurne*t."CostoOrarioDiurnoFestivo"+o.notturne*t."CostoOrarioNotturnoFestivo"
        ELSE o.diurne*t."CostoOrarioDiurno"+o.notturne*t."CostoOrarioNotturno" END,0)) AS costo
    FROM presenze p JOIN ore_presenza o ON o.id=p."ID_Presenza"
    LEFT JOIN LATERAL (
      SELECT t.* FROM public."TariffeRete" t WHERE t."DataInizio"<=p."Data"
        AND (t."DataFine" IS NULL OR t."DataFine">=p."Data")
      ORDER BY t."DataInizio" ASC,t."ID_Costo" ASC LIMIT 1
    ) t ON true GROUP BY 1,2
  ), ore_giorno AS (
    SELECT p."Data" AS data,p."ID_PDV" AS pdv,sum(coalesce(p."OreTotali",0)) AS ore
    FROM presenze p GROUP BY 1,2
  ), ricavi_riga AS (
    SELECT c."Data" AS data,c."ID_PDV" AS pdv,
      coalesce(c."Colli",0)*coalesce(CASE WHEN c."Giornata"='Festivo' THEN t."TariffaColloFestivo" ELSE t."TariffaCollo" END,0)
      +CASE WHEN c."Allineamento" IN ('Si','Sì') THEN coalesce(t."ValoreToken",0) ELSE 0 END AS ricavo
    FROM colli c LEFT JOIN LATERAL (
      SELECT t.* FROM public."TariffeColliRete" t WHERE t."ID_PDV"=c."ID_PDV" AND t."DataInizio"<=c."Data"
        AND (t."DataFine" IS NULL OR t."DataFine">=c."Data")
      ORDER BY t."DataInizio" ASC,t."ID_Tariffa" ASC LIMIT 1
    ) t ON true
  ), ricavi_giorno AS (
    SELECT r.data,r.pdv,sum(r.ricavo) AS ricavo FROM ricavi_riga r GROUP BY 1,2
  ), ricavi_mese AS (
    SELECT to_char(r.data,'YYYY-MM') AS m,r.pdv,sum(r.ricavo) AS ricavo FROM ricavi_giorno r GROUP BY 1,2
  ), premi AS (
    SELECT to_char(c."Data",'YYYY-MM') AS m,c."ID_PDV" AS pdv,
      greatest(0,sum(coalesce(c."Colli",0))-sum(greatest(0,coalesce(o.ore,0)-
        CASE WHEN c."Allineamento" IN ('Si','Sì') THEN coalesce(cfg."OreAllineamento",0) ELSE 0 END-coalesce(c."OreEconomia",0)))*v.soglia)*v.valore AS costo
    FROM colli c LEFT JOIN ore_giorno o ON o.data=c."Data" AND o.pdv=c."ID_PDV"
    LEFT JOIN public."ConfigPDV" cfg ON cfg."ID_PDV"=c."ID_PDV" CROSS JOIN parametri v
    GROUP BY 1,2,v.soglia,v.valore
  ), giorni_caposquadra AS (
    SELECT DISTINCT p."Data" AS data,p."ID_PDV" AS pdv,r."ID_Responsabile",coalesce(r."PremioGiornaliero",0) AS costo
    FROM presenze p JOIN LATERAL (
      SELECT r.* FROM public."ResponsabiliPDV" r
      WHERE r."ID_DipendenteEsterno"=p."ID_DipendenteEsterno" AND r."ID_PDV"=p."ID_PDV"
        AND r."DataInizio"<=p."Data" AND (r."DataFine" IS NULL OR r."DataFine">=p."Data")
      ORDER BY r."ID_Responsabile" ASC LIMIT 1
    ) r ON true
  ), capisquadra AS (
    SELECT to_char(g.data,'YYYY-MM') AS m,g.pdv,sum(g.costo) AS costo FROM giorni_caposquadra g GROUP BY 1,2
  ), mesi AS (
    SELECT x.m FROM manodopera x UNION SELECT x.m FROM ricavi_mese x
  ), costi_area AS (
    SELECT m.m,coalesce(c."CostoMensile",0) AS costo,
      (SELECT count(*) FROM generate_series((m.m||'-01')::date::timestamp,
        ((m.m||'-01')::date+interval '1 month - 1 day')::timestamp,interval '1 day') g(d)
        WHERE extract(dow FROM g.d)<>0) AS giorni
    FROM mesi m LEFT JOIN LATERAL (
      SELECT c.* FROM public."CostiCapoarea" c WHERE c."DataInizio"<=(m.m||'-01')::date
        AND (c."DataFine" IS NULL OR c."DataFine">=(m.m||'-01')::date)
      ORDER BY c."DataInizio" ASC,c."ID_CostoCapoarea" ASC LIMIT 1
    ) c ON true
  ), totali_giorno AS (
    SELECT r.data,sum(r.ricavo) AS ricavo FROM ricavi_giorno r GROUP BY 1
  ), capoarea AS (
    SELECT a.m,r.pdv,sum(a.costo/nullif(a.giorni,0)*r.ricavo/t.ricavo) AS costo
    FROM ricavi_giorno r JOIN totali_giorno t ON t.data=r.data
    JOIN costi_area a ON a.m=to_char(r.data,'YYYY-MM')
    WHERE extract(dow FROM r.data)<>0 AND t.ricavo>0 GROUP BY 1,2
  ), chiavi AS (
    SELECT x.m,x.pdv FROM manodopera x UNION SELECT x.m,x.pdv FROM ricavi_mese x
  ), visibili AS (
    -- Stesso insieme di schede del riepilogo amministratore:
    -- negozi con somma ore nette positiva su giorni con colli e presenze.
    SELECT to_char(c."Data",'YYYY-MM') AS m,c."ID_PDV" AS pdv
    FROM colli c JOIN ore_giorno o ON o.data=c."Data" AND o.pdv=c."ID_PDV"
    LEFT JOIN public."ConfigPDV" cfg ON cfg."ID_PDV"=c."ID_PDV"
    WHERE o.ore>0 GROUP BY 1,2
    HAVING sum(greatest(0,o.ore-CASE WHEN c."Allineamento" IN ('Si','Sì')
      THEN coalesce(cfg."OreAllineamento",0) ELSE 0 END-coalesce(c."OreEconomia",0)))>0
  )
  SELECT k.m,
    CASE WHEN sum(coalesce(r.ricavo,0))>0 THEN
      (sum(coalesce(r.ricavo,0))-sum(coalesce(m.costo,0)+coalesce(cs.costo,0)+coalesce(pr.costo,0)+coalesce(ca.costo,0)))
      /sum(coalesce(r.ricavo,0))*100 END
  FROM chiavi k JOIN visibili v ON v.m=k.m AND v.pdv=k.pdv
    LEFT JOIN ricavi_mese r ON r.m=k.m AND r.pdv=k.pdv
    LEFT JOIN manodopera m ON m.m=k.m AND m.pdv=k.pdv
    LEFT JOIN capisquadra cs ON cs.m=k.m AND cs.pdv=k.pdv
    LEFT JOIN premi pr ON pr.m=k.m AND pr.pdv=k.pdv
    LEFT JOIN capoarea ca ON ca.m=k.m AND ca.pdv=k.pdv
  GROUP BY k.m ORDER BY k.m DESC;
END;
$function$;
