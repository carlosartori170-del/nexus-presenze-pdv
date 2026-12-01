import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {gmailCompose,accountButtons} from '../accounts.js';
const script=readFileSync(new URL('../attiva-accesso.html',import.meta.url),'utf8').match(/<script>\s*([\s\S]*?)<\/script>/)[1];
async function runActivation(script,hash,search=''){
 const ids=['title','intro','status','account','activation-form','open-invitation','save','new-password','confirm-password','login-link'];
 const elements=Object.fromEntries(ids.map(id=>[id,{hidden:['activation-form','open-invitation'].includes(id),disabled:false,textContent:'',value:'',className:'',reset(){this.resetCalled=true;}}]));
 const calls=[],sessionOptions=[];
 const client={auth:{
  async setSession(x){calls.push('session');return{data:{session:{user:{id:'fixture'}}}};},
  async getUser(){calls.push('user');return{data:{user:{id:'fixture',email:'fixture@example.com'}}};},
  async updateUser(x){calls.push('password');return{};},
  async signOut(){calls.push('signOut');}
 }};
 const location={hash,search,pathname:'/attiva-accesso.html',replace(u){calls.push(['navigate',u]);}};
 const history={replaceState(a,b,c){calls.push('clear-url');}};
 const window={supabase:{createClient(u,k,opts){sessionOptions.push(opts);return client;}}};
 await new Function('document','location','history','window','URLSearchParams','URL',script.replace('(async function','return (async function'))({getElementById:id=>elements[id]},location,history,window,URLSearchParams,URL);
 return{elements,calls,sessionOptions};
}

test('landing waits for a click and preserves legacy password flows',async()=>{

const callback='https://orenegozi.nexus-srl.it/attiva-accesso.html';
const original='https://eqtyfnluswalfassmlxd.supabase.co/auth/v1/verify?token=fixture&type=invite&redirect_to='+encodeURIComponent(callback);
const a=await runActivation(script,'#confirmation_url='+encodeURIComponent(original));
assert.equal(a.elements['open-invitation'].hidden,false);assert.equal(a.elements['activation-form'].hidden,true);
assert.equal(a.calls.length,1);assert.equal(a.calls[0],'clear-url');assert.equal(a.sessionOptions.length,0);
a.elements['open-invitation'].onclick();assert.equal(a.calls[1][0],'navigate');assert.equal(a.calls[1][1],original);
for(const invalid of [original.replace('eqtyfnluswalfassmlxd.supabase.co','evil.example'),original.replace('type=invite','type=signup'),original.replace(encodeURIComponent(callback),encodeURIComponent('https://evil.example/'))]){
 const r=await runActivation(script,'#confirmation_url='+encodeURIComponent(invalid));assert.equal(r.elements['open-invitation'].hidden,true);assert.equal(r.sessionOptions.length,0);assert.ok(r.elements.status.textContent.includes('non è valido'));
}
const legacy=await runActivation(script,'#type=recovery&access_token=fixture-access&refresh_token=fixture-refresh');
assert.equal(legacy.elements['activation-form'].hidden,false);assert.equal(legacy.sessionOptions[0].auth.persistSession,false);
legacy.elements['new-password'].value='fixture-password-long';legacy.elements['confirm-password'].value='fixture-password-long';
await legacy.elements['activation-form'].onsubmit({preventDefault(){}});
assert.equal(legacy.elements.title.textContent,'Password salvata');assert.ok(legacy.calls.includes('password'));
const expired=await runActivation(script,'#error=access_denied&error_code=otp_expired');
assert.equal(expired.elements['activation-form'].hidden,true);assert.equal(expired.sessionOptions.length,0);
return 'PASS: no token consumption before click; fixed host, type and redirect; old invite/recovery compatibility; isolated password flow; expired link message';

});
test('new invitations have a dated subject and latest-email instructions',()=>{
 const data={name:'Fixture',email:'fixture@example.com',type:'invite',link:'https://orenegozi.nexus-srl.it/attiva-accesso.html#confirmation_url=fixture',generated_at:'2026-12-01T10:00:00Z'};
 const p=new URL(gmailCompose('nexusrl2026@gmail.com',data)).searchParams;
 assert.ok(p.get('su').includes('11:00:00'));
 assert.ok(p.get('body').includes('ignora gli inviti precedenti'));
 assert.ok(p.get('body').includes('Continua e scegli la password'));
 assert.ok(accountButtons({attivo:true,account_id:'fixture'}).includes('Genera nuovo invito'));
});
