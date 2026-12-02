import {addDays} from './core.js';

// Use Italian civil time, independently of the phone's time zone.
export function defaultWorkday(now=new Date(),earliest='2026-12-01'){
 const parts=Object.fromEntries(new Intl.DateTimeFormat('sv-SE',{
  timeZone:'Europe/Rome',year:'numeric',month:'2-digit',day:'2-digit',
  hour:'2-digit',minute:'2-digit',hourCycle:'h23'
 }).formatToParts(now).map(p=>[p.type,p.value]));
 const calendar=parts.year+'-'+parts.month+'-'+parts.day;
 const minutes=Number(parts.hour)*60+Number(parts.minute);
 const proposed=minutes<=300?addDays(calendar,-1):calendar;
 return proposed<earliest?earliest:proposed;
}

export function shiftWorkday(data,from,to){
 const valid=s=>/^\d{4}-\d{2}-\d{2}$/.test(s||'')&&Number.isFinite(Date.parse(s+'T12:00:00Z'))&&addDays(s,0)===s;
 if(!valid(from)||!valid(to))throw new Error('Scegli una giornata lavorativa valida.');
 const days=Math.round((Date.parse(to+'T12:00:00Z')-Date.parse(from+'T12:00:00Z'))/86400000);
 const shift=value=>value?addDays(value.slice(0,10),days)+value.slice(10):value;
 return {...data,righe:data.righe.map(r=>({...r,intervalli:r.intervalli.map(s=>({...s,inizio:shift(s.inizio),fine:shift(s.fine)}))}))};
}

// Suggest a relabel only when every person's first entry is on the previous day.
// Keep each actual interval unchanged; never infer or move working times here.
export function previousEntryDay(data,reference){
 const rows=data?.righe||[];
 if(!rows.length)return null;
 const previous=addDays(reference,-1);
 return rows.every(r=>r.intervalli?.[0]?.inizio?.slice(0,10)===previous)?previous:null;
}

