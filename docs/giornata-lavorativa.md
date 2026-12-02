# Giornata lavorativa e correzione di data e negozio

All'apertura/accesso il portale usa Europe/Rome: dalle 00:00 alle 05:00 incluse (precisione al minuto) propone il giorno precedente; dalle 05:01 propone il giorno corrente. La proposta non precede la decorrenza operativa. La scelta manuale resta disponibile.

Durante Correggi come amministratore i campi Nuovo punto vendita e Nuova giornata lavorativa permettono di spostare l'intero foglio. Per impostazione iniziale Mantieni le date effettive conserva le date e gli orari già registrati: per esempio entrata il 1° dicembre e uscita il 2 dicembre restano tali quando si corregge la giornata lavorativa dal 2 al 1° dicembre. La scelta Sposta le date insieme alla giornata trasla invece entrate e uscite dello stesso numero di giorni, conservando orari, pause, persone, colli e allineamento. È possibile cambiare negozio senza cambiare la data.

Il riepilogo mostra negozio e data originali, destinazione e intervalli effettivi. Annulla ripristina negozio, giornata e dati originali. La modifica diventa effettiva soltanto dopo la conferma con motivo. La squadra abituale dei negozi non viene modificata.

La RPC correggi accetta nuovo_pdv, nuovo_giorno e giornata_id, verifica amministratore, stato confermato, revisione, identità, negozio abilitato, periodo operativo e assenza di una giornata di destinazione. La pubblicazione elimina le righe ufficiali con il contesto del negozio/data originali, poi ricrea presenze e colli nella destinazione nella stessa transazione. Mantiene UUID, storico e controlli sovrapposizioni; nessun import legacy viene riabilitato. Un conflitto annulla l'intera operazione.

Verifica frontend: node --test tests/workday.test.mjs tests/day-editor.test.mjs. Verifica database: tests/day-move-test.sql e tests/store-move-test.sql, BEGIN/ROLLBACK, dati sintetici e date future; nessuna giornata reale spostata durante i test.
