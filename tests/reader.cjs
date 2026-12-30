// Local DOM and WebSocket doubles. No browser, input events or network.
const fs = require("node:fs"), vm = require("node:vm"), assert = require("node:assert/strict");
let socket, reply, hidden = false, overlay = false;
const timers = [];
const button = { textContent:"Play Again", childElementCount:0, checkVisibility:()=>true,
  getBoundingClientRect:()=>({left:420, top:280, width:160, height:40}),
  matches:()=>true, contains:x=>x===button };
const marker = () => ({ style:{}, setAttribute(){}, remove(){}, cloneNode:marker });
const w = { foods:[], slithers:[], view_xx:10, view_yy:10, gsc:1, mww:1000, mhh:500 };
const context = { window:w, setTimeout:(f,ms)=>timers.push([f,ms]), crypto:require("node:crypto").webcrypto,
  location:{hostname:"slither.io"},innerWidth:1000,innerHeight:500,
  document:{ get hidden(){return hidden}, hasFocus:()=>true, createElement:marker,
    querySelectorAll:()=>[button], documentElement:{append(){}}, elementFromPoint:()=>overlay?{}:button },
  WebSocket:class { constructor(){socket=this} send(data){reply=JSON.parse(data)} }
};
vm.runInNewContext(fs.readFileSync("src/SafariWorld.js","utf8"),context);
socket.onopen();
const read=()=>{ socket.onmessage({data:"17"}); return reply };
assert.equal(read().state,"idle");
w.slither={id:11,xx:10,yy:10,ang:0,sc:1};
w.grd=1000;
assert.equal(read().state,"radius");
w.flux_grd=980;
w.slithers=[{id:3,xx:20,fx:1,yy:40,sc:3,pts:[]}];
assert.deepEqual(read().widths,[87]);
assert.equal(reply.snakes[0][0][0],21);
assert.equal(reply.radius,980);
w.foods=Array(2401).fill({xx:1,yy:5,sz:1});
assert.equal(read().state,"live");
assert.equal(reply.omittedFood,1);
w.foods.pop();
assert.equal(read().food.length,2400);
w.foods=[];
assert.equal(read().state,"live");
assert.equal(reply.food.length,0);
w.slithers[0].sct=214;
delete w.slithers[0].sc;
assert.equal(read().widths[0],87);
delete w.slithers[0].sct;
assert.equal(read().issue.rule,"opponent.width");
w.slithers[0].xx=2000;
w.slithers[0].pts=[{xx:2100, yy:10}];
assert.equal(read().skippedBodies,1);
w.slithers[0].pts.push({xx:11, yy:10});
assert.equal(read().issue.rule,"opponent.width");
w.slithers[0].pts.push(null);
assert.equal(read().issue.rule,"opponent.positions");
w.slithers=[];
w.foods=[{xx:2,yy:3,sz:0}];
assert.equal(read().omittedFood,1);
w.slither.ang=NaN;
assert.equal(read().issue.rule,"player.pose");
w.slither.ang=0;
w.xm=-100;
for (const y of [0,-0,1e-16,-1e-16,0,-0]) {
  w.ym=y;
  assert.equal(read().state,"live");
  assert.equal(Math.abs(reply.aim),Math.PI);
}
w.slither.id=-1234;
w.slither.dying=true;
assert.deepEqual(read().restart,[0.5,0.6,0.16,0.08]);
assert.equal(reply.state,"dead");
assert.equal(reply.player,-1234);
assert.equal(reply.endedPlayer,11);
const ended=w.slither;
delete ended.id;
assert.equal(read().endedPlayer,11);
w.slither={...ended,id:29};
assert.equal(read().endedPlayer,undefined);
w.slither=null;
assert.equal(read().endedPlayer,11);
w.slither=ended;
overlay=true;
assert.equal(read().restart,undefined);
overlay=false;
button.textContent="Play advertisement";
assert.equal(read().restart,undefined);
hidden=true;
assert.equal(read().state,"hidden");
const prior = socket, proof = reply.proof;
socket.onclose();
assert.equal(timers[0][1],110);
timers.shift()[0]();
assert.notEqual(socket,prior);
socket.onopen();
assert.equal(read().proof,proof);
hidden=false;
w.slither={id:29,xx:12,yy:12,ang:0,sc:1};
assert.equal(read().state,"live");
assert.equal(reply.player,29);
w.slither.dead=true;
w.slither.id=-1234;
assert.equal(read().endedPlayer,29);
console.log("Reader fixture passed: idle, empty field, death, covered/incorrect controls, hidden tab");
