import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import {esc,dateIT} from '../core.js';
const source=fs.readFileSync(new URL('../app.js',import.meta.url),'utf8');
const fn=source.slice(source.indexOf('function deleteDay(){'),source.indexOf('function unlock(){'));
function setup(){
 const elements={};const calls=[];const el=id=>elements[id]||(elements[id]={value:'',checked:false,textContent:''});
 const ctx={esc,dateIT,record:{id:'original-id',pdv:8,giorno:'2026-12-02',revisione:3,dati:{colli:526}},pdv:13,day:'2026-12-01',correcting:true,correctionShiftDates:true,dirty:true,
  me:{negozi:[{id:8,nome:'Besnate'},{id:13,nome:'Lonate Pozzolo'}]},isAdmin:()=>true,$:el,recap:()=>'<p>526 colli salvati</p>',
  modal:s=>ctx.html=s,action:fn=>fn(),api:async(...args)=>{calls.push(args);return {eliminata:true};},closeModal:()=>ctx.closed=true,renderDay:()=>ctx.rendered=true,message:s=>ctx.messageText=s,errorText:e=>e.message};
 vm.createContext(ctx);vm.runInContext(fn,ctx);
 return {ctx,el,calls};
}
test('Deletion requires administrator and an existing day',()=>{
 const x=setup();x.ctx.isAdmin=()=>false;x.ctx.deleteDay();assert.equal(x.ctx.html,undefined);
 x.ctx.isAdmin=()=>true;x.ctx.record=null;x.ctx.deleteDay();assert.equal(x.ctx.html,undefined);
});
test('Deletion names original store/day and does not send anything until reason and consent',async()=>{
 const x=setup();x.ctx.deleteDay();
 assert.match(x.ctx.html,/Besnate · 02\/12\/2026/);assert.doesNotMatch(x.ctx.html,/Lonate/);assert.match(x.ctx.html,/non confermate verranno scartate/);
 await x.el('delete-final').onclick();assert.equal(x.calls.length,0);assert.match(x.el('modal-error').textContent,/motivo/);
 x.el('delete-reason').value='  Negozio errato  ';
 await x.el('delete-final').onclick();assert.equal(x.calls.length,0);assert.match(x.el('modal-error').textContent,/conferma/);
 x.el('delete-consent').checked=true;await x.el('delete-final').onclick();
 const [op,data,mutation]=x.calls[0];assert.equal(op,'elimina');assert.equal(mutation,true);
 assert.deepEqual(JSON.parse(JSON.stringify(data)),{giornata_id:'original-id',pdv:8,giorno:'2026-12-02',revisione:3,motivo:'Negozio errato',conferma_eliminazione:true});
 assert.equal(data.dati,undefined);assert.equal(x.ctx.record,null);assert.equal(x.ctx.pdv,8);assert.equal(x.ctx.day,'2026-12-02');
 assert.equal(x.ctx.dirty,false);assert.equal(x.ctx.correcting,false);assert.equal(x.ctx.closed,true);assert.equal(x.ctx.rendered,true);
});
test('Deletion failure retains record and unsaved draft and allows retry',async()=>{
 const x=setup();x.ctx.api=async()=>{throw new Error('Giornata modificata. Ricarica.');};x.ctx.deleteDay();
 x.el('delete-reason').value='Errore';x.el('delete-consent').checked=true;
 await assert.rejects(x.el('delete-final').onclick(),/Giornata modificata/);
 assert.equal(x.ctx.record.id,'original-id');assert.equal(x.ctx.pdv,13);assert.equal(x.ctx.dirty,true);assert.equal(x.ctx.closed,undefined);
 assert.match(x.el('modal-error').textContent,/Ricarica/);
});
