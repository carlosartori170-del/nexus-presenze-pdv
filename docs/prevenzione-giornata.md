# Prevenzione della giornata errata prima della conferma

La proposta iniziale resta il giorno precedente fino alle 05:00 incluse, fuso Europe/Rome. Durante l'inserimento viene inoltre segnalato il caso in cui tutti gli ingressi iniziali appartengono al giorno precedente rispetto alla giornata selezionata.

Riepilogo e conferma intercetta questo caso prima di consentire il salvataggio: propone Usa il [giorno di ingresso] e continua, oppure Torna agli orari se sono le date effettive a essere sbagliate. Per un foglio nuovo la proposta controlla disponibilità e autorizzazione della destinazione, conserva righe, intervalli, colli e note, e apre il riepilogo sulla giornata corretta. Nessuna scrittura avviene prima della conferma finale. Se la destinazione è occupata o non accessibile, il foglio e le modifiche rimangono disponibili senza sovrascritture. Le giornate già salvate richiedono la correzione amministrativa; le bozze precedenti possono richiedere ricreazione da parte dell'amministratore.

Anche il server rifiuta conferma e correzione se tutti i primi ingressi sono datati il giorno precedente. La protezione si applica quindi a client vecchi e richieste dirette, compresi amministratori e capi area. Non modifica automaticamente i dati storici. Restano consentiti i normali turni con ingresso nella giornata lavorativa e uscita dopo mezzanotte, gli ingressi del giorno successivo e i fogli con date iniziali miste.

Verifiche: tests/day-editor.test.mjs per proposta, conservazione dati, destinazione occupata/non autorizzata; tests/workday-prevention-test.sql per rifiuto server, atomicità e turno notturno corretto; tests/store-move-test.sql per regressione sugli spostamenti di negozio/data.
