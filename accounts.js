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
export function accountButtons(a){return !a.attivo?'':`<button ${a.account_id?'data-prepare-mail':'data-prepare-account'}="${esc(a.email)}">${a.account_id?(a.account_pronto?'Genera nuovo link password':'Genera nuovo invito'):'Prepara account'}</button>`;}
export function invitationStamp(value){const d=new Date(value);return Number.isFinite(d.getTime())?d.toLocaleString('it-IT',{timeZone:'Europe/Rome',day:'2-digit',month:'2-digit',year:'numeric',hour:'2-digit',minute:'2-digit',second:'2-digit'}):'';}
export function gmailCompose(sender,data){
 const stamp=invitationStamp(data.generated_at||new Date().toISOString());
 const subject=(data.type==='recovery'?'Nexus · Nuovo link per la password':'Nexus · Nuovo invito al portale')+' — '+stamp;
 const body=`Ciao ${data.name},\n\nQuesto messaggio contiene un nuovo link personale, generato il ${stamp} (ora italiana). Usa questo messaggio e ignora gli inviti precedenti.\n\n${data.type==='recovery'?'':'Dal 1° dicembre 2026 utilizzeremo il nuovo portale Nexus per inserire presenze, ore e colli dei punti vendita.\n\nLa giornata del 30 novembre va completata con l’app precedente, così da chiudere il mese con il vecchio metodo. Puoi già attivare il tuo account e scegliere la password; i dati delle giornate dal 1° dicembre andranno inseriti nel nuovo portale.\n\n'}${data.type==='recovery'?'Per scegliere una nuova password':'Per attivare il tuo accesso al portale Nexus e scegliere la tua password'}, apri questo link personale:\n\n${data.link}\n\nNella pagina premi “Continua e scegli la password”, poi completa subito la procedura.\n\nL’email da usare per accedere è: ${data.email}\n\nDopo aver salvato la password, apri il portale:\nhttps://orenegozi.nexus-srl.it/\n\nIl link è personale, monouso e a scadenza: aprilo appena ricevi questa email e non inoltrarlo ad altre persone. Se risulta scaduto o già usato, chiedi all’amministratore di generarne uno nuovo dal portale.\n\nNexus`;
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
  modal(`<h2>Prepara l’email personale</h2><p>Destinatario: <strong>${esc(profile.nome)}</strong><br>${esc(email)}</p><p>Mittente Gmail: <strong>${esc(from)}</strong></p><p>Verrà generato adesso un nuovo link personale. Non riutilizzare le email o le bozze precedenti. Potrai aprire Gmail, controllare il messaggio e premere Invia. Il portale non invia email e non può verificarne l’invio.</p><p class="small muted">Un nuovo link può sostituire quello preparato in precedenza. Prepara l’email quando sei pronto a inviarla.</p><p id="invite-error" role="alert"></p><div class="modal-actions"><button data-close>Annulla</button><button id="generate-invite" class="primary">Genera nuovo link e messaggio</button></div>`);
  document.getElementById('generate-invite').onclick=()=>action(async()=>{
   try{
    const out=await accountAction(sb,'link',email);
    const href=gmailCompose(from,out);
    modal(`<h2>Nuovo link pronto</h2><p>Generato il <strong>${esc(invitationStamp(out.generated_at||new Date().toISOString()))}</strong> (ora italiana). Invia subito questo nuovo messaggio.</p><p>Destinatario: <strong>${esc(out.name)}</strong><br>${esc(out.email)}</p><p>Apri Gmail e verifica che il mittente sia <strong>${esc(from)}</strong>. L’email parte solo quando premi <strong>Invia in Gmail</strong>.</p><p>Nessuna email è stata inviata dal portale.</p><p id="copy-link-status" class="small" role="status" aria-live="polite"></p><label id="copy-link-fallback" hidden>Link personale<textarea id="copy-link-value" readonly rows="3" spellcheck="false" autocapitalize="off" autocomplete="off"></textarea></label><div class="modal-actions"><button data-close>Chiudi</button><button type="button" id="copy-invite-link">Copia link</button><a class="primary" href="${esc(href)}" target="_blank" rel="noopener noreferrer" referrerpolicy="no-referrer">Apri email in Gmail</a></div>`);
    const copyButton=document.getElementById('copy-invite-link');
    copyButton.onclick=async()=>{
     const status=document.getElementById('copy-link-status');
     const fallback=document.getElementById('copy-link-fallback');
     const field=document.getElementById('copy-link-value');
     copyButton.disabled=true;
     try{
      if(!navigator.clipboard?.writeText)throw new Error('Clipboard unavailable');
      await navigator.clipboard.writeText(out.link);
      if(!copyButton.isConnected)return;
      fallback.hidden=true;
      status.textContent='Link copiato. Puoi incollarlo nel messaggio per '+out.name+'.';
     }catch{
      if(!copyButton.isConnected)return;
      field.value=out.link;
      fallback.hidden=false;
      field.focus();
      field.select();
      field.setSelectionRange(0,field.value.length);
      status.textContent='Copia automatica non disponibile. Tieni premuto sul link selezionato e scegli Copia.';
     }finally{if(copyButton.isConnected)copyButton.disabled=false;}
    };
   }catch(e){document.getElementById('invite-error').textContent=e.message;}
  });
 });
}
