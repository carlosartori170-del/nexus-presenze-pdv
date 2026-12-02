import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import * as core from '../core.js';
import {shiftWorkday} from '../workday.js';
const source=fs.readFileSync(new URL('../app.js',import.meta.url),'utf8');
const functions=source.slice(source.indexOf('function renderDay('),source.indexOf('function unlock('));
function setup(){
 const elements={};const el=id=>elements[id]||(elements[id]={value:'',textContent:'',innerHTML:''});
 const original={id:'synthetic-id',giorno:'2026-12-02',stato:'confermata',revisione:1,dati:{colli:200,allineamento:false,note:'',righe:[{persona:4,nome:'Test',intervalli:[{inizio:'2026-12-02T22:00',fine:'2026-12-03T02:00'}]}]}};
 let collected=structuredClone(original.dati);let calls=[];let html='';
 const ctx={...core,shiftWorkday,console,record:structuredClone(original),day:original.giorno,pdv:8,dirty:false,correcting:false,
  me:{negozi:[{id:8,nome:'Test'}]},roster:[],isAdmin:()=>true,storeName:()=>'Test',stateBadge:()=>'',timestamp:()=>'',personCard:()=>'',wirePeople(){},updateTotals(){},
  document:{querySelectorAll:()=>[]},$:el,confirm:()=>true,action:fn=>fn(),addDayPerson(){},loadDay(){},unlock(){},history(){},
  collect:()=>collected,changed(){ctx.dirty=true},message:s=>{ctx.messageText=s},errorText:e=>e.message,
  quarterErrors:()=>[],modal:s=>{html=s},closeModal(){ctx.closed=true},
  api:async(op,payload)=>{calls.push({op,payload});return {...original,giorno:payload.nuovo_giorno||payload.giorno,dati:payload.dati,revisione:2}}
 };
 vm.createContext(ctx);vm.runInContext(functions,ctx);
 const render=ctx.renderDay;ctx.renderDay=draft=>{if(draft)collected=draft;else collected=structuredClone(ctx.record.dati);render(draft);};
 ctx.renderDay();el('correct').onclick();
 return {ctx,el,original,calls,get data(){return collected},get modal(){return html}};
}
test('Correction date moves current edits; cancel restores original day and data',()=>{
 const x=setup();x.data.colli=300;x.el('day').value='2026-12-01';x.el('day').onchange();
 assert.equal(x.ctx.day,'2026-12-01');assert.equal(x.ctx.record.giorno,'2026-12-02');
 assert.equal(x.data.colli,300);assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-01T22:00');
 assert.match(x.el('content').innerHTML,/Nuova giornata lavorativa/);
 assert.match(x.el('content').innerHTML,/id="open-day" hidden/);
 assert.equal(x.ctx.dirty,true);assert.equal(x.calls.length,0);
 x.el('cancel-correction').onclick();
 assert.equal(x.ctx.day,'2026-12-02');assert.equal(x.ctx.correcting,false);assert.equal(x.ctx.dirty,false);
 assert.equal(x.data.colli,200);assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-02T22:00');
});
test('Review shows old/new date; save identifies original day and revision, then follows moved record',async()=>{
 const x=setup();x.el('day').value='2026-12-01';x.el('day').onchange();x.ctx.review();
 assert.match(x.modal,/dal 02\/12\/2026 al 01\/12\/2026/);
 await x.el('confirm-final').onclick();assert.equal(x.calls.length,0);assert.match(x.el('modal-error').textContent,/motivo/);
 x.el('correction-reason').value='Data sbagliata';await x.el('confirm-final').onclick();
 const {op,payload}=x.calls[0];assert.equal(op,'correggi');assert.equal(payload.giorno,'2026-12-02');assert.equal(payload.nuovo_giorno,'2026-12-01');assert.equal(payload.giornata_id,'synthetic-id');assert.equal(payload.revisione,1);
 assert.equal(x.ctx.record.giorno,'2026-12-01');assert.equal(x.ctx.correcting,false);assert.equal(x.ctx.closed,true);
});
test('Occupied-date error keeps the edited sheet available; invalid selection restores current date',async()=>{
 const x=setup();x.el('day').value='2026-11-30';x.el('day').onchange();
 assert.equal(x.ctx.day,'2026-12-02');assert.equal(x.el('day').value,'2026-12-02');assert.equal(x.ctx.dirty,false);
 x.el('day').value='2026-12-01';x.el('day').onchange();
 x.ctx.api=async()=>{throw new Error('Esiste già una giornata');};
 await assert.rejects(x.ctx.save('correggi','Test'),/Esiste già/);
 assert.equal(x.ctx.day,'2026-12-01');assert.equal(x.ctx.record.giorno,'2026-12-02');assert.equal(x.ctx.correcting,true);assert.equal(x.ctx.dirty,true);
});
