# Controllo compilazione nell'Archivio

Nel riepilogo dell'Archivio gli amministratori vedono le giornate da verificare dei soli negozi e del periodo selezionati. Il controllo riusa la lettura autorizzata dell'Archivio, senza nuove richieste o modifiche ai dati. I capisquadra non vedono il riepilogo amministrativo.

Calendario della giornata lavorativa: Caronno Varesino (ID 6) lunedì, mercoledì, venerdì; gli altri negozi dal lunedì al sabato. Il controllo parte dalla decorrenza del portale (01/12/2026). Non deduce festività o chiusure ulteriori.

Il controllo esclude la giornata in corso e quelle future. Fino alle 05:00 incluse, in ora italiana, esclude anche la giornata precedente perché il turno può essere ancora da completare. Usa la stessa funzione della data predefinita del foglio giornaliero; il giorno dell'uscita non sposta la competenza.

Distingue:
- Giornata non inserita: nessuna scheda registrata per negozio e data.
- Orari da completare: scheda esistente con intervalli incompleti.
- Da confermare: orari completi, scheda non confermata.

Una giornata confermata senza presenze, giustificata nelle note secondo i controlli esistenti, è compilata e non viene segnalata come mancante. Ogni avviso permette di aprire il negozio e la giornata corretti. Se una lettura fallisce non viene prodotto un riepilogo parziale; cambiando i filtri gli avvisi vengono invalidati insieme ai totali.

Verifica: `node --test tests/missing-days.test.mjs tests/archive-multi.test.mjs` (calendari, domeniche, fuso italiano e ora legale, soglia notturna, decorrenza, filtri, ruoli, errori e risposte obsolete).
