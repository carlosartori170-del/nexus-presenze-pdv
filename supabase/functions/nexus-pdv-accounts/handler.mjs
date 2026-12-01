export const CALLBACK='https://orenegozi.nexus-srl.it/attiva-accesso.html';
export function handler({url,key,anon,fetcher=fetch}) {
 const headers={'Access-Control-Allow-Origin':'https://orenegozi.nexus-srl.it','Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info','Access-Control-Allow-Methods':'POST, OPTIONS','Cache-Control':'no-store','Content-Type':'application/json'};
 const reply=(body,status=200)=>new Response(JSON.stringify(body),{status,headers});
 const request=async(path,body,token=key,method='POST')=>{
  const r=await fetcher(url+path,{method,headers:{apikey:token===key?key:anon,Authorization:'Bearer '+token,'Content-Type':'application/json'},...(method==='GET'?{}:{body:JSON.stringify(body)})});
  const data=await r.json();return {ok:r.ok,status:r.status,data};
 };
 return async req=>{
  if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
  if(req.method!=='POST')return reply({error:'Metodo non consentito.'},405);
  const origin=req.headers.get('origin');
  if(origin&&origin!=='https://orenegozi.nexus-srl.it')return reply({error:'Origine non consentita.'},403);
  const bearer=req.headers.get('authorization')||'';
  if(!bearer.startsWith('Bearer '))return reply({error:'Accedi come amministratore.'},401);
  const token=bearer.slice(7);
  try{
   // Verify the live session, then let the existing database admin gate decide.
   const identity=await request('/auth/v1/user',null,token,'GET');
   if(!identity.ok||!identity.data.id)return reply({error:'Sessione scaduta. Accedi nuovamente.'},401);
   const scope=await request('/rest/v1/rpc/nexus_portale_pdv',{p_op:'gestione',p_data:{},p_request:null},token);
   if(!scope.ok)return reply({error:'Operazione riservata all’amministratore.'},403);
   const raw=await req.text();if(raw.length>1024)return reply({error:'Richiesta troppo grande.'},400);
   let body;try{body=JSON.parse(raw);}catch{return reply({error:'Richiesta non valida.'},400);}
   const profiles=scope.data.accessi||[];
   if(!['prepare','prepare_all','link'].includes(body.action))return reply({error:'Operazione non valida.'},400);
   const selected=body.action==='prepare_all'?profiles.filter(a=>a.attivo&&a.persona!=null&&!a.account_id):profiles.filter(a=>a.email===String(body.email||'').trim().toLowerCase()&&a.attivo);
   if(body.action==='prepare_all'&&(selected.length!==body.expected_count||selected.length>50))return reply({error:'L’elenco è cambiato. Ricarica prima di preparare gli account.'},409);
   if(body.action!=='prepare_all'&&selected.length!==1)return reply({error:'Profilo non abilitato al portale.'},403);
   const prepared=[];
   for(const profile of selected){
    if(body.action!=='link'){
     if(profile.account_id){prepared.push({email:profile.email,created:false});continue;}
     const result=await request('/auth/v1/admin/users',{email:profile.email,email_confirm:false,user_metadata:{name:profile.nome}});
     if(!result.ok)return reply({error:'Preparazione interrotta. Gli account già creati restano disponibili; ricarica per riprendere.',prepared},502);
     prepared.push({email:profile.email,created:true});continue;
    }
    if(!profile.account_id)return reply({error:'Prepara prima l’account senza inviare email.'},409);
    const account=await request('/auth/v1/admin/users/'+encodeURIComponent(profile.account_id),null,key,'GET');
    if(!account.ok||account.data.email?.toLowerCase()!==profile.email||account.data.id===identity.data.id)return reply({error:'Account non valido per questa operazione.'},403);
    if(account.data.banned_until&&new Date(account.data.banned_until)>new Date())return reply({error:'Account sospeso.'},403);
    const type=account.data.email_confirmed_at?'recovery':'invite';
    // generate_link creates a link only. It NEVER sends mail.
    const result=await request('/auth/v1/admin/generate_link',{type,email:profile.email,redirect_to:CALLBACK});
    if(!result.ok)return reply({error:'Non è stato possibile preparare il link. Ricarica e riprova.'},502);
    const actionLink=result.data.action_link||result.data.properties?.action_link;
    if(!actionLink||!actionLink.startsWith(url+'/auth/v1/verify?'))return reply({error:'Link non valido: nessuna email preparata.'},502);
    // The landing page waits for a deliberate click before consuming the one-use link.
    const link=CALLBACK+'?v=2#confirmation_url='+encodeURIComponent(actionLink);
    return reply({email:profile.email,name:profile.nome,type,link,generated_at:new Date().toISOString()});
   }
   return reply({ok:true,prepared});
  }catch{return reply({error:'Connessione interrotta. Ricarica per verificare lo stato prima di riprovare.'},503);}
 };
}
