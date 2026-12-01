import {test} from 'node:test';
import assert from 'node:assert/strict';
import {handler,CALLBACK} from './handler.mjs';
const url='https://example.supabase.co';
const person={email:'responsabile@example.com',nome:'Responsabile',persona:4,attivo:true,account_id:null};
function setup({profiles=[person],admin=true,user=true,existing={},linkError=false}={}){
 const calls=[];
 const fetcher=async(u,opts)=>{
  const body=opts.body?JSON.parse(opts.body):null;calls.push({u,opts,body});
  const res=(d,status=200)=>new Response(JSON.stringify(d),{status});
  if(u.endsWith('/auth/v1/user'))return res(user?{id:'admin'}:{},user?200:401);
  if(u.endsWith('/rpc/nexus_portale_pdv'))return res(admin?{accessi:profiles}:{},admin?200:403);
  if(u.endsWith('/admin/users'))return res({id:'new'});
  if(u.includes('/admin/users/'))return res({id:'target',email:person.email,...existing});
  if(u.endsWith('/admin/generate_link'))return res(linkError?{}:{action_link:url+'/auth/v1/verify?token=example&type='+body.type+'&redirect_to='+encodeURIComponent(CALLBACK)},linkError?500:200);
  throw new Error('Unexpected endpoint');
 };
 const run=handler({url,key:'server-secret',anon:'public',fetcher});
 const invoke=(body,auth='Bearer user-token')=>run(new Request('https://edge.example',{method:'POST',headers:auth?{authorization:auth}:{},body:JSON.stringify(body)}));
 return {calls,invoke};
}
test('anonymous and expired sessions cannot reach privileged endpoints',async()=>{
 const s=setup();assert.equal((await s.invoke({action:'prepare'},'')).status,401);assert.equal(s.calls.length,0);
 const t=setup({user:false});assert.equal((await t.invoke({action:'prepare'})).status,401);assert.equal(t.calls.length,1);
});
test('caposquadra rejected by the existing database admin gate',async()=>{
 const s=setup({admin:false});assert.equal((await s.invoke({action:'prepare',email:person.email})).status,403);assert.equal(s.calls.length,2);
});
test('unknown, excluded and inactive recipients rejected',async()=>{
 for(const profiles of [[],[{...person,attivo:false}]]){const s=setup({profiles});assert.equal((await s.invoke({action:'prepare',email:person.email})).status,403);assert.equal(s.calls.length,2);}
});
test('preparation creates an unconfirmed account without password or email endpoints',async()=>{
 const s=setup();const r=await s.invoke({action:'prepare',email:person.email});assert.equal(r.status,200);
 assert.deepEqual(s.calls[2].body,{email:person.email,email_confirm:false,user_metadata:{name:person.nome}});
 assert.equal(s.calls.filter(c=>c.u.includes('/invite')||c.u.includes('/recover')||c.u.includes('/generate_link')).length,0);
 assert.ok(!JSON.stringify(await r.json()).includes('server-secret'));
});
test('existing account left unchanged and batch count detects stale roster',async()=>{
 const s=setup({profiles:[{...person,account_id:'target'}]});assert.equal((await s.invoke({action:'prepare',email:person.email})).status,200);assert.equal(s.calls.length,2);
 const t=setup();assert.equal((await t.invoke({action:'prepare_all',expected_count:17})).status,409);assert.equal(t.calls.length,2);
});
test('bulk preparation excludes personal test and inactive entries',async()=>{
 const s=setup({profiles:[person,{...person,email:'test@example.com',persona:null},{...person,email:'inactive@example.com',attivo:false}]});
 assert.equal((await s.invoke({action:'prepare_all',expected_count:1})).status,200);assert.equal(s.calls.length,3);
});
test('invite and recovery only generate a link with fixed redirect; no mail',async()=>{
 for(const confirmed of [false,true]){
  const s=setup({profiles:[{...person,account_id:'target'}],existing:{email_confirmed_at:confirmed?'2026-11-30':null}});
  const r=await s.invoke({action:'link',email:person.email,redirect_to:'https://evil.example'});assert.equal(r.status,200);
  assert.deepEqual(s.calls.at(-1).body,{type:confirmed?'recovery':'invite',email:person.email,redirect_to:CALLBACK});
  assert.equal(r.headers.get('cache-control'),'no-store');
  const data=await r.json();assert.ok(data.link.startsWith(CALLBACK+'?v=2#confirmation_url='));
  const original=decodeURIComponent(data.link.split('#confirmation_url=')[1]);
  assert.ok(original.startsWith(url+'/auth/v1/verify?'));assert.ok(original.includes('type='+data.type));assert.ok(data.generated_at);
  assert.equal(s.calls.filter(c=>c.u.includes('/verify?')).length,0);
 }
});
test('mismatched identity, self-target and suspended accounts cannot get links',async()=>{
 for(const existing of [{email:'other@example.com'},{id:'admin'},{banned_until:'2999-01-01'}]){
  const s=setup({profiles:[{...person,account_id:'target'}],existing});assert.equal((await s.invoke({action:'link',email:person.email})).status,403);assert.equal(s.calls.length,3);
 }
});
test('link failure never claims an email was sent',async()=>{
 const s=setup({profiles:[{...person,account_id:'target'}],linkError:true});const r=await s.invoke({action:'link',email:person.email});assert.equal(r.status,502);assert.ok((await r.json()).error);
});

test('each request calls generate_link again and never sends mail',async()=>{
 const s=setup({profiles:[{...person,account_id:'target'}]});
 await s.invoke({action:'link',email:person.email});await s.invoke({action:'link',email:person.email});
 assert.equal(s.calls.filter(c=>c.u.endsWith('/admin/generate_link')).length,2);
 assert.equal(s.calls.filter(c=>c.u.endsWith('/invite')||c.u.endsWith('/recover')).length,0);
});
