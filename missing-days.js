import {addDays,dateIT,esc} from './core.js?v=2';
import {defaultWorkday} from './workday.js?v=2';

// Expected workdays are based on the working date, never on a shift's end date.
export function expectedWorkday(store,day){
 const weekday=new Date(day+'T12:00:00Z').getUTCDay();
 return Number(store.id)===6?[1,3,5].includes(weekday):weekday!==0;
}
export function missingDays({stores,rows,from,to,nonWorking=[],firstDay='2026-12-01',now=new Date()}){
 const valid=d=>/^\d{4}-\d{2}-\d{2}$/.test(d||'')&&Number.isFinite(Date.parse(d+'T12:00:00Z'))&&addDays(d,0)===d;
 if(!valid(from)||!valid(to)||from>to)return {invalid:true,issues:[],expected:0};
 // At 05:00 the previous workday can still be in progress, matching the entry form.
 const lastClosed=addDays(defaultWorkday(now,firstDay),-1);
 const start=from<firstDay?firstDay:from,end=to>lastClosed?lastClosed:to;
 const byDay=new Map(rows.map(row=>[Number(row.pdv)+'|'+row.giorno,row]));
 const excluded=new Set(nonWorking.map(r=>Number(r.pdv)+'|'+r.giorno));
 let expected=0;const issues=[],skipped=[];
 for(let day=start;day<=end;day=addDays(day,1)){
  for(const store of stores){
   if(!expectedWorkday(store,day))continue;
   const key=Number(store.id)+'|'+day,row=byDay.get(key);
   if(excluded.has(key)&&!(Number(row?.minuti)>0||Number(row?.colli)>0||Number(row?.ore_economia)>0)){skipped.push({day,id:Number(store.id),name:store.nome});continue;}
   expected++;
   const status=!row?'Giornata non inserita':row.completo!==true?'Orari da completare':row.stato!=='confermata'?'Da confermare':null;
   if(status)issues.push({day,id:Number(store.id),name:store.nome,status});
  }
 }
 issues.sort((a,b)=>b.day.localeCompare(a.day)||a.name.localeCompare(b.name,'it'));
 return {issues,expected,start,end,lastClosed,skipped};
}
export function missingDaysHtml(report){
 if(report.invalid)return '<div class="card"><p>Controlla il periodo per verificare le giornate mancanti.</p></div>';
 const skipped=(report.skipped||[]).length?`<details class="card"><summary>Giornate non lavorative (${report.skipped.length})</summary><div class="table-wrap"><table><tbody>${report.skipped.map(r=>`<tr><td>${dateIT(r.day)}</td><td>${esc(r.name)}</td><td><button data-working-day="${r.day}" data-working-store="${r.id}">Ripristina controllo</button></td></tr>`).join('')}</tbody></table></div></details>`:'';
 const rules='<p class="small muted">Caronno Varesino: lunedì, mercoledì e venerdì. Altri negozi: dal lunedì al sabato. Il controllo riguarda i negozi selezionati e attende le 05:00 del mattino successivo.</p>';
 if(!report.expected)return `<div class="card"><h2>Controllo compilazione giornate</h2><p>Nessuna giornata già trascorsa da controllare nei filtri selezionati.</p>${rules}</div>${skipped}`;
 if(!report.issues.length)return `<div class="card"><h2>Controllo compilazione giornate</h2><p><strong>Tutte le ${report.expected} giornate previste risultano compilate e confermate.</strong></p><p class="small">Periodo controllato: ${dateIT(report.start)} – ${dateIT(report.end)}.</p>${rules}</div>${skipped}`;
 return `<div class="card"><h2>Giornate da controllare</h2><p class="callout warning"><strong>${report.issues.length} giornate da verificare su ${report.expected} previste</strong> · ${dateIT(report.start)} – ${dateIT(report.end)}</p>${rules}<div class="table-wrap"><table><thead><tr><th>Giornata lavorativa</th><th>Punto vendita</th><th>Situazione</th><th></th></tr></thead><tbody>${report.issues.map(r=>`<tr><td class="nowrap">${dateIT(r.day)}</td><td>${esc(r.name)}</td><td>${r.status}</td><td><button data-missing-day="${r.day}" data-missing-store="${r.id}">Apri giornata</button> <button data-nonworking-day="${r.day}" data-nonworking-store="${r.id}">Non lavorativa</button></td></tr>`).join('')}</tbody></table></div></div>${skipped}`;
}

