import {missingDays,missingDaysHtml} from './missing-days.js?v=1';
import {defaultWorkday,shiftWorkday,previousEntryDay} from './workday.js?v=2';
import {accountAction,accountLabel,accountButtons,wireAccounts} from './accounts.js?v=5';
import {netDay,netPeriod,rateLabel} from './productivity.js?v=2';
import {timeSelect,quarterErrors,initializeTimeSelects} from './quarter-hours.js?v=4';
import {proposeDates,restoreDateModes} from './interval-dates.js?v=3';
import {teamPage} from './teams.js?v=7';
import {esc,isoToday,addDays,dateIT,duration,hours,validate,dayLabel} from './core.js?v=2';
const $=id=>document.getElementById(id);
const sb=window.supabase.createClient('https://eqtyfnluswalfassmlxd.supabase.co','sb_publishable_QFxWloxs6waJCTvV1jtuPQ_MI7K4foM',{auth:{storageKey:'nexus-pdv-pilot-session',persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
let me=null,page='foglio',day=defaultWorkday(),pdv=8,record=null,roster=[],dirty=false,correcting=false,correctionShiftDates=false,busy=false,epoch=0,pending=null;
const isAdmin=()=>me?.ruolo==='admin';
const canTeams=()=>!!me?.negozi_squadre?.length;
const storeName=()=>me?.negozi?.find(n=>n.id===pdv)?.nome||'Punto vendita';
const rateClass=value=>Number.isFinite(value)?(value>=60?'net-rate-good':'net-rate-low'):'net-rate-unavailable';
const stateBadge=s=>`<span class="badge ${s==='confermata'?'confermata':'bozza'}">${s==='confermata'?'Confermata · bloccata':'Da confermare'}</span>`;
function message(s,type='info'){const el=$('message');el.hidden=!s;el.className='callout '+(type==='error'?'error':type==='warn'?'warning':'');el.textContent=s;if(s)el.scrollIntoView({block:'nearest',behavior:'smooth'});}
function errorText(e){return e?.message||'Operazione non riuscita. Riprova senza chiudere la pagina.';}
async function api(op,data={},mutation=false){if(mutation&&!navigator.onLine)throw new Error('Connessione assente: i dati non sono stati salvati. Mantieni aperta la pagina e riprova.');const fingerprint=JSON.stringify([op,data]);let id=null;if(mutation){if(!pending||pending.fingerprint!==fingerprint)pending={fingerprint,id:crypto.randomUUID()};id=pending.id;}const {data:out,error}=await sb.rpc('nexus_portale_pdv',{p_op:op,p_data:data,p_request:id});if(error)throw error;if(mutation)pending=null;return out;}
async function action(fn){if(busy)return;busy=true;const buttons=[...document.querySelectorAll('button')];buttons.forEach(b=>{b.dataset.oldDisabled=b.disabled?'1':'0';b.disabled=true;});try{await fn();}catch(e){message(errorText(e),'error');}finally{busy=false;buttons.forEach(b=>{if(b.isConnected)b.disabled=b.dataset.oldDisabled==='1';delete b.dataset.oldDisabled;});}}
function closeModal(){$('modal').close();$('modal-content').replaceChildren();}
function modal(html){$('modal-content').innerHTML=html;$('modal').showModal();$('modal-content').querySelectorAll('[data-close]').forEach(b=>b.onclick=closeModal);}
function timestamp(s){return s?new Intl.DateTimeFormat('it-IT',{dateStyle:'short',timeStyle:'short',timeZone:'Europe/Rome'}).format(new Date(s)):'—';}
async function start(){try{me=await api('avvio');day=defaultWorkday(new Date(),me.decorrenza);if(!me.negozi?.length&&!canTeams())throw new Error('Nessun punto vendita assegnato. Contatta l’amministratore.');pdv=me.negozi?.[0]?.id||8;$('identity').textContent=me.email+' · '+(isAdmin()?'Amministratore':me.ruolo==='capo_area'?'Capo area':'Caposquadra');$('admin-nav').hidden=!isAdmin();$('teams-nav').hidden=!canTeams();document.querySelectorAll('[data-page="foglio"],[data-page="archivio"]').forEach(b=>b.hidden=!me.negozi?.length);$('management-link').hidden=!isAdmin();$('login').hidden=true;$('application').hidden=false;await navigate(me.negozi?.length?'foglio':'squadre',true);}catch(e){me=null;$('login').hidden=false;$('application').hidden=true;$('login-message').textContent=errorText(e);}}
$('login-form').onsubmit=async e=>{e.preventDefault();const b=e.target.querySelector('button');b.disabled=true;$('login-message').textContent='Accesso in corso…';try{const {error}=await sb.auth.signInWithPassword({email:$('email').value.trim().toLowerCase(),password:$('password').value});if(error)throw new Error('Accesso non riuscito. Controlla email e password.');$('password').value='';await start();}catch(e){$('login-message').textContent=errorText(e);}finally{b.disabled=false;}};
$('logout').onclick=async()=>{if(dirty&&!confirm('Ci sono modifiche non salvate. Uscire comunque?'))return;await sb.auth.signOut({scope:'local'});dirty=false;me=null;$('content').replaceChildren();$('application').hidden=true;$('login').hidden=false;$('login-message').textContent='';};
window.addEventListener('beforeunload',e=>{if(dirty){e.preventDefault();e.returnValue='';}});
window.addEventListener('offline',()=>message('Connessione assente. Non chiudere la pagina con modifiche non salvate.','warn'));
document.querySelectorAll('[data-page]').forEach(b=>b.onclick=()=>navigate(b.dataset.page));
async function navigate(next,force=false){if(busy)return;if(dirty&&!force&&!confirm('Lasciare questa pagina senza salvare le modifiche?'))return;if(correcting&&record){day=record.giorno;pdv=record.pdv;}dirty=false;page=next;correcting=false;message('');document.querySelectorAll('[data-page]').forEach(b=>b.classList.toggle('active',b.dataset.page===page));$('content').innerHTML='<div class="loading">Caricamento…</div>';const token=++epoch;try{if(page==='foglio')await loadDay(token);else if(page==='archivio')await archivePage(token);else if(page==='squadre'&&canTeams())await teamPage({me,api,modal,closeModal,action,message,isCurrent:()=>page==='squadre'&&token===epoch});else if(isAdmin())await adminPage(token);else throw new Error('Accesso non consentito');}catch(e){if(token===epoch){$('content').innerHTML='<div class="empty">Impossibile caricare questa sezione.</div>';message(errorText(e),'error');}}}
async function loadDay(token=++epoch){const out=await api('giornata',{pdv,giorno:day});if(token!==epoch)return;record=out.giornata;roster=out.squadra||[];correcting=false;correctionShiftDates=false;dirty=false;renderDay();}
function renderInterval(person,index,row=proposeDates(day,{})){
 const key=`dates-${person}-${index}`;
 return `<div class="interval" data-index="${index}" data-manual-start="${row.manualStart?'1':'0'}" data-manual-end="${row.manualEnd?'1':'0'}"><div class="interval-title"><span>${index===0?'PRIMO INTERVALLO':'SECONDO INTERVALLO · DOPO LA PAUSA'}</span>${index===1?'<button type="button" data-remove>Rimuovi intervallo</button>':''}</div><div class="time-grid"><label>Ora entrata${timeSelect('at',row.at)}</label><label>Ora uscita${timeSelect('bt',row.bt)}</label></div><p class="date-note" data-date-note aria-live="polite"></p><details class="date-correction"><summary>Correggi giorno</summary><div class="date-controls">${index===0?`<label class="next-day"><input type="checkbox" data-next-start ${row.ad===addDays(day,1)?'checked':''}>Ingresso il giorno successivo · ${dateIT(addDays(day,1))}</label>`:''}<div class="date-grid" id="${key}"><label>Data entrata<input type="date" data-part="ad" value="${esc(row.ad||'')}"></label><label>Data uscita<input type="date" data-part="bd" value="${esc(row.bd||'')}"></label></div><button type="button" data-auto-dates>Ripristina giorni automatici</button><p class="small muted">La giornata lavorativa resta il ${dateIT(day)}.</p></div></details></div>`;
}
function personCard(p,r){return `<article class="person" data-person="${p.id}" data-name="${esc(p.nome)}"><div class="person-head"><label><input type="checkbox" data-present ${r?'checked':''}>${esc(p.nome)}${roster.some(x=>x.id===p.id)?'':' <span class="small muted">· solo questa giornata</span>'}</label><span class="person-total" data-total>${r?hours(duration(r.intervalli).total):'Non inserito'}</span></div><div data-person-body ${r?'':'hidden'}><div data-intervals>${restoreDateModes(day,r?.intervalli||[{}]).map((row,i)=>renderInterval(p.id,i,row)).join('')}</div><button type="button" class="add-interval" data-add ${r?.intervalli.length===2?'hidden':''}>Aggiungi secondo intervallo / pausa</button></div></article>`;}
function collect(){const righe=[];document.querySelectorAll('[data-person]').forEach(card=>{if(!card.querySelector('[data-present]').checked)return;const intervalli=[...card.querySelectorAll('.interval')].map(el=>{const get=k=>el.querySelector(`[data-part="${k}"]`).value;return {inizio:get('at')&&get('ad')?get('ad')+'T'+get('at'):'',fine:get('bt')&&get('bd')?get('bd')+'T'+get('bt'):''};});righe.push({persona:Number(card.dataset.person),nome:card.dataset.name,intervalli});});const c=$('colli')?.value??'';return{colli:c===''?null:Number(c),allineamento:$('allin')?.value===''?null:$('allin').value==='si',note:$('notes')?.value||'',ore_economia:me.puo_gestire_economia&&$('economy-hours')?Number($('economy-hours').value.replace(',','.')):Number(record?.dati?.ore_economia||0),righe};}
function updateTotals(){const d=collect();let min=0;document.querySelectorAll('[data-person]').forEach(card=>{const r=d.righe.find(r=>r.persona===Number(card.dataset.person));const du=r?duration(r.intervalli):null;card.querySelector('[data-total]').textContent=!du?'Non inserito':hours(du.total)+(du.complete?'':' · incompleto');if(du)min+=du.total;card.querySelectorAll('.interval').forEach(el=>{const ad=el.querySelector('[data-part=ad]').value,bd=el.querySelector('[data-part=bd]').value;el.querySelector('[data-date-note]').textContent='Entrata '+dayLabel(ad,day)+' · Uscita '+dayLabel(bd,day)+(el.dataset.manualStart==='1'||el.dataset.manualEnd==='1'?' · giorni personalizzati':' · automatici');});});$('person-count').textContent=document.querySelectorAll('[data-person]').length+' persone nel foglio';$('stat-hours').textContent=hours(min);$('stat-persons').textContent=d.righe.length;$('stat-colli').textContent=d.colli===null?'—':d.colli.toLocaleString('it-IT');updateWorkdayWarning(d);const net=netDay({...d,minuti:min,completo:d.righe.every(r=>duration(r.intervalli).complete),ore_allineamento:Number(me.negozi.find(n=>n.id===pdv)?.ore_allineamento||0)});if($('economy-net-preview'))$('economy-net-preview').textContent=net.netHours===null?'Completa i dati per calcolare le ore nette.':'Ore nette di lavorazione: '+hours(net.netHours*60)+' · colli/ora netta: '+rateLabel(net.rate); }
function updateWorkdayWarning(d){
 const el=$('workday-warning');if(!el)return;
 const target=previousEntryDay(d,day);el.hidden=!target;
 el.textContent=target?'Gli ingressi sono del '+dateIT(target)+', ma hai selezionato la giornata del '+dateIT(day)+'. Prima della conferma ti verrà proposta la giornata corretta, mantenendo gli orari.':'';
}
function changed(){dirty=true;$('save-status').textContent='Modifiche da confermare';updateTotals();}
function wirePeople(){document.querySelectorAll('[data-person]').forEach(card=>{card.querySelector('[data-present]').onchange=e=>{card.querySelector('[data-person-body]').hidden=!e.target.checked;changed();};card.querySelector('[data-add]').onclick=()=>{const box=card.querySelector('[data-intervals]');box.insertAdjacentHTML('beforeend',renderInterval(card.dataset.person,1));card.querySelector('[data-add]').hidden=true;wireIntervals(card);changed();};wireIntervals(card);});}
function syncIntervalDates(card){
 let previous=null;
 card.querySelectorAll('.interval').forEach(row=>{
  const get=k=>row.querySelector(`[data-part=${k}]`);
  const resolved=proposeDates(day,{at:get('at').value,bt:get('bt').value,ad:get('ad').value,bd:get('bd').value,manualStart:row.dataset.manualStart==='1',manualEnd:row.dataset.manualEnd==='1'},previous);
  get('ad').value=resolved.ad;get('bd').value=resolved.bd;
  const next=row.querySelector('[data-next-start]');if(next)next.checked=resolved.ad===addDays(day,1);
  previous=resolved;
 });
}
function wireIntervals(card){
 initializeTimeSelects(card);
 card.querySelectorAll('[data-remove]').forEach(b=>b.onclick=()=>{b.closest('.interval').remove();card.querySelector('[data-add]').hidden=false;changed();});
 card.querySelectorAll('.interval').forEach(row=>{
  row.querySelectorAll('[data-part]').forEach(input=>input.onchange=()=>{
   if(input.dataset.part==='ad')row.dataset.manualStart='1';
   if(input.dataset.part==='bd')row.dataset.manualEnd='1';
   syncIntervalDates(card);changed();
  });
  const next=row.querySelector('[data-next-start]');if(next)next.onchange=()=>{
   row.dataset.manualStart=next.checked?'1':'0';row.dataset.manualEnd='0';
   row.querySelector('[data-part=ad]').value=next.checked?addDays(day,1):day;
   syncIntervalDates(card);changed();
  };
  row.querySelector('[data-auto-dates]').onclick=()=>{
   row.dataset.manualStart='0';row.dataset.manualEnd='0';syncIntervalDates(card);changed();
  };
 });
 syncIntervalDates(card);
}
function renderDay(draft=null){const locked=record?.stato==='confermata'&&!correcting;const d=draft||record?.dati||{righe:[],colli:null,allineamento:null,note:''};const people=locked?[]:[...roster];for(const r of d.righe||[])if(!people.some(p=>p.id===r.persona))people.push({id:r.persona,nome:r.nome});$('content').innerHTML=`<div class="page-head"><div><p class="eyebrow" style="color:var(--green)">${esc(storeName())} · FOGLIO GIORNALIERO</p><h1>La giornata della squadra</h1><p class="muted">Tutte le ore della lavorazione restano sulla giornata selezionata.</p></div>${record?stateBadge(record.stato):'<span class="badge bozza">Da compilare</span>'}</div><div class="card filters"><label>${correcting?'Nuovo punto vendita':'Punto vendita'}<select id="store">${me.negozi.map(n=>`<option value="${n.id}" ${n.id===pdv?'selected':''}>${esc(n.nome)}</option>`).join('')}</select></label><label>${correcting?'Nuova giornata lavorativa':'Giornata lavorativa'}<input id="day" type="date" value="${day}" min="2026-12-01" max="2027-12-31"></label><button id="open-day" ${correcting?'hidden':''}>Apri giornata</button><span class="muted small">${correcting?'Puoi correggere negozio e giornata mantenendo le date effettive degli orari. Scegli sotto se vuoi spostare anche quelle.':'Fino alle 05:00 (ora italiana) viene proposta la giornata precedente. Controlla la data prima di compilare.'}</span></div>${locked&&previousEntryDay(d,record.giorno)?`<div class="callout warning" style="margin-bottom:1rem"><strong>Controlla la giornata lavorativa</strong><p>Gli ingressi sono del ${dateIT(previousEntryDay(d,record.giorno))}, mentre il foglio è registrato sul ${dateIT(record.giorno)}. Se il turno appartiene al giorno di ingresso, correggi solo la giornata: le date di entrata e uscita devono restare invariate.</p>${isAdmin()&&previousEntryDay(d,record.giorno)>='2026-12-01'?`<button id="fix-workday">Correggi solo la giornata al ${dateIT(previousEntryDay(d,record.giorno))}</button>`:'<p>Chiedi la correzione all’amministratore.</p>'}</div>`:''}${locked?'<div class="callout" style="margin-bottom:1rem"><strong>Giornata confermata e bloccata.</strong><p>Per modificare i dati, chiedi all’amministratore di correggere o riaprire la giornata.</p></div>':''}${correcting?'<div class="callout warning" style="margin-bottom:1rem"><strong>Correzione amministrativa</strong><p>Modifica negozio e giornata nei campi in alto. Controlla il riepilogo: la conferma richiede un motivo, conserva la versione precedente e aggiorna il gestionale.</p></div>':''}${record?.conferma&&record.stato==='bozza'?'<div class="callout warning" style="margin-bottom:1rem">Giornata riaperta: le modifiche richiedono una nuova conferma. Nel gestionale resta l’ultima conferma finché non confermi nuovamente.</div>':''}${correcting?`<div class="card filters"><label>Date di entrata e uscita<select id="correction-date-mode"><option value="keep" ${!correctionShiftDates?'selected':''}>Cambia solo la giornata · orari invariati</option><option value="shift" ${correctionShiftDates?'selected':''}>Sposta anche le date degli orari</option></select></label><p class="small muted">Se l’entrata è il 1° e l’uscita il 2, ma devi correggere solo la giornata lavorativa sul 1°, scegli “Cambia solo la giornata · orari invariati”. Sposta anche le date degli orari soltanto se sono sbagliate.</p></div>`:''}<div id="workday-warning" class="callout warning" role="status" style="margin-bottom:1rem" hidden></div><div class="stats"><div class="stat"><span>Persone inserite</span><strong id="stat-persons">0</strong></div><div class="stat"><span>Ore della squadra</span><strong id="stat-hours">0h 00</strong></div><div class="stat"><span>Colli lavorati</span><strong id="stat-colli">—</strong></div></div><div class="layout"><section class="card"><div class="card-title"><h2>Presenze</h2><span class="muted small" id="person-count">${people.length} persone nel foglio</span></div><p class="card-sub">Seleziona chi ha lavorato e scegli gli orari al quarto d’ora (:00, :15, :30, :45). Controlla il giorno indicato sotto ogni intervallo; usa “Correggi giorno” solo quando serve.</p><div id="people">${people.map(p=>personCard(p,(d.righe||[]).find(r=>r.persona===p.id))).join('')||'<div class="empty">Nessuna persona inserita nel foglio.</div>'}</div>${!locked?'<button id="add-day-person" class="add-interval">Aggiungi persona per questa giornata</button><p class="card-sub">Puoi scegliere qualsiasi persona attiva della rete. L’aggiunta vale solo per questa giornata e non cambia la squadra abituale.</p>':''}</section><aside class="card summary-card"><h2>Produzione e note</h2><div class="stack"><label>Colli lavorati<input id="colli" type="number" min="0" max="9999999" step="1" inputmode="numeric" value="${d.colli??''}" placeholder="Da compilare"></label><label>Allineamento<select id="allin"><option value="">Da compilare</option><option value="si" ${d.allineamento===true?'selected':''}>Sì</option><option value="no" ${d.allineamento===false?'selected':''}>No</option></select></label>${me.puo_gestire_economia?`<label>Ore di economia · totale squadra<input id="economy-hours" type="number" min="0" step="0.01" inputmode="decimal" value="${Number(d.ore_economia||0)}"></label>`:`<div class="small"><strong>Ore di economia: ${hours(Number(d.ore_economia||0)*60)}</strong><p class="help">Gestite da Carlo Sartori e Filippo Palermo.</p></div>`}<p id="economy-net-preview" class="small" aria-live="polite"></p><label>Note operative<textarea id="notes" maxlength="2000" placeholder="Eventuali indicazioni sulla giornata">${esc(d.note)}</textarea></label></div><p class="help">Zero colli e “No” sono dati compilati. Un campo vuoto resta da completare.</p>${!locked?'<p class="help">Completa il foglio, controlla il riepilogo e conferma: i dati vengono salvati soltanto alla conferma.</p>':''}<div class="actions column">${!locked?`<button class="primary" id="review">${correcting?'Riepiloga correzione':'Riepilogo e conferma'}</button>${correcting?'<button id="cancel-correction">Annulla correzione</button>':''}`:isAdmin()?'<button id="correct">Correggi come amministratore</button><button id="unlock">Sblocca giornata</button>':''}${isAdmin()&&record?'<button id="delete-day" style="color:#b42318;border-color:#b42318">Elimina giornata</button>':''}${isAdmin()?'<button id="history">Storico operazioni</button>':''}</div><div class="status-line" id="save-status">${record?'Ultimo salvataggio: '+timestamp(record.aggiornato_il):'I dati vengono salvati alla conferma della giornata.'}</div></aside></div>`;
 if($('add-day-person'))$('add-day-person').onclick=()=>action(addDayPerson);
 wirePeople();['colli','allin','notes','economy-hours'].forEach(id=>{if($(id))$(id).oninput=changed;});updateTotals();if(locked)document.querySelectorAll('#people input,#people select,#people button,#colli,#allin,#notes,#economy-hours').forEach(el=>el.disabled=true);
 $('open-day').onclick=()=>action(async()=>{if(dirty&&!confirm('Aprire un’altra giornata senza salvare?'))return;day=$('day').value;pdv=Number($('store').value);await loadDay();message('');});
 if(correcting){$('day').onchange=changeCorrectionDay;$('store').onchange=changeCorrectionStore;$('correction-date-mode').onchange=changeCorrectionDateMode;}
 if($('review'))$('review').onclick=review;
 if($('fix-workday'))$('fix-workday').onclick=correctWorkingDayOnly;
 if($('delete-day'))$('delete-day').onclick=deleteDay;
 if($('correct'))$('correct').onclick=()=>{correcting=true;correctionShiftDates=false;renderDay();};if($('cancel-correction'))$('cancel-correction').onclick=()=>{if(dirty&&!confirm('Annullare le modifiche?'))return;day=record.giorno;pdv=record.pdv;correcting=false;correctionShiftDates=false;dirty=false;renderDay();};
 if($('unlock'))$('unlock').onclick=unlock;if($('history'))$('history').onclick=()=>action(history);
}
function correctWorkingDayOnly(){
 if(!isAdmin()||!record||record.stato!=='confermata'||correcting)return;
 const target=previousEntryDay(record.dati,record.giorno);
 if(!target||target<'2026-12-01')return;
 correcting=true;correctionShiftDates=false;pdv=record.pdv;day=target;
 renderDay();changed();review();
}
function changeCorrectionDay(){
 if(!correcting||!isAdmin()||!record)return;
 const next=$('day').value;
 try{
  if(!next||next<'2026-12-01'||next>'2027-12-31')throw new Error('Scegli una data dal 1° dicembre 2026 al 31 dicembre 2027.');
  if(next===day)return;
  const draft=correctionShiftDates?shiftWorkday(collect(),day,next):collect();
  day=next;renderDay(draft);changed();
  message('Spostamento da '+dateIT(record.giorno)+' a '+dateIT(day)+': controlla il riepilogo e conferma la correzione.');
 }catch(e){$('day').value=day;message(errorText(e),'error');}
}
function changeCorrectionStore(){
 if(!correcting||!isAdmin()||!record)return;
 const next=Number($('store').value);
 if(!me.negozi.some(n=>n.id===next)){$('store').value=String(pdv);message('Scegli un negozio autorizzato.','error');return;}
 if(next===pdv)return;
 const draft=collect();pdv=next;renderDay(draft);changed();
 message('Negozio di destinazione: '+storeName()+'. Controlla il riepilogo e conferma la correzione.');
}
function changeCorrectionDateMode(){
 if(!correcting||!isAdmin()||!record)return;
 const shift=$('correction-date-mode').value==='shift';
 if(shift===correctionShiftDates)return;
 const draft=shift?shiftWorkday(collect(),record.giorno,day):shiftWorkday(collect(),day,record.giorno);
 correctionShiftDates=shift;renderDay(draft);changed();
 message(shift?'Date effettive spostate insieme alla giornata. Controlla il riepilogo.':'Date effettive mantenute rispetto alla giornata originaria. Controlla il riepilogo.');
}
async function save(op,motivo='',captured=null){
 if(!['conferma','correggi'].includes(op))throw new Error('Usa il riepilogo per confermare la giornata.');
 const values=captured||collect(),errors=quarterErrors(values);
 if(errors.length)throw new Error(errors.join(' '));
 const suggested=previousEntryDay(values,day);if(suggested)throw new Error('Se gli orari sono corretti, scegli la giornata del '+dateIT(suggested)+' senza spostare entrate e uscite.');
 const previousPdv=record?.pdv;
 const data={pdv:op==='correggi'?previousPdv:pdv,giorno:op==='correggi'?record.giorno:day,giornata_id:record?.id||null,
  nuovo_pdv:op==='correggi'?pdv:undefined,nuovo_giorno:op==='correggi'?day:undefined,revisione:record?.revisione||0,dati:values,motivo};
 record=await api(op,data,true);pdv=record.pdv;day=record.giorno;dirty=false;correcting=false;correctionShiftDates=false;
 if(previousPdv!==pdv){
  roster=[];
  try{const current=await api('giornata',{pdv,giorno:day});roster=current.squadra||[];}catch{}
 }
 renderDay();
 message(op==='correggi'?'Correzione registrata: '+storeName()+' · '+dateIT(day)+'. Gestionale aggiornato e giornata bloccata.':'Giornata confermata e trasferita al gestionale.');
}
function recap(d){const min=d.righe.reduce((s,r)=>s+duration(r.intervalli).total,0);return `<div class="modal-summary"><div><span>Persone</span><strong>${d.righe.length}</strong></div><div><span>Ore totali</span><strong>${hours(min)}</strong></div><div><span>Economia</span><strong>${hours(Number(d.ore_economia||0)*60)}</strong></div><div><span>Colli · allineamento</span><strong>${d.colli??'—'} · ${d.allineamento===true?'Sì':d.allineamento===false?'No':'—'}</strong></div></div><div class="table-wrap"><table><thead><tr><th>Persona</th><th>Intervalli effettivi</th><th>Ore</th></tr></thead><tbody>${d.righe.map(r=>`<tr><td>${esc(r.nome)}</td><td>${r.intervalli.map(s=>`<p>${dateIT(s.inizio.slice(0,10))} ${esc(s.inizio.slice(11))}<br>${dateIT(s.fine.slice(0,10))} ${esc(s.fine.slice(11))}</p>`).join('')}</td><td class="nowrap">${hours(duration(r.intervalli).total)}</td></tr>`).join('')}</tbody></table></div>${d.note?`<p class="small" style="white-space:pre-wrap;margin-top:1rem"><strong>Note:</strong> ${esc(d.note)}</p>`:''}`;}
function resolveWorkdayBeforeReview(d,target){
 const canRelabel=(!record||correcting)&&target>='2026-12-01';
 modal(`<h2>Controlla la giornata prima di confermare</h2><p>Gli ingressi sono del <strong>${dateIT(target)}</strong>, mentre la giornata selezionata è il <strong>${dateIT(day)}</strong>.</p><p>Se gli orari sono corretti, usa la giornata del ${dateIT(target)}: entrate, uscite e ore resteranno identiche.</p>${!canRelabel?'<p>La giornata è già salvata o fuori dal periodo operativo. Chiedi all’amministratore di correggerla; nessun dato è stato spostato.</p>':''}<p id="modal-error" role="alert"></p><div class="modal-actions"><button data-close>Torna agli orari</button>${canRelabel?`<button id="use-entry-day" class="primary">Usa il ${dateIT(target)} e continua</button>`:''}</div>`);
 if(canRelabel)$('use-entry-day').onclick=()=>action(async()=>{
  try{
   const destination=await api('giornata',{pdv,giorno:target});
   if(destination.giornata&&destination.giornata.id!==record?.id)throw new Error('Esiste già una giornata per questo negozio il '+dateIT(target)+'. Nessun dato è stato spostato: torna al foglio e chiedi all’amministratore di verificare.');
   day=target;correctionShiftDates=false;
   if(!record)roster=destination.squadra||[];
   closeModal();renderDay(d);changed();review();
  }catch(e){$('modal-error').textContent=errorText(e);throw e;}
 });
}
function review(){const d=collect(),suggested=previousEntryDay(d,day);if(suggested){resolveWorkdayBeforeReview(d,suggested);return;}const errors=[...validate(d),...quarterErrors(d)];const gross=d.righe.reduce((sum,r)=>sum+duration(r.intervalli).total,0)/60;const alignment=d.allineamento?Number(me.negozi.find(n=>n.id===pdv)?.ore_allineamento||0):0;if(Number(d.ore_economia||0)>Math.max(0,gross-alignment))errors.push('Le ore di economia superano le ore disponibili dopo l’allineamento.');if(errors.length){message(errors.join(' '),'error');return;}modal(`<p class="eyebrow" style="color:var(--green)">${esc(storeName())} · ${dateIT(day)}</p><h2>${correcting?'Conferma la correzione':'Controlla la giornata'}</h2>${correcting&&(record.giorno!==day||record.pdv!==pdv)?`<div class="callout warning"><p><strong>Da:</strong> ${esc(me.negozi.find(n=>n.id===record.pdv)?.nome||String(record.pdv))} · ${dateIT(record.giorno)}</p><p><strong>A:</strong> ${esc(storeName())} · ${dateIT(day)}</p><p>${correctionShiftDates?'ATTENZIONE: stai spostando anche le date di entrata e uscita. Se gli orari sono già corretti, torna al foglio e scegli “Cambia solo la giornata · orari invariati”.':'Le date effettive di entrata e uscita vengono mantenute.'} Controlla gli intervalli qui sotto. Se negozio e data di destinazione sono già occupati, nessun dato verrà sovrascritto.</p></div>`:''}<p class="muted">Verifica le date effettive: la conferma trasferisce ore e colli al gestionale e blocca il foglio.</p>${recap(d)}${correcting?'<label style="margin-top:1rem">Motivo della correzione<textarea id="correction-reason" maxlength="1000" required></textarea></label>':''}<div class="callout warning" style="margin-top:1rem">Dopo la conferma, soltanto l’amministratore potrà correggere o riaprire questa giornata.</div><p id="modal-error" class="small" role="alert"></p><div class="modal-actions"><button data-close>Torna al foglio</button><button id="confirm-final" class="primary">${correcting?'Conferma correzione':'Conferma e blocca giornata'}</button></div>`);$('confirm-final').onclick=async()=>{const reason=$('correction-reason')?.value.trim()||'';if(correcting&&!reason){$('modal-error').textContent='Specifica il motivo della correzione.';return;}await action(async()=>{try{await save(correcting?'correggi':'conferma',reason,d);closeModal();}catch(e){$('modal-error').textContent=errorText(e);throw e;}});};}
function deleteDay(){
 if(!isAdmin()||!record)return;
 const target={giornata_id:record.id,pdv:record.pdv,giorno:record.giorno,revisione:record.revisione};
 const name=me.negozi.find(n=>n.id===target.pdv)?.nome||String(target.pdv);
 modal(`<h2>Elimina giornata</h2><p><strong>${esc(name)} · ${dateIT(target.giorno)}</strong></p><div class="callout warning"><p>Eliminerai l’intera giornata, tutte le presenze e i colli collegati anche dal gestionale. L’operazione resterà nello storico con i valori precedenti e il motivo.</p>${dirty?'<p>Le modifiche non confermate verranno scartate. Si elimina la giornata originale indicata qui sopra.</p>':''}</div>${recap(record.dati)}<label style="margin-top:1rem">Motivo dell’eliminazione<textarea id="delete-reason" maxlength="1000" required></textarea></label><label style="display:flex;align-items:flex-start;gap:.6rem;margin-top:1rem"><input type="checkbox" id="delete-consent" style="width:auto;margin-top:.25rem">Confermo di eliminare questa giornata e i dati collegati nel gestionale.</label><p id="modal-error" role="alert"></p><div class="modal-actions"><button data-close>Annulla</button><button id="delete-final" style="background:#b42318;color:white;border-color:#b42318">Elimina definitivamente</button></div>`);
 $('delete-final').onclick=async()=>{
  const reason=$('delete-reason').value.trim();
  if(!reason){$('modal-error').textContent='Specifica il motivo dell’eliminazione.';return;}
  if(!$('delete-consent').checked){$('modal-error').textContent='Seleziona la conferma di eliminazione.';return;}
  await action(async()=>{
   try{
    await api('elimina',{...target,motivo:reason,conferma_eliminazione:true},true);
    pdv=target.pdv;day=target.giorno;record=null;dirty=false;correcting=false;correctionShiftDates=false;
    closeModal();renderDay();message('Giornata eliminata: '+name+' · '+dateIT(day)+'. Presenze e colli rimossi anche dal gestionale.');
   }catch(e){$('modal-error').textContent=errorText(e);throw e;}
  });
 };
}
function unlock(){modal(`<h2>Sblocca la giornata</h2><p>${esc(storeName())} · ${dateIT(day)}. Sarà necessaria una nuova conferma.</p><label>Motivo dello sblocco<textarea id="unlock-reason" maxlength="1000"></textarea></label><p id="modal-error" role="alert"></p><div class="modal-actions"><button data-close>Annulla</button><button id="unlock-final" class="primary">Sblocca</button></div>`);$('unlock-final').onclick=()=>action(async()=>{const reason=$('unlock-reason').value.trim();if(!reason){$('modal-error').textContent='Specifica il motivo.';return;}try{record=await api('sblocca',{pdv,giorno:day,revisione:record.revisione,motivo:reason},true);closeModal();renderDay();message('Giornata sbloccata. Dopo le correzioni serve una nuova conferma.');}catch(e){$('modal-error').textContent=errorText(e);throw e;}});}
async function history(){const historyDay=correcting?record.giorno:day;const historyPdv=correcting?record.pdv:pdv;const rows=await api('audit',{pdv:historyPdv,giorno:historyDay});const labels={salva:'Salvataggio precedente',conferma:'Giornata confermata',sblocca:'Giornata sbloccata',correggi:'Correzione amministrativa',elimina:'Giornata eliminata'};modal(`<h2>Storico della giornata</h2><p class="muted">${esc(me.negozi.find(n=>n.id===historyPdv)?.nome||String(historyPdv))} · ${dateIT(historyDay)}</p>${rows.map(r=>`<div class="audit-item"><strong>${esc(labels[r.operazione]||r.operazione)}</strong><div class="audit-meta">${timestamp(r.istante)} · ${esc(r.email)}</div>${r.prima?.pdv&&r.dopo?.pdv&&r.prima.pdv!==r.dopo.pdv?`<p><strong>Negozio corretto: ${esc(me.negozi.find(n=>n.id===r.prima.pdv)?.nome||String(r.prima.pdv))} → ${esc(me.negozi.find(n=>n.id===r.dopo.pdv)?.nome||String(r.dopo.pdv))}</strong></p>`:''}${r.prima?.giorno&&r.dopo?.giorno&&r.prima.giorno!==r.dopo.giorno?`<p><strong>Giornata spostata: ${dateIT(r.prima.giorno)} → ${dateIT(r.dopo.giorno)}</strong></p>`:''}${r.motivo?`<p>Motivo: ${esc(r.motivo)}</p>`:''}${r.prima?.dati?`<details><summary>Valori precedenti</summary>${recap(r.prima.dati)}</details>`:''}${r.dopo?.dati?`<details><summary>Valori registrati</summary>${recap(r.dopo.dati)}</details>`:''}</div>`).join('')||'<p>Nessuna operazione.</p>'}<div class="modal-actions"><button data-close>Chiudi</button></div>`);}
async function archivePage(token){
 if(token!==epoch)return;
 const month=day.slice(0,7),multi=isAdmin();let request=0;
 $('content').innerHTML=`<div class="page-head"><div><h1>Archivio delle giornate</h1><p class="muted" id="archive-store-label">${esc(storeName())} · giornate registrate</p></div></div><div class="card filters">${multi?`<details style="flex:1;min-width:240px"><summary id="archive-selection-label">Tutti i punti vendita (${me.negozi.length})</summary><div style="display:flex;gap:.5rem;margin:.75rem 0"><button type="button" id="archive-all">Tutti</button><button type="button" id="archive-none">Nessuno</button></div><div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:.5rem">${me.negozi.map(n=>`<label style="display:flex;gap:.5rem;align-items:center"><input type="checkbox" data-archive-store="${n.id}" checked style="width:auto">${esc(n.nome)}</label>`).join('')}</div></details>`:`<label>Punto vendita<select id="archive-store">${me.negozi.map(n=>`<option value="${n.id}" ${n.id===pdv?'selected':''}>${esc(n.nome)}</option>`).join('')}</select></label>`}<label>Dal<input id="archive-from" type="date" value="${month}-01"></label><label>Al<input id="archive-to" type="date" value="${day}"></label><button id="archive-filter" class="primary">Mostra giornate</button></div>${multi?'<section id="archive-missing" aria-live="polite"></section>':''}<section id="archive-summary" aria-live="polite"></section><div id="archive-list" class="card"></div><p class="small muted">L’archivio mostra le giornate registrate nel periodo selezionato.</p>`;
 const load=async()=>{
  const from=$('archive-from').value,to=$('archive-to').value;
  const ids=multi?[...document.querySelectorAll('[data-archive-store]:checked')].map(e=>Number(e.dataset.archiveStore)):[Number($('archive-store').value)];
  const selectedStores=me.negozi.filter(n=>ids.includes(n.id));
  if(!selectedStores.length||selectedStores.length!==new Set(ids).size)throw new Error('Seleziona almeno un punto vendita autorizzato.');
  const selectionLabel=selectedStores.length===me.negozi.length&&multi?'Tutti i punti vendita ('+selectedStores.length+')':selectedStores.map(n=>n.nome).join(', ');
  if(!from||!to||from>to)throw new Error('Controlla il periodo.');
  const ticket=++request;if(multi)$('archive-missing').replaceChildren();$('archive-store-label').textContent=selectionLabel+' · giornate registrate';$('archive-summary').replaceChildren();$('archive-list').innerHTML='<div class="loading">Caricamento…</div>';
  let rows;
  try{rows=(await Promise.all(selectedStores.map(async n=>(await api('archivio',{pdv:n.id,dal:from,al:to})).map(r=>({...r,pdv:n.id,negozio:n.nome}))))).flat();rows.sort((a,b)=>b.giorno.localeCompare(a.giorno)||a.negozio.localeCompare(b.negozio,'it'));}
  catch(e){if(page==='archivio'&&token===epoch&&ticket===request)$('archive-list').innerHTML='<p class="empty">Impossibile caricare le giornate. Riprova.</p>';throw e;}
  if(page!=='archivio'||token!==epoch||ticket!==request)return;
  if(multi){
   $('archive-missing').innerHTML=missingDaysHtml(missingDays({stores:selectedStores,rows,from,to,firstDay:me.decorrenza||'2026-12-01'}));
   document.querySelectorAll('[data-missing-day]').forEach(b=>b.onclick=()=>{pdv=Number(b.dataset.missingStore);day=b.dataset.missingDay;navigate('foglio');});
  }
  const total=netPeriod(rows),count=rows.length;
  const note=!count?'Nessuna giornata nel periodo.':total.incomplete?`${total.incomplete} ${total.incomplete===1?'giornata da completare':'giornate da completare'}: completa orari, colli e allineamento per calcolare la media di tutte le righe.`:total.netHours===0?'Ore nette pari a zero: media non calcolabile.':`Calcolata su ${count} ${count===1?'giornata visualizzata':'giornate visualizzate'}.`;
  $('archive-summary').innerHTML=`<div class="card"><h2>Media netta del periodo</h2><p class="small muted">${dateIT(from)} – ${dateIT(to)}</p><div class="stats"><div class="stat"><span>Colli totali</span><strong id="archive-total-colli">${total.parcels===null?'—':total.parcels.toLocaleString('it-IT')}</strong></div><div class="stat"><span>Ore nette</span><strong id="archive-total-hours">${total.netHours===null?'—':hours(total.netHours*60)}</strong></div><div class="stat"><span>Colli/ora netta</span><strong id="archive-net-rate" class="${rateClass(total.rate)}">${rateLabel(total.rate)}</strong></div></div><p class="small" id="archive-calculation-note">${note}</p>${total.drafts?`<p class="small warning">Include ${total.drafts} ${total.drafts===1?'giornata da confermare':'giornate da confermare'}: dati provvisori.</p>`:''}<p class="small muted">Colli totali ÷ ore nette totali (ore della squadra meno allineamento ed economia), con lo stesso criterio del premio produttività. Le ore oltre mezzanotte restano nella giornata lavorativa.</p></div>`;
  $('archive-list').innerHTML=rows.length?`<div class="table-wrap"><table><thead><tr><th>Giornata</th><th>Punto vendita</th><th>Ore totali</th><th>Allineamento</th><th>Economia</th><th>Ore nette</th><th>Colli</th><th>Media netta<br>colli/ora</th><th></th></tr></thead><tbody>${rows.map(r=>{const net=netDay(r);return `<tr><td>${dateIT(r.giorno)}</td><td>${esc(r.negozio)}</td><td class="nowrap">${hours(r.minuti)}</td><td>${typeof r.allineamento!=='boolean'?'Da compilare':r.allineamento?'Sì':'No'}</td><td>${hours(Number(r.ore_economia||0)*60)}</td><td class="nowrap">${net.netHours===null?'—':hours(net.netHours*60)}</td><td>${r.colli??'Da compilare'}</td><td data-net-rate="${r.pdv}-${r.giorno}"><strong class="${rateClass(net.rate)}">${rateLabel(net.rate)}</strong>${!net.complete?'<p>Da completare</p>':net.netHours===0?'<p>Ore nette pari a zero</p>':''}</td><td><button data-open="${r.giorno}" data-open-store="${r.pdv}">Apri</button></td></tr>`;}).join('')}</tbody></table></div>`:'<div class="empty">Nessuna giornata creata nel periodo.</div>';
  document.querySelectorAll('[data-open]').forEach(b=>b.onclick=()=>{pdv=Number(b.dataset.openStore);day=b.dataset.open;navigate('foglio');});
 };
 const invalidate=()=>{
  request++;$('archive-summary').replaceChildren();if(multi)$('archive-missing').replaceChildren();
  if(multi){const count=document.querySelectorAll('[data-archive-store]:checked').length;$('archive-selection-label').textContent=count===me.negozi.length?'Tutti i punti vendita ('+count+')':count+' punti vendita selezionati';}
  $('archive-store-label').textContent='Seleziona punto vendita e periodo, poi premi “Mostra giornate”.';
  $('archive-list').innerHTML='<div class="empty">Filtri modificati. Premi “Mostra giornate” per aggiornare l’archivio.</div>';
 };
 ['archive-from','archive-to'].forEach(id=>$(id).onchange=invalidate);
 if(multi){
  document.querySelectorAll('[data-archive-store]').forEach(e=>e.onchange=invalidate);
  $('archive-all').onclick=()=>{document.querySelectorAll('[data-archive-store]').forEach(e=>e.checked=true);invalidate();};
  $('archive-none').onclick=()=>{document.querySelectorAll('[data-archive-store]').forEach(e=>e.checked=false);invalidate();};
 }else $('archive-store').onchange=invalidate;
 $('archive-filter').onclick=()=>action(load);await load();
}
async function addDayPerson(){
 const people=await api('persone');const present=new Set([...document.querySelectorAll('[data-person]')].map(e=>Number(e.dataset.person)));
 const available=people.filter(p=>p.attivo===true&&!present.has(p.id));let selected=null;
 modal(`<h2>Aggiungi persona per questa giornata</h2><p class="muted">${esc(storeName())} · ${dateIT(day)}. Scegli una persona attiva della rete; la squadra abituale non verrà modificata.</p><label>Cerca nella rete<input id="helper-search" type="search" placeholder="Nome o cognome" autocomplete="off"></label><p id="helper-count" class="small muted" aria-live="polite"></p><div id="helper-list" role="radiogroup" aria-label="Persone attive disponibili"></div><p id="helper-error" role="alert"></p><div class="modal-actions"><button data-close>Annulla</button><button id="helper-add" class="primary" disabled>Aggiungi al foglio</button></div>`);
 const render=()=>{
  const q=$('helper-search').value.trim().toLocaleLowerCase('it');const filtered=available.filter(p=>p.nome.toLocaleLowerCase('it').includes(q));
  if(!filtered.some(p=>p.id===selected))selected=null;
  $('helper-list').innerHTML=filtered.map(p=>`<label class="helper-choice"><input type="radio" name="helper-person" value="${p.id}" ${p.id===selected?'checked':''}><span>${esc(p.nome)}</span></label>`).join('')||`<p class="empty">${available.length?'Nessuna persona trovata. Prova un altro nome.':'Nessuna persona attiva da aggiungere: quelle disponibili sono già nel foglio.'}</p>`;
  $('helper-count').textContent=filtered.length+' persone disponibili';$('helper-add').disabled=selected===null;
  $('helper-list').querySelectorAll('input').forEach(input=>input.onchange=()=>{selected=Number(input.value);$('helper-add').disabled=false;$('helper-error').textContent='';});
 };
 $('helper-search').oninput=render;render();
 $('helper-add').onclick=()=>{const p=available.find(p=>p.id===selected);if(!p){$('helper-error').textContent='Seleziona una persona.';return;}if(document.querySelector(`[data-person="${p.id}"]`)){closeModal();return;}$('people').insertAdjacentHTML('beforeend',personCard(p,{intervalli:[{inizio:'',fine:''}]}));wirePeople();closeModal();changed();message(p.nome+' aggiunto solo alla giornata. Inserisci gli orari, poi apri il riepilogo e conferma la giornata.');};
}
async function adminPage(token){
 const [data,people]=await Promise.all([api('gestione'),api('persone')]);if(token!==epoch)return;
 const available=people.filter(p=>p.attivo===true&&!data.accessi.some(a=>a.persona===p.id));
 const options=term=>'<option value="">Seleziona una persona</option>'+available.filter(p=>p.nome.toLocaleLowerCase('it').includes(term)).map(p=>`<option value="${p.id}">${esc(p.nome)}</option>`).join('');
 const byEmail=new Map(data.accessi.map(a=>[a.email,a.nome]));
 $('content').innerHTML=`<div class="page-head"><div><h1>Amministrazione del portale</h1><p class="muted">Persone e negozi autorizzati</p></div><button id="export">Esporta archivio</button></div><div class="callout"><strong>Abilitazioni e primo accesso</strong><p>Aggiungi prepara il profilo e l’account senza inviare email. I negozi si assegnano sotto. Prepara email invito apre un messaggio da controllare e inviare personalmente in Gmail.</p></div><section class="card team-card"><h2>Squadre abituali</h2><button id="go-teams">Gestisci squadre abituali</button></section><section class="card"><h2>Accessi al portale</h2><label>Account Gmail da usare come mittente<input id="invite-sender" type="email" autocomplete="off" placeholder="Il tuo account Gmail per gli inviti"></label><p class="small muted">Nessuna password Gmail richiesta. Controlla sempre il mittente prima di inviare.</p>${data.accessi.some(a=>a.attivo&&a.persona!=null&&!a.account_id)?'<button id="prepare-all-accounts">Prepara tutti gli account mancanti · senza email</button>':''}<p class="small muted">La persona usa la propria email. Elimina toglie l’accesso al portale e i suoi negozi assegnati, conservando anagrafica e presenze.</p><div class="table-wrap"><table><thead><tr><th>Persona</th><th>Email</th><th>Accesso</th><th></th></tr></thead><tbody>${data.accessi.map(a=>`<tr><td>${esc(a.nome)}</td><td>${esc(a.email)}</td><td>${a.attivo?'Abilitato':'Non abilitato'}<p class="small muted">${esc(accountLabel(a))}</p></td><td>${accountButtons(a)} <button data-delete-profile="${esc(a.email)}">Elimina</button></td></tr>`).join('')}</tbody></table></div><details><summary>Aggiungi persona</summary><form id="access-form" class="stack"><label>Cerca nel personale<input id="access-search" type="search" placeholder="Nome o cognome" autocomplete="off"></label><label>Persona della rete<select id="access-person" required>${options('')}</select></label><label>Email personale<input id="access-email" type="email" required></label><button>Aggiungi</button><p class="small muted">Vengono preparati profilo e account. La persona sceglierà la password dal link che deciderai di inviarle.</p></form></details></section><section class="card"><h2>Negozi assegnati</h2><p class="small muted">Aggiungi un negozio per autorizzare la persona; Elimina toglie quel negozio. Nessuna data di inizio o scadenza.</p><div class="table-wrap"><table><thead><tr><th>Persona</th><th>Negozio</th><th></th></tr></thead><tbody>${data.assegnazioni.map((a,i)=>`<tr><td>${esc(byEmail.get(a.email)||a.email)}<p>${esc(a.email)}</p></td><td>${esc(a.nome)}</td><td><button data-delete-assignment="${i}">Elimina</button></td></tr>`).join('')}</tbody></table></div><details><summary>Aggiungi negozio</summary><form id="assignment-form" class="stack"><label>Persona<select id="assignment-email" required><option value="">Seleziona una persona</option>${data.accessi.map(a=>`<option value="${esc(a.email)}">${esc(a.nome)} · ${esc(a.email)}</option>`).join('')}</select></label><label>Punto vendita<select id="assignment-store" required><option value="">Seleziona un negozio</option>${(data.negozi||[]).map(s=>`<option value="${s.id}">${esc(s.nome)}</option>`).join('')}</select></label><button>Aggiungi</button></form></details></section>`;
 const save=async(op,payload,text)=>{await api(op,{...payload,revisione:data.revisione},true);if(op==='profilo_aggiungi'){try{await accountAction(sb,'prepare',payload.email);}catch(e){await adminPage(epoch);throw new Error('Profilo aggiunto, account da completare con Prepara account. '+e.message);}}await adminPage(epoch);message(text);};
 wireAccounts({sb,data,modal,closeModal,action,message,refresh:()=>adminPage(epoch)});
 $('go-teams').onclick=()=>navigate('squadre');
 $('access-search').oninput=()=>{const previous=$('access-person').value;$('access-person').innerHTML=options($('access-search').value.trim().toLocaleLowerCase('it'));if([...$('access-person').options].some(o=>o.value===previous))$('access-person').value=previous;};
 $('access-form').onsubmit=e=>{e.preventDefault();action(()=>save('profilo_aggiungi',{email:$('access-email').value.trim().toLowerCase(),persona:Number($('access-person').value)},'Profilo e account preparati. Nessuna email inviata.'));};
 $('assignment-form').onsubmit=e=>{e.preventDefault();action(()=>save('negozio_aggiungi',{email:$('assignment-email').value,pdv:Number($('assignment-store').value)},'Negozio aggiunto.'));};
 document.querySelectorAll('[data-delete-profile]').forEach(b=>b.onclick=()=>action(()=>save('profilo_elimina',{email:b.dataset.deleteProfile},'Accesso al portale eliminato. Anagrafica e presenze conservate.')));
 document.querySelectorAll('[data-delete-assignment]').forEach(b=>b.onclick=()=>action(()=>{const a=data.assegnazioni[Number(b.dataset.deleteAssignment)];return save('negozio_elimina',{email:a.email,pdv:a.pdv},'Negozio rimosso.');}));
 $('export').onclick=()=>action(async()=>{const data=await api('esporta');const url=URL.createObjectURL(new Blob([JSON.stringify(data,null,2)],{type:'application/json'}));const a=document.createElement('a');a.href=url;a.download='Nexus_PDV_archivio_'+isoToday()+'.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);message('Esportazione dell’archivio preparata.');});
}
const {data:{session}}=await sb.auth.getSession();if(session)await start();






