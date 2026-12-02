CREATE TABLE nexus_pdv_pilot.amministratori_portale (
 user_id uuid PRIMARY KEY REFERENCES auth.users(id),
 attivo boolean NOT NULL DEFAULT true,
 assegnato_da uuid NOT NULL REFERENCES auth.users(id),
 assegnato_il timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE nexus_pdv_pilot.amministratori_portale ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nexus_pdv_pilot.amministratori_portale FROM PUBLIC, anon, authenticated;
COMMENT ON TABLE nexus_pdv_pilot.amministratori_portale IS 'Amministratori limitati al portale PDV. Non modifica i ruoli degli altri applicativi. Gestione riservata al backend.';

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
begin
 if uid is null then raise exception 'Accesso richiesto' using errcode='42501';end if;
 select lower(u.email) into mail from auth.users u where u.id=uid and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now());
 if mail is null then raise exception 'Conferma la tua email prima di accedere' using errcode='42501';end if;
 select exists(select 1 from public."NexusProfili" p where p."UserID"=uid and p."Attivo" and (p."Ruolo"='admin' or exists(select 1 from nexus_pdv_pilot.amministratori_portale ap where ap.user_id=uid and ap.attivo))) into amministratore;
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
   return jsonb_build_object('email',mail,'ruolo',case when amministratore then 'admin' when gestore then 'capo_area' else 'caposquadra' end,'modalita','operativa','decorrenza','2026-12-01',
    'negozi_squadre',(select coalesce(jsonb_agg(jsonb_build_object('id',c."ID_PDV",'nome',c."PuntoVendita") order by c."PuntoVendita"),'[]') from public."ConfigPDV" c where amministratore or exists(select 1 from nexus_pdv_pilot.gestori_squadre z where z.user_id=uid and z.attivo and z.pdv=c."ID_PDV") or exists(select 1 from nexus_pdv_pilot.accessi ac join nexus_pdv_pilot.assegnazioni az on az.email=ac.email where ac.email=mail and ac.attivo and(ac.user_id=uid or ac.user_id is null) and az.attivo and az.pdv=c."ID_PDV")),
    'negozi',(select coalesce(jsonb_agg(jsonb_build_object('id',c."ID_PDV",'nome',c."PuntoVendita") order by c."PuntoVendita"),'[]')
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
     return (select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'giorno',t.giorno,'stato',t.stato,'revisione',t.revisione,'colli',t.dati->'colli','minuti',t.dati->'minuti','allineamento',t.dati->'allineamento','completo',t.dati->'completo','ore_allineamento',coalesce((select c."OreAllineamento" from public."ConfigPDV" c where c."ID_PDV"=t.pdv),0),'aggiornato_il',t.aggiornato_il) order by t.giorno desc),'[]') from nexus_pdv_pilot.giornate t where t.pdv=pdv and t.modalita='operativa' and t.giorno>=(p_data->>'dal')::date and t.giorno<=(p_data->>'al')::date and (amministratore or exists(select 1 from nexus_pdv_pilot.assegnazioni z where z.email=mail and z.pdv=t.pdv and z.attivo and t.giorno>=z.dal and (z.al is null or t.giorno<=z.al) and (z.accesso_fino is null or z.accesso_fino>now()))));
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
     return jsonb_build_object('test',g.conferma,'presenze',(select coalesce(jsonb_agg(jsonb_build_object('persona',p."ID_DipendenteEsterno",'nome',p."NomeOperatore",'ore',p."OreTotali",'inizio1',p."OraInizio1",'fine1',p."OraFine1",'inizio2',p."OraInizio2",'fine2',p."OraFine2")),'[]') from public."PresenzeRete" p where p."ID_PDV"=pdv and p."Data"=giorno),'produzione',(select coalesce(jsonb_agg(jsonb_build_object('colli',c."Colli",'allineamento',c."Allineamento")),'[]') from public."ColliRete" c where c."ID_PDV"=pdv and c."Data"=giorno),'ore_allineamento',(select "OreAllineamento" from public."ConfigPDV" where "ID_PDV"=pdv));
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
     payload:=jsonb_build_object('colli',colli,'allineamento',allin,'note',coalesce(dati->>'note',''),'righe',righe,'minuti',totale,'completo',completo);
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
end $function$

;

CREATE OR REPLACE FUNCTION nexus_pdv_pilot.accessi_run(p_op text, p_data jsonb, p_request uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_variable
declare uid uuid:=auth.uid(); mail text:=lower(trim(p_data->>'email')); persona integer; nome text; pdv integer; rev integer; req jsonb; previous nexus_pdv_pilot.richieste%rowtype; risposta jsonb;
begin
 if uid is null or not exists(select 1 from auth.users u join public."NexusProfili" p on p."UserID"=u.id where u.id=uid and u.email_confirmed_at is not null and(u.banned_until is null or u.banned_until<now()) and p."Attivo" and (p."Ruolo"='admin' or exists(select 1 from nexus_pdv_pilot.amministratori_portale ap where ap.user_id=uid and ap.attivo))) then raise exception 'Operazione riservata all’amministratore' using errcode='42501';end if;
 select revisione into rev from nexus_pdv_pilot.accessi_revisione where id;
 if p_op='gestione' then
  return jsonb_build_object('revisione',rev,'accessi',(select coalesce(jsonb_agg(jsonb_build_object('email',a.email,'nome',a.nome,'persona',a.persona,'attivo',a.attivo,'account_id',(select u.id from auth.users u where lower(u.email)=a.email),'email_confermata',exists(select 1 from auth.users u where lower(u.email)=a.email and u.email_confirmed_at is not null),'invito_inviato_il',(select u.invited_at from auth.users u where lower(u.email)=a.email),'recupero_inviato_il',(select u.recovery_sent_at from auth.users u where lower(u.email)=a.email),'account_pronto',exists(select 1 from auth.users u where lower(u.email)=a.email and u.email_confirmed_at is not null and coalesce(u.encrypted_password,'')<>'' and (u.banned_until is null or u.banned_until<now()))) order by a.nome),'[]') from nexus_pdv_pilot.accessi a),
   'assegnazioni',(select coalesce(jsonb_agg(to_jsonb(x) order by x.nome,x.email),'[]') from(select distinct a.email,a.pdv,c."PuntoVendita" as nome from nexus_pdv_pilot.assegnazioni a join public."ConfigPDV" c on c."ID_PDV"=a.pdv where a.attivo) x),
   'negozi',(select coalesce(jsonb_agg(jsonb_build_object('id',"ID_PDV",'nome',"PuntoVendita") order by "PuntoVendita"),'[]') from public."ConfigPDV"));
 end if;
 if p_op not in ('profilo_aggiungi','profilo_elimina','negozio_aggiungi','negozio_elimina') then raise exception 'Ricarica il portale per usare la nuova gestione degli accessi' using errcode='22023';end if;
 if p_request is null then raise exception 'Identificativo richiesta mancante';end if;
 perform pg_advisory_xact_lock(874163290);
 req:=jsonb_build_object('op',p_op,'data',p_data);
 select q.* into previous from nexus_pdv_pilot.richieste q where q.autore=uid and q.richiesta=p_request;
 if found then if previous.payload<>req then raise exception 'Identificativo richiesta già usato con altri dati';end if;return previous.risposta;end if;
 select revisione into rev from nexus_pdv_pilot.accessi_revisione where id;
 if (p_data->>'revisione')::integer is distinct from rev then raise exception 'Accessi modificati da un altro utente. Ricarica senza sovrascrivere.' using errcode='40001';end if;
 if p_op='profilo_aggiungi' then
  persona:=(p_data->>'persona')::integer;
  select p->>'nome' into nome from jsonb_array_elements(nexus_pdv_pilot.run('persone','{}',null)) p where (p->>'id')::integer=persona and(p->>'attivo')::boolean;
  if nome is null then raise exception 'Seleziona una persona attiva della rete' using errcode='22023';end if;
  if coalesce(mail,'') !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Email non valida' using errcode='22023';end if;
  if exists(select 1 from nexus_pdv_pilot.accessi a where a.email=mail or a.persona=persona) then raise exception 'Persona o email già presenti negli accessi' using errcode='23505';end if;
  insert into nexus_pdv_pilot.accessi(email,nome,persona,attivo) values(mail,nome,persona,true);
 else
  if not exists(select 1 from nexus_pdv_pilot.accessi a where a.email=mail) then raise exception 'Profilo non presente' using errcode='22023';end if;
  if p_op='profilo_elimina' then
   delete from nexus_pdv_pilot.assegnazioni a where a.email=mail;
   delete from nexus_pdv_pilot.accessi a where a.email=mail;
  else
   pdv:=(p_data->>'pdv')::integer;
   if not exists(select 1 from public."ConfigPDV" c where c."ID_PDV"=pdv) then raise exception 'Punto vendita non valido' using errcode='22023';end if;
   if p_op='negozio_aggiungi' then
    if exists(select 1 from nexus_pdv_pilot.assegnazioni a where a.email=mail and a.pdv=pdv and a.attivo) then raise exception 'Negozio già assegnato' using errcode='23505';end if;
    delete from nexus_pdv_pilot.assegnazioni a where a.email=mail and a.pdv=pdv;
    insert into nexus_pdv_pilot.assegnazioni(email,pdv,dal,attivo) values(mail,pdv,(now() at time zone 'Europe/Rome')::date,true);
   else
    if not exists(select 1 from nexus_pdv_pilot.assegnazioni a where a.email=mail and a.pdv=pdv) then raise exception 'Assegnazione non presente' using errcode='22023';end if;
    delete from nexus_pdv_pilot.assegnazioni a where a.email=mail and a.pdv=pdv;
   end if;
  end if;
 end if;
 update nexus_pdv_pilot.accessi_revisione set revisione=revisione+1 where id returning revisione into rev;
 risposta:=jsonb_build_object('ok',true,'revisione',rev);
 -- One technical retry receipt per administrator, not a change history.
 delete from nexus_pdv_pilot.richieste q where q.autore=uid and q.payload->>'op' in ('profilo_aggiungi','profilo_elimina','negozio_aggiungi','negozio_elimina');
 insert into nexus_pdv_pilot.richieste(autore,richiesta,payload,risposta) values(uid,p_request,req,risposta);
 return risposta;
end $function$

;

CREATE OR REPLACE FUNCTION nexus_pdv_pilot.squadre_run(p_op text, p_data jsonb, p_request uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_variable
declare uid uuid:=auth.uid(); mail text; amministratore boolean; pdv integer:=(p_data->>'pdv')::integer; rev integer; risposta jsonb; sid uuid; precedente nexus_pdv_pilot.richieste%rowtype; richiesta jsonb; persona integer;
begin
 if uid is null then raise exception 'Accesso richiesto' using errcode='42501';end if;
 select lower(u.email) into mail from auth.users u where u.id=uid and u.email_confirmed_at is not null and(u.banned_until is null or u.banned_until<now());
 if mail is null then raise exception 'Accesso non consentito' using errcode='42501';end if;
 select exists(select 1 from public."NexusProfili" p where p."UserID"=uid and p."Attivo" and (p."Ruolo"='admin' or exists(select 1 from nexus_pdv_pilot.amministratori_portale ap where ap.user_id=uid and ap.attivo))) into amministratore;
 if pdv is null or not exists(select 1 from public."ConfigPDV" c where c."ID_PDV"=pdv) or(not amministratore and not exists(select 1 from nexus_pdv_pilot.gestori_squadre z join public."NexusProfili" p on p."UserID"=z.user_id and p."Attivo" where z.user_id=uid and z.pdv=pdv and z.attivo) and not exists(select 1 from nexus_pdv_pilot.accessi ac join nexus_pdv_pilot.assegnazioni az on az.email=ac.email where ac.email=mail and ac.attivo and(ac.user_id=uid or ac.user_id is null) and az.attivo and az.pdv=pdv)) then raise exception 'Gestione squadra non autorizzata per questo negozio' using errcode='42501';end if;
 if p_op='squadre_elenco' then
  select coalesce(v.revisione,0) into rev from nexus_pdv_pilot.squadre_revisioni v where v.pdv=pdv;
  return jsonb_build_object('pdv',pdv,'revisione',coalesce(rev,0),'righe',(select coalesce(jsonb_agg(to_jsonb(t) order by t.nome),'[]') from (select distinct on (s.persona) s.id,s.persona,s.attivo,p."NomeOperatore" as nome from nexus_pdv_pilot.squadre s join public."PersoneRete" p on p."ID_DipendenteEsterno"=s.persona where s.pdv=pdv and s.attivo order by s.persona,s.dal desc,s.id) t));
 elsif p_op not in ('squadra_aggiungi','squadra_elimina') then
  raise exception 'La gestione della squadra è cambiata. Ricarica il portale.' using errcode='22023';
 end if;
 if p_request is null then raise exception 'Identificativo richiesta mancante';end if;
 perform pg_advisory_xact_lock(874163290);
 richiesta:=jsonb_build_object('op',p_op,'data',p_data);
 select q.* into precedente from nexus_pdv_pilot.richieste q where q.autore=uid and q.richiesta=p_request;
 if found then if precedente.payload<>richiesta then raise exception 'Identificativo richiesta già usato con altri dati';end if;return precedente.risposta;end if;
 insert into nexus_pdv_pilot.squadre_revisioni(pdv) values(pdv) on conflict do nothing;
 select v.revisione into rev from nexus_pdv_pilot.squadre_revisioni v where v.pdv=pdv;
 if (p_data->>'revisione')::integer is distinct from rev then raise exception 'Squadra modificata da un altro utente. Ricarica senza sovrascrivere.' using errcode='40001';end if;
 if p_op='squadra_elimina' then
  sid:=nullif(p_data->>'id','')::uuid;
  select t.persona into persona from nexus_pdv_pilot.squadre t where t.id=sid and t.pdv=pdv;
  if not found then raise exception 'Persona non trovata nella squadra selezionata' using errcode='42501';end if;
  delete from nexus_pdv_pilot.squadre t where t.pdv=pdv and t.persona=persona;
 else
  persona:=(p_data->>'persona')::integer;
  if not exists(select 1 from jsonb_array_elements(nexus_pdv_pilot.run('persone','{}',null)) p where (p->>'id')::integer=persona and (p->>'attivo')::boolean) then raise exception 'Seleziona una persona attiva della rete' using errcode='22023';end if;
  if exists(select 1 from nexus_pdv_pilot.squadre t where t.pdv=pdv and t.persona=persona and t.attivo) then raise exception 'Persona già presente nella squadra' using errcode='23505';end if;
  -- Replace obsolete links only for the person explicitly added; no disabled copy is kept.
  delete from nexus_pdv_pilot.squadre t where t.pdv=pdv and t.persona=persona;
  insert into nexus_pdv_pilot.squadre(pdv,persona,dal,attivo) values(pdv,persona,(now() at time zone 'Europe/Rome')::date,true);
 end if;
 update nexus_pdv_pilot.squadre_revisioni v set revisione=v.revisione+1 where v.pdv=pdv returning v.revisione into rev;
 risposta:=jsonb_build_object('ok',true,'revisione',rev);
 -- Keep only the latest retry receipt per user/shop, not a team change history.
 delete from nexus_pdv_pilot.richieste q where q.autore=uid and q.payload->>'op' in ('squadra_aggiungi','squadra_elimina') and q.payload#>>'{data,pdv}'=pdv::text;
 insert into nexus_pdv_pilot.richieste(autore,richiesta,payload,risposta) values(uid,p_request,richiesta,risposta);
 return risposta;
end $function$

;
