import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import {netDay,netPeriod} from '../productivity.js';
import {validate} from '../core.js';
const base={completo:true,minuti:600,colli:300,allineamento:true,ore_allineamento:5,stato:'confermata'};
test('Economy reduces net hours once without changing gross, and zero net has no rate',()=>{
 assert.equal(netDay({...base,ore_economia:2}).netHours,3);assert.equal(netDay({...base,ore_economia:2}).rate,100);assert.equal(base.minuti,600);
 assert.equal(netDay({...base,ore_economia:5}).rate,null);assert.equal(netDay(base).netHours,5);
 assert.equal(netDay({...base,ore_economia:-1}).complete,false);
});
test('Combined rate is weighted and old days default to zero economy',()=>{
 const total=netPeriod([{...base,ore_economia:2},{...base,allineamento:false}]);assert.equal(total.netHours,13);assert.equal(total.rate,600/13);
});
test('Quantity validation rejects malformed/negative values and preserves legacy input',()=>{
 const d={colli:0,allineamento:false,note:'Nessuna presenza',righe:[]};assert.deepEqual(validate(d),[]);
 for(const val of [-1,NaN,Infinity,1.001])assert.ok(validate({...d,ore_economia:val}).length);
 for(const val of [0,1.25,3.5])assert.deepEqual(validate({...d,ore_economia:val}),[]);
});
test('A supervisor payload keeps the saved amount even if an input is injected',()=>{
 const source=fs.readFileSync(new URL('../app.js',import.meta.url),'utf8');const fn=source.slice(source.indexOf('function collect(){'),source.indexOf('function updateTotals(){'));
 const elements={colli:{value:'300'},allin:{value:'si'},notes:{value:''},'economy-hours':{value:'4'}};
 const ctx={document:{querySelectorAll:()=>[]},$:id=>elements[id],me:{puo_gestire_economia:false},record:{dati:{ore_economia:2}}};vm.createContext(ctx);vm.runInContext(fn,ctx);
 assert.equal(ctx.collect().ore_economia,2);ctx.me.puo_gestire_economia=true;assert.equal(ctx.collect().ore_economia,4);
 elements['economy-hours'].value='1,5';assert.equal(ctx.collect().ore_economia,1.5);
});
