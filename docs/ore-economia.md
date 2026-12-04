# Ore di economia per giornata e negozio

Quantità totale della squadra, già compresa nelle presenze, espressa in ore decimali (1,5 = 1h30). Nessuna nuova presenza individuale e nessuna attribuzione automatica del vecchio negozio Economia ai punti vendita.

Il server consente di modificare `dati.ore_economia` soltanto ai profili attivi di Carlo Sartori e Filippo Palermo che hanno anche i permessi amministrativi del portale. I capisquadra possono leggere la quantità, ma non modificarla. Un campo omesso dai client precedenti conserva il valore salvato; non lo azzera. Valori negativi, non numerici, con più di due decimali o superiori alle ore disponibili dopo allineamento sono rifiutati.

Alla conferma, il valore viene pubblicato in `ColliRete.OreEconomia`, sullo stesso ID negozio e giorno lavorativo. Le ore nette sono max(0, ore presenze − ore allineamento applicabili − ore economia). Il caso zero ore nette restituisce produttività non calcolabile. Le presenze e le ore individuali non cambiano. Le giornate precedenti hanno economia zero.

Le correzioni usano il normale controllo revisione e lo storico operazioni. Una riapertura conserva nel gestionale l'ultima conferma. Spostamento e cancellazione aggiornano la stessa riga pubblicata evitando duplicati. L'esportazione amministrativa del portale include il campo nel JSON delle giornate.

Nel gestionale, la colonna “Ore di economia” in “Colli Caricati” mostra la quantità confermata del negozio e della giornata. Sono disponibili i filtri di data e negozio già presenti e la colonna viene inclusa nell'esportazione Excel della tabella. Non è presente una sezione separata. Il valore viene sottratto anche nei calcoli della produttività, del premio e del relativo costo nel gestionale, mantenendo la formula comune.

Test: `node --test tests/economy.test.mjs`; `tests/economy-test.sql` esegue un ciclo completo con rollback (permessi, conferma idempotente, correzione, client precedenti, limiti, sblocco, caposquadra, zero ore nette, spostamento e cancellazione). Nel gestionale il test della tabella Colli Caricati verifica anche la nuova colonna.
