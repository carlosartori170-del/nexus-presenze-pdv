# Giornata lavorativa e correzione data

All'apertura/accesso il portale usa Europe/Rome: dalle 00:00 alle 05:00 incluse (precisione al minuto) propone il giorno precedente; dalle 05:01 propone il giorno corrente. La proposta non precede la decorrenza operativa. La scelta manuale resta disponibile.

Durante Correggi come amministratore il campo Nuova giornata lavorativa modifica l'intero foglio: entrate e uscite si spostano dello stesso numero di giorni, conservando orari, pause, persone, colli e allineamento. Il riepilogo mostra la data originale, la nuova data e gli intervalli effettivi. Annulla ripristina la giornata originale. La modifica diventa effettiva soltanto dopo la conferma con motivo.

La RPC correggi accetta nuovo_giorno e giornata_id, verifica amministratore, stato confermato, revisione, identità, periodo operativo e assenza di una giornata di destinazione. La pubblicazione elimina le righe ufficiali con il contesto della data originale, poi ricrea la proiezione alla nuova data, nella stessa transazione. Mantiene UUID, storico e controlli sovrapposizioni; nessun import legacy viene riabilitato. Un conflitto annulla l'intera operazione.

Verifica frontend: node --test tests/workday.test.mjs tests/day-editor.test.mjs. Verifica database: tests/day-move-test.sql, BEGIN/ROLLBACK, dati sintetici e date future; nessuna giornata reale spostata durante il rilascio.
