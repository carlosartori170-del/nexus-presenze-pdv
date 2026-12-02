# Correzione della sola giornata lavorativa

La giornata lavorativa è distinta dalle date effettive di entrata e uscita. Un turno iniziato il 1 dicembre alle 20:30 e terminato il 2 alle 00:45 può essere attribuito alla giornata lavorativa del 1 dicembre. Correggere l'etichetta dal 2 al 1 non deve spostare gli intervalli al 30 novembre.

L'impostazione iniziale dell'editor si chiama Cambia solo la giornata · orari invariati. L'alternativa Sposta anche le date degli orari serve esclusivamente quando sono errate anche le date effettive; il riepilogo ne evidenzia l'effetto. La regola iniziale fino alle 05:00, fuso Europe/Rome, resta attiva.

Se tutti gli ingressi iniziali di una giornata confermata sono datati il giorno precedente, il foglio segnala la discrepanza. All'amministratore propone Correggi solo la giornata al [data]: apre il riepilogo mantenendo intatti gli intervalli, e richiede il consueto motivo e la conferma. Non sono suggeriti spostamenti per fogli con date iniziali miste o senza presenze. Nessuna correzione avviene automaticamente.

Diagnosi verificata in transazione con rollback sul caso segnalato: la sola modifica della giornata passa; la traslazione degli intervalli al giorno precedente produce una sovrapposizione con le presenze storiche. Il controllo delle sovrapposizioni resta attivo. Nessuna modifica alle regole del database è necessaria.

Test: tests/day-editor.test.mjs verifica anche la scorciatoia completa fino al payload di conferma; tests/delete-day.test.mjs copre la conservazione del flusso di eliminazione.
