const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const script=fs.readFileSync(__dirname+'/../attiva-accesso.html','utf8').match(/<script>\s*([\s\S]*?)<\/script>/)[1];
async function boot(hash='#type=invite&access_token=fake-access&refresh_token=fake-refresh',options={}){
 const fields=new Map();const calls=[];let config;
 const field=id=>{if(!fields.has(id))fields.set(id,{textContent:'',value:'',hidden:id==='activation-form',disabled:false,reset(){field('new-password').value='';field('confirm-password').value='';}});return fields.get(id);};
 const client={auth:{setSession:async x=>{calls.push('setSession');return options.badSession?{error:{}}:{data:{session:{}}};},getUser:async()=>{calls.push('getUser');return {data:{user:{id:options.changed && calls.filter(x=>x==='getUser').length>1?'other':'test-user',email:'fixture@example.test'}}};},updateUser:async()=>{calls.push('updateUser');return options.updateError?{error:{code:options.updateError}}:{error:null};},signOut:async x=>{assert.equal(x.scope,'local');calls.push('signOut');}}};
 const context={URLSearchParams,location:{hash,search:'',pathname:'/attiva-accesso.html'},history:{replaceState(a,b,p){assert.equal(p,'/attiva-accesso.html');calls.push('clearURL');}},document:{getElementById:field},window:{supabase:{createClient(u,k,c){config=c;calls.push('createClient');return client;}}}};
 await vm.runInNewContext(script,context);return {field,calls,get config(){return config;},async submit(a='Fixture-only-123',b=a){field('new-password').value=a;field('confirm-password').value=b;await field('activation-form').onsubmit({preventDefault(){}});}};
}
test('invalid or expired invitation cannot use an existing session',async()=>{for(const hash of ['','#type=invite','#error_code=otp_expired','#type=signup&access_token=x&refresh_token=y']){const x=await boot(hash);assert.deepEqual(x.calls,['clearURL']);assert.equal(x.field('activation-form').hidden,true);}});
test('invitation isolated in memory and URL cleared first',async()=>{const x=await boot();assert.equal(x.calls[0],'clearURL');assert.equal(x.config.auth.persistSession,false);assert.equal(x.config.auth.detectSessionInUrl,false);assert.equal(x.field('activation-form').hidden,false);});
test('recovery flow presents password reset',async()=>{const x=await boot('#type=recovery&access_token=x&refresh_token=y');assert.match(x.field('title').textContent,/nuova password/);});
test('rejected session hides the form',async()=>{const x=await boot(undefined,{badSession:true});assert.equal(x.field('activation-form').hidden,true);assert.ok(!x.calls.includes('updateUser'));});
test('mismatch and short passwords never reach updateUser',async()=>{const x=await boot();await x.submit('short');await x.submit('Fixture-only-123','different');assert.ok(!x.calls.includes('updateUser'));});
test('changed account cannot change password',async()=>{const x=await boot(undefined,{changed:true});await x.submit();assert.ok(!x.calls.includes('updateUser'));assert.equal(x.field('activation-form').hidden,true);});
test('save success clears fields and signs out only invitation session',async()=>{const x=await boot();await x.submit();assert.equal(x.calls.filter(v=>v==='updateUser').length,1);assert.ok(x.calls.includes('signOut'));assert.equal(x.field('new-password').value,'');assert.equal(x.field('activation-form').hidden,true);assert.equal(x.field('title').textContent,'Password salvata');});
test('failed save remains retryable without success message',async()=>{const x=await boot(undefined,{updateError:'weak_password'});await x.submit();assert.match(x.field('status').textContent,/requisiti/);assert.equal(x.field('activation-form').hidden,false);assert.equal(x.field('save').disabled,false);assert.ok(!x.calls.includes('signOut'));});
