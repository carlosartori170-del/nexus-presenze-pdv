import test from 'node:test';
import assert from 'node:assert/strict';
import {defaultWorkday,shiftWorkday} from '../workday.js';
import {duration} from '../core.js';

test('Italian midnight and 05:00 cutoff, independent of host timezone',()=>{
 assert.equal(defaultWorkday(new Date('2026-12-01T22:59:00Z')),'2026-12-01');
 assert.equal(defaultWorkday(new Date('2026-12-01T23:00:00Z')),'2026-12-01');
 assert.equal(defaultWorkday(new Date('2026-12-02T03:59:00Z')),'2026-12-01');
 assert.equal(defaultWorkday(new Date('2026-12-02T04:00:00Z')),'2026-12-01');
 assert.equal(defaultWorkday(new Date('2026-12-02T04:01:00Z')),'2026-12-02');
 assert.equal(defaultWorkday(new Date('2026-12-02T13:00:00Z')),'2026-12-02');
});
test('Summer time, month/year rollover, and first operational day',()=>{
 assert.equal(defaultWorkday(new Date('2027-07-01T02:59:00Z')),'2027-06-30');
 assert.equal(defaultWorkday(new Date('2027-07-01T03:01:00Z')),'2027-07-01');
 assert.equal(defaultWorkday(new Date('2027-01-01T00:00:00Z')),'2026-12-31');
 assert.equal(defaultWorkday(new Date('2026-12-01T02:00:00Z')),'2026-12-01');
});
test('Whole day shifts preserve times, breaks, duration and production; source stays unchanged',()=>{
 const data={colli:720,allineamento:true,note:'Test',righe:[
  {persona:4,intervalli:[{inizio:'2026-12-02T20:00',fine:'2026-12-02T23:30'},{inizio:'2026-12-03T00:00',fine:'2026-12-03T03:30'}]},
  {persona:5,intervalli:[{inizio:'2026-12-03T00:30',fine:'2026-12-03T04:00'}]}
 ]};
 const before=JSON.stringify(data),shifted=shiftWorkday(data,'2026-12-02','2026-12-01');
 assert.equal(JSON.stringify(data),before);
 assert.equal(shifted.righe[0].intervalli[0].inizio,'2026-12-01T20:00');
 assert.equal(shifted.righe[0].intervalli[1].fine,'2026-12-02T03:30');
 assert.equal(shifted.righe[1].intervalli[0].inizio,'2026-12-02T00:30');
 for(let i=0;i<data.righe.length;i++)assert.deepEqual(duration(data.righe[i].intervalli),duration(shifted.righe[i].intervalli));
 assert.equal(shifted.colli,720);assert.equal(shifted.allineamento,true);assert.equal(shifted.note,'Test');
 assert.deepEqual(shiftWorkday(shifted,'2026-12-01','2026-12-02'),data);
});
test('Calendar changes do not use elapsed DST hours; invalid dates rejected',()=>{
 const d={righe:[{intervalli:[{inizio:'2027-03-28T20:00',fine:'2027-03-29T04:00'}]}]};
 assert.equal(shiftWorkday(d,'2027-03-28','2027-03-27').righe[0].intervalli[0].inizio,'2027-03-27T20:00');
 assert.throws(()=>shiftWorkday(d,'2027-03-28','2027-02-31'));
 assert.throws(()=>shiftWorkday(d,'2027-03-28',''));
});
