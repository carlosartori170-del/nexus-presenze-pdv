import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import * as core from '../core.js';
import * as productivity from '../productivity.js';
import {missingDays,missingDaysHtml} from '../missing-days.js';
const source=fs.readFileSync(new URL('../app.js',import.meta.url),'utf8');
const fn=source.slice(source.indexOf('async function archivePage('),source.indexOf('async function addDayPerson('));
function setup(admin=true){
 const elements={};let buttons=[];const calls=[];
 const boxes=[{dataset:{archiveStore:'8'},checked:true},{dataset:{archiveStore:'13'},checked:true}];
 const el=id=>elements[id]||(elements[id]={value:id==='archive-from'?'2026-12-01':id==='archive-to'?'2026-12-02':id==='archive-store'?'8':'',textContent:'',html:'',replaceChildren(){this.html='';},set innerHTML(s){this.html=s;if(id==='archive-list')buttons=[...s.matchAll(/data-open="([^"]+)" data-open-store="([^"]+)"/g)].map(m=>({dataset:{open:m[1],openStore:m[2]}}));},get innerHTML(){return this.html;}});
 const row=(id,giorno,colli,minuti)=>({id,giorno,colli,minuti,allineamento:false,ore_allineamento:0,completo:true,stato:'confermata'});
 const rows={8:[row('a','2026-12-01',120,120),row('b','2026-12-02',240,120)],13:[row('c','2026-12-01',60,60)]};
 const ctx={...core,...productivity,missingDays,missingDaysHtml,epoch:1,page:'archivio',day:'2026-12-02',pdv:8,me:{negozi:[{id:8,nome:'Besnate'},{id:13,nome:'Lonate Pozzolo'}]},isAdmin:()=>admin,storeName:()=> 'Besnate',$:el,
 document:{querySelectorAll:s=>s==='[data-archive-store]'?boxes:s==='[data-archive-store]:checked'?boxes.filter(b=>b.checked):s==='[data-open]'?buttons:[]},
 action:fn=>fn(),navigate:s=>ctx.navigation=s,rateClass:r=>r>=60?'net-rate-good':'net-rate-low',
 api:async(op,payload)=>{calls.push({op,payload});return rows[payload.pdv].filter(r=>r.giorno>=payload.dal&&r.giorno<=payload.al);}};
 vm.createContext(ctx);vm.runInContext(fn,ctx);
 return {ctx,el,calls,boxes,get buttons(){return buttons;}};
}
test('Admin sees all selected stores, dates sorted and a combined weighted total',async()=>{
 const x=setup();await x.ctx.archivePage(1);
 assert.deepEqual(x.calls.map(c=>c.payload.pdv),[8,13]);
 assert.match(x.el('archive-missing').innerHTML,/Controllo compilazione|Giornate da controllare|Nessuna giornata/);
 assert.match(x.el('archive-list').innerHTML,/Punto vendita/);assert.match(x.el('archive-list').innerHTML,/Lonate Pozzolo/);
 assert.deepEqual(x.buttons.map(b=>[b.dataset.open,b.dataset.openStore]),[['2026-12-02','8'],['2026-12-01','8'],['2026-12-01','13']]);
 assert.match(x.el('archive-summary').innerHTML,/id="archive-total-colli">420/);assert.match(x.el('archive-summary').innerHTML,/id="archive-total-hours">5h 00/);
 x.buttons[2].onclick();assert.equal(x.ctx.pdv,13);assert.equal(x.ctx.day,'2026-12-01');assert.equal(x.ctx.navigation,'foglio');
});
test('Some stores, one day, none and all selections work without stale totals',async()=>{
 const x=setup();await x.ctx.archivePage(1);x.calls.length=0;
 x.boxes[0].checked=false;x.boxes[0].onchange();assert.equal(x.el('archive-summary').innerHTML,'');assert.equal(x.el('archive-missing').innerHTML,'');
 x.el('archive-to').value='2026-12-01';await x.el('archive-filter').onclick();
 assert.deepEqual(x.calls.map(c=>c.payload.pdv),[13]);assert.equal(x.buttons.length,1);
 x.el('archive-none').onclick();await assert.rejects(x.el('archive-filter').onclick(),/almeno un/);assert.equal(x.el('archive-summary').innerHTML,'');assert.equal(x.el('archive-missing').innerHTML,'');
 x.el('archive-all').onclick();await x.el('archive-filter').onclick();assert.equal(x.buttons.length,2);
});
test('Responses from a previous selection cannot overwrite the current filter',async()=>{
 const x=setup();const waiting=[];x.ctx.api=()=>new Promise(resolve=>waiting.push(resolve));
 const pending=x.ctx.archivePage(1);x.el('archive-none').onclick();waiting.forEach(r=>r([]));await pending;
 assert.match(x.el('archive-list').innerHTML,/Filtri modificati/);assert.equal(x.el('archive-summary').innerHTML,'');assert.equal(x.el('archive-missing').innerHTML,'');
});
test('Non-admin keeps the authorized single-store selector',async()=>{
 const x=setup(false);await x.ctx.archivePage(1);
 assert.match(x.el('content').innerHTML,/id="archive-store"/);assert.doesNotMatch(x.el('content').innerHTML,/data-archive-store/);
 assert.deepEqual(x.calls.map(c=>c.payload.pdv),[8]);
 assert.doesNotMatch(x.el('content').innerHTML,/id="archive-missing"/);
});


test('A failed store read does not show a partial missing-day assessment',async()=>{
 const x=setup();x.ctx.api=async()=>{throw new Error('offline')};
 await assert.rejects(x.ctx.archivePage(1),/offline/);
 assert.equal(x.el('archive-missing').innerHTML,'');assert.match(x.el('archive-list').innerHTML,/Impossibile caricare/);
});
