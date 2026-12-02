import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import * as core from '../core.js';
import {shiftWorkday,previousEntryDay} from '../workday.js';
const source=fs.readFileSync(new URL('../app.js',import.meta.url),'utf8');
const functions=source.slice(source.indexOf('function renderDay('),source.indexOf('function unlock('));
function setup(){
 const elements={};const el=id=>elements[id]||(elements[id]={value:'',textContent:'',innerHTML:''});
 const original={id:'synthetic-id',pdv:8,giorno:'2026-12-02',stato:'confermata',revisione:1,dati:{colli:200,allineamento:false,note:'',righe:[{persona:4,nome:'Test',intervalli:[{inizio:'2026-12-02T22:00',fine:'2026-12-03T02:00'}]}]}};
 let collected=structuredClone(original.dati);let calls=[];let html='';
 const ctx={...core,shiftWorkday,previousEntryDay,console,record:structuredClone(original),day:original.giorno,pdv:8,dirty:false,correcting:false,correctionShiftDates:false,
  me:{negozi:[{id:8,nome:'Test'},{id:13,nome:'Lonate Pozzolo'}]},roster:[],isAdmin:()=>true,storeName:()=>ctx.me.negozi.find(n=>n.id===ctx.pdv).nome,stateBadge:()=>'',timestamp:()=>'',personCard:()=>'',wirePeople(){},updateTotals(){},
  document:{querySelectorAll:()=>[]},$:el,confirm:()=>true,action:fn=>fn(),addDayPerson(){},loadDay(){},unlock(){},history(){},deleteDay(){},
  collect:()=>collected,changed(){ctx.dirty=true},message:s=>{ctx.messageText=s},errorText:e=>e.message,
  quarterErrors:()=>[],modal:s=>{html=s},closeModal(){ctx.closed=true},
  api:async(op,payload)=>{if(op==='giornata')return {squadra:[]};calls.push({op,payload});return {...original,pdv:payload.nuovo_pdv||payload.pdv,giorno:payload.nuovo_giorno||payload.giorno,dati:payload.dati,revisione:2}}
 };
 vm.createContext(ctx);vm.runInContext(functions,ctx);
 const render=ctx.renderDay;ctx.renderDay=draft=>{if(draft)collected=draft;else collected=structuredClone(ctx.record.dati);render(draft);};
 ctx.renderDay();el('correct').onclick();
 return {ctx,el,original,calls,get data(){return collected},get modal(){return html}};
}
test('Correction keeps actual dates and current edits; cancel restores original day and data',()=>{
 const x=setup();x.data.colli=300;x.el('day').value='2026-12-01';x.el('day').onchange();
 assert.equal(x.ctx.day,'2026-12-01');assert.equal(x.ctx.record.giorno,'2026-12-02');
 assert.equal(x.data.colli,300);assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-02T22:00');
 assert.match(x.el('content').innerHTML,/Nuova giornata lavorativa/);
 assert.match(x.el('content').innerHTML,/id="open-day" hidden/);
 assert.equal(x.ctx.dirty,true);assert.equal(x.calls.length,0);
 x.el('cancel-correction').onclick();
 assert.equal(x.ctx.day,'2026-12-02');assert.equal(x.ctx.correcting,false);assert.equal(x.ctx.dirty,false);
 assert.equal(x.data.colli,200);assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-02T22:00');
});
test('Review shows old/new date; save identifies original day and revision, then follows moved record',async()=>{
 const x=setup();x.el('day').value='2026-12-01';x.el('day').onchange();x.ctx.review();
 assert.match(x.modal,/02\/12\/2026/);assert.match(x.modal,/01\/12\/2026/);assert.match(x.modal,/vengono mantenute/);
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
test('Store relocation preserves edited data, targets original record and follows destination',async()=>{
 const x=setup();x.data.colli=526;
 x.el('store').value='13';x.el('store').onchange();
 assert.equal(x.ctx.pdv,13);assert.equal(x.ctx.record.pdv,8);assert.equal(x.data.colli,526);
 assert.match(x.el('content').innerHTML,/Nuovo punto vendita/);
 x.ctx.review();assert.match(x.modal,/Lonate Pozzolo/);
 x.el('correction-reason').value='Negozio sbagliato';await x.el('confirm-final').onclick();
 assert.equal(x.calls[0].payload.pdv,8);assert.equal(x.calls[0].payload.nuovo_pdv,13);
 assert.equal(x.calls[0].payload.dati.righe[0].intervalli[0].inizio,'2026-12-02T22:00');
 assert.equal(x.ctx.pdv,13);assert.equal(x.ctx.record.pdv,13);
});
test('Changing both store and day can be cancelled together',()=>{
 const x=setup();x.el('store').value='13';x.el('store').onchange();
 x.el('day').value='2026-12-01';x.el('day').onchange();
 x.el('cancel-correction').onclick();
 assert.equal(x.ctx.pdv,8);assert.equal(x.ctx.day,'2026-12-02');assert.equal(x.ctx.correcting,false);
});
test('Optional date shifting is reversible, even when selected after changing the working day',()=>{
 const x=setup();x.el('day').value='2026-12-01';x.el('day').onchange();
 assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-02T22:00');
 x.el('correction-date-mode').value='shift';x.el('correction-date-mode').onchange();
 assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-01T22:00');
 assert.equal(x.data.righe[0].intervalli[0].fine,'2026-12-02T02:00');
 x.el('correction-date-mode').value='keep';x.el('correction-date-mode').onchange();
 assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-02T22:00');
 assert.equal(x.data.righe[0].intervalli[0].fine,'2026-12-03T02:00');
});
test('Ferno case: actual Dec 1 entry / Dec 2 exit remain unchanged when relabeling to Dec 1',()=>{
 const x=setup();x.data.righe[0].intervalli=[{inizio:'2026-12-01T20:30',fine:'2026-12-02T00:45'}];
 x.el('day').value='2026-12-01';x.el('day').onchange();
 assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-01T20:30');
 assert.equal(x.data.righe[0].intervalli[0].fine,'2026-12-02T00:45');
});

test('Dedicated previous-day correction opens review and saves only the workday change',async()=>{
 const x=setup();x.ctx.record.dati.righe[0].intervalli=[{inizio:'2026-12-01T20:30',fine:'2026-12-02T00:45'}];
 x.ctx.correcting=false;x.ctx.renderDay();
 assert.match(x.el('content').innerHTML,/Correggi solo la giornata al 01\/12\/2026/);
 x.el('fix-workday').onclick();
 assert.equal(x.ctx.day,'2026-12-01');assert.equal(x.ctx.record.giorno,'2026-12-02');assert.equal(x.ctx.correctionShiftDates,false);
 assert.match(x.modal,/01\/12\/2026 20:30/);assert.match(x.modal,/02\/12\/2026 00:45/);
 x.el('correction-reason').value='Solo giornata errata';await x.el('confirm-final').onclick();
 assert.equal(x.calls[0].payload.nuovo_giorno,'2026-12-01');
 assert.equal(x.calls[0].payload.dati.righe[0].intervalli[0].inizio,'2026-12-01T20:30');
 assert.equal(x.calls[0].payload.dati.righe[0].intervalli[0].fine,'2026-12-02T00:45');
});

test('Previous-day suggestion requires all first entries to share that day',()=>{
 const row=date=>({intervalli:[{inizio:date+'T20:30',fine:'2026-12-02T00:45'}]});
 assert.equal(previousEntryDay({righe:[]},'2026-12-02'),null);
 assert.equal(previousEntryDay({righe:[row('2026-12-01'),row('2026-12-02')]},'2026-12-02'),null);
 assert.equal(previousEntryDay({righe:[row('2026-12-01'),row('2026-12-01')]},'2026-12-02'),'2026-12-01');
});

test('New sheet stops before confirmation and offers the entry day without altering times',async()=>{
 const x=setup();x.ctx.record=null;x.ctx.correcting=false;x.ctx.isAdmin=()=>false;
 x.data.righe[0].intervalli=[{inizio:'2026-12-01T20:30',fine:'2026-12-02T00:45'}];
 x.ctx.review();assert.match(x.modal,/Usa il 01\/12\/2026 e continua/);assert.doesNotMatch(x.modal,/id="confirm-final"/);
 await assert.rejects(x.ctx.save('conferma'),/scegli la giornata/);assert.equal(x.calls.length,0);
 await x.el('use-entry-day').onclick();assert.equal(x.ctx.day,'2026-12-01');assert.match(x.modal,/id="confirm-final"/);
 assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-01T20:30');assert.equal(x.data.righe[0].intervalli[0].fine,'2026-12-02T00:45');
 await x.el('confirm-final').onclick();assert.equal(x.calls[0].op,'conferma');assert.equal(x.calls[0].payload.giorno,'2026-12-01');
});

test('Occupied or inaccessible entry day keeps the unsaved sheet and never writes',async()=>{
 const x=setup();x.ctx.record=null;x.ctx.correcting=false;
 x.data.righe[0].intervalli=[{inizio:'2026-12-01T20:30',fine:'2026-12-02T00:45'}];
 x.ctx.api=async()=>({giornata:{id:'another-day'}});x.ctx.review();
 await assert.rejects(x.el('use-entry-day').onclick(),/Esiste già/);
 assert.equal(x.ctx.day,'2026-12-02');assert.equal(x.ctx.record,null);assert.equal(x.calls.length,0);assert.equal(x.data.colli,200);
 x.ctx.api=async()=>{throw new Error('Periodo non autorizzato');};
 await assert.rejects(x.el('use-entry-day').onclick(),/non autorizzato/);
 assert.equal(x.ctx.day,'2026-12-02');assert.equal(x.data.righe[0].intervalli[0].inizio,'2026-12-01T20:30');
});

