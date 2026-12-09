import test from 'node:test';
import assert from 'node:assert/strict';
import {missingDays,missingDaysHtml,expectedWorkday} from '../missing-days.js';
const stores=[{id:6,nome:'Caronno Varesino'},{id:8,nome:'Besnate'}];
const options={stores,rows:[],from:'2026-12-07',to:'2026-12-13',now:new Date('2026-12-14T11:00:00Z')};
test('Caronno Monday/Wednesday/Friday; other stores Monday-Saturday; Sunday excluded',()=>{
 const report=missingDays(options);assert.equal(report.expected,9);
 assert.deepEqual(report.issues.filter(r=>r.id===6).map(r=>r.day),['2026-12-11','2026-12-09','2026-12-07']);
 assert.ok(!report.issues.some(r=>r.day==='2026-12-13'));assert.equal(report.issues.filter(r=>r.id===8).length,6);
 assert.equal(expectedWorkday(stores[0],'2026-12-08'),false);assert.equal(expectedWorkday(stores[1],'2026-12-08'),true);
});
test('The current workday and future dates are excluded, including the night grace period',()=>{
 const opts={stores:[stores[1]],rows:[],from:'2026-12-01',to:'2026-12-31'};
 const before=missingDays({...opts,now:new Date('2026-12-04T03:59:00Z')});assert.equal(before.end,'2026-12-02');
 const boundary=missingDays({...opts,now:new Date('2026-12-04T04:00:00Z')});assert.equal(boundary.end,'2026-12-02');
 const after=missingDays({...opts,now:new Date('2026-12-04T04:01:00Z')});assert.equal(after.end,'2026-12-03');assert.equal(after.expected,3);
});
test('Works in Italian summer time, independent of host timezone',()=>{
 const report=missingDays({...options,from:'2027-07-01',to:'2027-07-10',now:new Date('2027-07-06T03:00:00Z')});assert.equal(report.end,'2027-07-04');
 const after=missingDays({...options,from:'2027-07-01',to:'2027-07-10',now:new Date('2027-07-06T03:01:00Z')});assert.equal(after.end,'2027-07-05');
});
test('Existing complete sheets, incomplete hours and pending confirmations are distinguished',()=>{
 const opts={...options,stores:[stores[1]],from:'2026-12-07',to:'2026-12-10',rows:[
 {pdv:'8',giorno:'2026-12-07',completo:true,stato:'confermata',minuti:0},
 {pdv:8,giorno:'2026-12-08',completo:false,stato:'bozza'},
 {pdv:8,giorno:'2026-12-09',completo:true,stato:'bozza'}]};
 const result=missingDays(opts);assert.deepEqual(result.issues.map(r=>[r.day,r.status]),[['2026-12-10','Giornata non inserita'],['2026-12-09','Da confermare'],['2026-12-08','Orari da completare']]);
});
test('Selection and launch date bound the check, without importing pre-launch absences',()=>{
 const r=missingDays({...options,stores:[stores[0]],from:'2026-11-25',to:'2026-12-03'});
 assert.equal(r.expected,1);assert.deepEqual(r.issues.map(r=>r.day),['2026-12-02']);
 const future=missingDays({...options,from:'2026-12-15',to:'2026-12-30'});assert.equal(future.expected,0);assert.match(missingDaysHtml(future),/Nessuna giornata già trascorsa/);
 assert.equal(missingDays({...options,from:'2026-02-31'}).invalid,true);
});
test('The summary escapes names and links the correct store and working day',()=>{
 const r=missingDays({...options,stores:[{id:8,nome:'<script>Test</script>'}],from:'2026-12-07',to:'2026-12-07'});
 const html=missingDaysHtml(r);assert.ok(!html.includes('<script>'));assert.match(html,/&lt;script&gt;/);assert.match(html,/data-missing-day="2026-12-07" data-missing-store="8"/);
});

test('Non-working markers exclude only their store/date and provide a restore action',()=>{
 const nonWorking=[{pdv:8,giorno:'2026-12-07'}];
 const r=missingDays({...options,nonWorking});
 assert.equal(r.expected,8);assert.equal(r.skipped.length,1);
 assert.ok(!r.issues.some(x=>x.id===8&&x.day==='2026-12-07'));
 assert.ok(r.issues.some(x=>x.id===6&&x.day==='2026-12-07'));
 const html=missingDaysHtml(r);assert.match(html,/data-working-day="2026-12-07" data-working-store="8"/);
 assert.match(html,/Non lavorativa/);
 assert.equal(missingDays({...options,nonWorking:[]}).issues.length,9);
 const allExcluded=missingDays({...options,stores:[stores[1]],to:'2026-12-07',nonWorking});
 assert.equal(allExcluded.expected,0);assert.match(missingDaysHtml(allExcluded),/Ripristina controllo/);
});
test('New attendance or production is never hidden by a previous non-working marker',()=>{
 for(const field of ['minuti','colli','ore_economia']){
  const r=missingDays({...options,nonWorking:[{pdv:8,giorno:'2026-12-07'}],rows:[{pdv:8,giorno:'2026-12-07',[field]:1,stato:'bozza'}]});
  assert.equal(r.skipped.length,0);assert.ok(r.issues.some(x=>x.id===8&&x.day==='2026-12-07'));
 }
});
