# Eliminazione di una giornata

Il foglio giornaliero mostra Elimina giornata soltanto agli amministratori e soltanto quando esiste una giornata salvata. È disponibile anche durante la correzione: in quel caso il riepilogo identifica sempre il negozio e la data originali, e avvisa che le modifiche non confermate saranno scartate. Il riepilogo mostra i valori salvati. Sono obbligatori motivo e conferma esplicita.

L'operazione RPC elimina usa giornata_id e revisione, controlla il profilo amministratore sul server e acquisisce lo stesso lock delle altre scritture. Elimina soltanto le PresenzeRete e ColliRete collegate tramite NexusGiornata, poi gli intervalli e la giornata. Il contesto privato di pubblicazione mantiene attiva la protezione del gestionale contro le scritture esterne. Tutto avviene nella stessa transazione, anche per giornate riaperte che conservano una precedente conferma pubblicata.

Lo storico conserva l'intera versione precedente, l'utente, l'istante e il motivo; rimane consultabile con Storico operazioni sul foglio vuoto della stessa data. Il giorno scompare dall'archivio e può essere compilato nuovamente. Un nuovo foglio riceve un nuovo UUID: richieste vecchie non possono eliminarlo. La ripetizione della stessa richiesta restituisce il risultato già registrato senza nuove cancellazioni.

Verifiche: node --test tests/day-editor.test.mjs tests/delete-day.test.mjs; tests/delete-day-test.sql e tests/store-move-test.sql in BEGIN/ROLLBACK. Casi coperti: autorizzazione, identità/revisione, motivo/conferma, errori senza mutazioni parziali, pulizia delle tabelle ufficiali, conservazione storico, altri negozi invariati, richiesta ripetuta, foglio ricreato e giornata riaperta.
