/// Phone page of the Teacher Re-Learn Board (served by sync_server at /teacher).
const String kTeacherPageHtml = r'''
<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Teacher Board</title>
<style>
body{font-family:sans-serif;margin:0;padding:12px;background:#f4f5fb;color:#1e1b4b}
h2{margin:4px 0 10px}
button,select,input{font-size:15px;padding:8px;border-radius:8px;border:1px solid #bbb;background:#fff}
button{background:#3949ab;color:#fff;border:0}
.bar{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:10px;align-items:center}
.wrap{overflow:auto;max-height:65vh;background:#fff;border-radius:10px}
table{border-collapse:collapse;width:100%;font-size:14px}
th,td{border:1px solid #ddd;padding:6px;text-align:left;vertical-align:top}
th{position:sticky;top:0;background:#e8eaf6}
th select{display:block;margin-top:4px;max-width:140px;font-size:13px;padding:3px}
td.q{min-width:180px}
</style></head><body>
<h2>&#128105;&#8205;&#127979; Teacher Re-Learn Board</h2>
<div class="bar">
 <select id="show"><option value="wrong">Wrong answers</option><option value="all">All answered</option></select>
 <select id="times"><option value="0">Times wrong: any</option><option value="1">1 or more</option><option value="2">2 or more</option><option value="3">3 or more</option><option value="5">5 or more</option></select>
 <select id="date"><option value="">Any date</option><option value="0">Today</option><option value="6">Last 7 days</option><option value="29">Last 30 days</option></select>
 <label><input type="checkbox" id="group"> Group by question</label>
 <button id="clear">Clear filters</button>
</div>
<div class="bar"><b id="sum"></b></div>
<div class="bar">
 <button data-st="retaught">Mark Re-taught</button>
 <button data-st="remembered">Mark Remembered</button>
</div>
<div class="bar">
 <input id="name" placeholder="New quiz name">
 <select id="count"><option value="0">All questions</option><option>5</option><option>10</option><option>20</option></select>
 <select id="order"><option value="random">Random order</option><option value="wrong">Most wrong first</option></select>
 <button id="make">Create Quiz</button>
</div>
<div class="wrap"><table><thead id="head"></thead><tbody id="body"></tbody></table></div>
<p>Tick rows to mark or use only those. With no ticks, all shown rows are used.</p>
<script>
var COLS=[['student','Student'],['cls','Class'],['subject','Subject'],['chapter','Chapter'],['question','Question'],['given','Student answered'],['answer','Correct answer'],['wrong','Times wrong'],['level','Level'],['status','Status'],['lastAt','Last']];
var FILTER=['student','cls','subject','chapter','level','status'];
var rows=[],filters={},picked={},pin='';
function $(i){return document.getElementById(i)}
function esc(v){return String(v).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]})}
function id(r){return JSON.stringify([r.pid,r.key])}
function api(path,body){
 var o={headers:{'x-pin':pin}};
 if(body){o.method='POST';o.body=JSON.stringify(body)}
 return fetch(path,o).then(function(res){
  if(res.status===403){var p=prompt('Teacher PIN');if(p===null)throw new Error('PIN needed');pin=p;return api(path,body)}
  if(!res.ok)throw new Error('Could not reach the TV');
  return res.json()});
}
function load(){return api('/api/teacher/data').then(function(d){rows=d.rows;draw()}).catch(fail)}
function fail(e){alert(e.message+'. Keep the QR window open on the TV.')}
function shown(){
 var wrongOnly=$('show').value==='wrong',times=+$('times').value,back=$('date').value,from=0;
 if(back!==''){var d=new Date();d.setHours(0,0,0,0);d.setDate(d.getDate()-(+back));from=d.getTime()}
 return rows.filter(function(r){
  if(wrongOnly&&!r.wrong)return false;
  if(r.wrong<times||r.lastAt<from)return false;
  return FILTER.every(function(k){return !filters[k]||r[k]===filters[k]})});
}
function draw(){
 var list=shown();
 $('head').innerHTML='<tr><th><input type="checkbox" id="allbox"></th>'+COLS.map(function(c){
  var h='<th>'+c[1];
  if(FILTER.indexOf(c[0])>=0){
   var vals=[];rows.forEach(function(r){if(r[c[0]]&&vals.indexOf(r[c[0]])<0)vals.push(r[c[0]])});vals.sort();
   h+='<select data-f="'+c[0]+'"><option value="">All</option>'+vals.map(function(v){return '<option'+(filters[c[0]]===v?' selected':'')+'>'+esc(v)+'</option>'}).join('')+'</select>';
  }
  return h+'</th>'}).join('')+'</tr>';
 var view=list;
 if($('group').checked){
  var g={},keys=[];
  list.forEach(function(r){
   var x=g[r.key];
   if(!x){x=g[r.key]={members:[],r:Object.assign({},r),names:[]};keys.push(r.key)}else{x.r.wrong+=r.wrong}
   x.members.push(r);if(x.names.indexOf(r.student)<0)x.names.push(r.student)});
  view=keys.map(function(k){var x=g[k];x.r.student=x.names.length+' student(s): '+x.names.join(', ');
   x.r.given='';x.r.level=['Fluent','Learning','Weak','Revise'].map(function(l){var n=x.members.filter(function(m){return m.level===l}).length;return n?l+' '+n:''}).filter(String).join(', ');
   x.r.status='';x.r.members=x.members;return x.r}).sort(function(a,b){return b.wrong-a.wrong});
 }
 $('body').innerHTML=view.map(function(r){
  var m=r.members||[r],on=m.every(function(x){return picked[id(x)]});
  return '<tr><td><input type="checkbox" data-ids="'+esc(JSON.stringify(m.map(id)))+'"'+(on?' checked':'')+'></td>'+COLS.map(function(c){
   var v=r[c[0]];if(c[0]==='lastAt')v=new Date(v).toLocaleDateString();
   return '<td'+(c[0]==='question'?' class="q"':'')+'>'+esc(v)+'</td>'}).join('')+'</tr>'}).join('')||'<tr><td colspan="12">No rows yet.</td></tr>';
 var n=function(l){return list.filter(function(r){return r.level===l}).length};
 $('sum').textContent=list.length+' rows | Fluent '+n('Fluent')+' | Learning '+n('Learning')+' | Weak '+n('Weak')+' | Revise '+n('Revise');
}
function chosen(){var l=shown(),t=l.filter(function(r){return picked[id(r)]});return t.length?t:l}
function refs(l){return l.map(function(r){return {pid:r.pid,key:r.key}})}
document.addEventListener('change',function(e){
 var t=e.target;
 if(t.dataset.f){filters[t.dataset.f]=t.value;picked={}}
 else if(t.dataset.ids){JSON.parse(t.dataset.ids).forEach(function(i){picked[i]=t.checked});return}
 else if(t.id==='allbox'){picked={};if(t.checked)shown().forEach(function(r){picked[id(r)]=true});draw();$('allbox').checked=t.checked;return}
 else if(t.id==='show'||t.id==='times'||t.id==='date'){picked={}}
 else if(t.id!=='group')return;
 draw();
});
$('clear').onclick=function(){filters={};picked={};$('times').value='0';$('date').value='';draw()};
Array.prototype.forEach.call(document.querySelectorAll('[data-st]'),function(b){b.onclick=function(){
 var l=chosen().filter(function(r){return r.wrong});
 if(!l.length||!confirm('Mark '+l.length+' row(s)?'))return;
 api('/api/teacher/status',{items:refs(l),status:b.dataset.st}).then(function(){picked={};return load()}).catch(fail)}});
$('make').onclick=function(){
 var l=chosen();if(!l.length)return alert('No rows to make a quiz from.');
 api('/api/teacher/quiz',{items:refs(l),name:$('name').value,count:+$('count').value,order:$('order').value})
 .then(function(d){alert('Saved "'+d.title+'" with '+d.count+' questions. Find it in Quiz on the TV.')}).catch(fail)};
load();
</script></body></html>
''';
