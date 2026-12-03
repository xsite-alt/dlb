const {test}=require('node:test'),a=require('node:assert/strict'),T=require('../src/team'),A=require('../src/arena');
const items=Array.from({length:260},(_,i)=>({id:i,tier:i%4+1,price:800*2**(i%4),name:{ru:String(i)}}));
for(const mode of Object.keys(T.modes))for(const choices of [2,4])test(`${mode} flexible lobby ${choices}`,()=>{let s=T.start(mode,items,{size:3,rounds:10,budget:50000,choices,names:['One'],teamNames:{A:'Alpha'}});a.equal(s.names[0],'One');a.equal(s.teamNames.A,'Alpha');while(s.phase==='play'){const p=T.seat(s);a.equal(T.options(s).length,mode==='teamauction'?1:choices);let n=T.move(s,{seat:p,value:mode==='teamauction'?100:choices-1});if(n===s&&mode==='market')n=T.skip(s);a.notEqual(s,n);s=JSON.parse(JSON.stringify(n));}a.equal(s.step,60);a.ok(s.money.A>=0&&s.money.B>=0);});
test('invalid lobby bounds',()=>{for(const cfg of [{rounds:11},{rounds:0},{budget:99},{budget:100001},{choices:5}])a.throws(()=>T.start('market',items,cfg));});
test('legacy saved deck offsets',()=>{const s={mode:'teamauction',step:2,deck:items.slice(0,9)};a.equal(T.options(s)[0].id,3);});
test('arena custom rounds',()=>{a.equal(A.start('risk',items,10).rounds,10);});
