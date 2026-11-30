import {esc} from './core.js';
export async function accountAction(sb,action,email,extra={}){
 const {data:{session},error}=await sb.auth.getSession();
 if(error||!session)throw new Error('Accedi nuovamente come amministratore.');
 const response=await fetch('https://eqtyfnluswalfassmlxd.supabase.co/functions/v1/nexus-pdv-accounts',{
  method:'POST',headers:{'Content-Type':'application/json',apikey:'sb_publishable_QFxWloxs6waJCTvV1jtuPQ_MI7K4foM',Authorization:'Bearer '+session.access_token},body:JSON.stringify({action,email,...extra})
 });
 const result=await response.json();
 if(!response.ok)throw new Error(result.error||'Operazione non riuscita. Ricarica e verifica lo stato degli account.');
 return result;
}
export function accountLabel(a){return a.account_pronto?'Email confermata':a.account_id?'Account preparato · password da scegliere':'Account da preparare';}
export function accountButtons(a){return !a.attivo?'':`<button ${a.account_id?'data-prepare-mail':'data-prepare-account'}="${esc(a.email)}">${a.account_id?(a.account_pronto?'Prepara email recupero':'Prepara email invito'):'Prepara account'}</button>`;}
export function gmailCompose(sender,data){
 const subject=data.type==='recovery'?'Nexus · Reimposta la password':'Nexus · Attiva il tuo accesso — avvio 1 dicembre 2026';
 const body=`Ciao ${data.name},\n\n${data.type==='recovery'?'':'Dal 1° dicembre 2026 utilizzeremo il nuovo portale Nexus per inserire presenze, ore e colli dei punti vendita.\n\nLa giornata del 30 novembre va completata con l’app precedente, così da chiudere il mese con il vecchio metodo. Puoi già attivare il tuo account e scegliere la password; i dati delle giornate dal 1° dicembre andranno inseriti nel nuovo portale.\n\n'}${data.type==='recovery'?'Per scegliere una nuova password':'Per attivare il tuo accesso al portale Nexus e scegliere la tua password'}, apri questo link personale:\n\n${data.link}\n\nL’email da usare per accedere è: ${data.email}\n\nDopo aver salvato la password, apri il portale:\nhttps://orenegozi.nexus-srl.it/\n\nIl link è personale e a scadenza: non inoltrarlo ad altre persone. Se risulta scaduto, chiedi un nuovo invito.\n\nNexus`;
 const params=new URLSearchParams({view:'cm',fs:'1',authuser:sender,to:data.email,su:subject,body});
 return 'https://mail.google.com/mail/?'+params.toString();
}
export function wireAccounts({sb,data,modal,closeModal,action,message,refresh}){
 const sender=document.getElementById('invite-sender');
 try{sender.value=localStorage.getItem('nexus-pdv-invite-sender')||'nexusrl2026@gmail.com';}catch{}
 sender.onchange=()=>{try{localStorage.setItem('nexus-pdv-invite-sender',sender.value.trim());}catch{}};
 document.querySelectorAll('[data-prepare-account]').forEach(b=>b.onclick=()=>action(async()=>{
  await accountAction(sb,'prepare',b.dataset.prepareAccount);await refresh();message('Account preparato. Nessuna email inviata.');
 }));
 const all=document.getElementById('prepare-all-accounts');
 if(all)all.onclick=()=>action(async()=>{
  const missing=data.accessi.filter(a=>a.attivo&&a.persona!=null&&!a.account_id).length;
  await accountAction(sb,'prepare_all',undefined,{expected_count:missing});await refresh();message('Account preparati. Nessuna email inviata.');
 });
 document.querySelectorAll('[data-prepare-mail]').forEach(b=>b.onclick=()=>{
  const email=b.dataset.prepareMail,profile=data.accessi.find(a=>a.email===email),from=sender.value.trim();
  if(!/^[^\s@]+@gmail\.com$/i.test(from)){message('Indica l’account Gmail da usare come mittente.','error');sender.focus();return;}
  sender.onchange();
  modal(`<h2>Prepara l’email personale</h2><p>Destinatario: <strong>${esc(profile.nome)}</strong><br>${esc(email)}</p><p>Mittente Gmail: <strong>${esc(from)}</strong></p><p>Verrà creato un link personale. Potrai aprire Gmail, controllare il messaggio e premere Invia. Il portale non invia email e non può verificarne l’invio.</p><p class="small muted">Un nuovo link può sostituire quello preparato in precedenza. Prepara l’email quando sei pronto a inviarla.</p><p id="invite-error" role="alert"></p><div class="modal-actions"><button data-close>Annulla</button><button id="generate-invite" class="primary">Prepara il messaggio</button></div>`);
  document.getElementById('generate-invite').onclick=()=>action(async()=>{
   try{
    const out=await accountAction(sb,'link',email);
    const href=gmailCompose(from,out);
    modal(`<h2>Email pronta da controllare</h2><p>Destinatario: <strong>${esc(out.name)}</strong><br>${esc(out.email)}</p><p>Apri Gmail e verifica che il mittente sia <strong>${esc(from)}</strong>. L’email parte solo quando premi <strong>Invia in Gmail</strong>.</p><p>Nessuna email è stata inviata dal portale.</p><div class="modal-actions"><button data-close>Chiudi</button><a class="primary" href="${esc(href)}" target="_blank" rel="noopener noreferrer" referrerpolicy="no-referrer">Apri email in Gmail</a></div>`);
   }catch(e){document.getElementById('invite-error').textContent=e.message;}
  });
 });
}
