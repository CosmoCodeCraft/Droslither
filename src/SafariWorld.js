// Paste once in the game tab. This reader only returns game geometry to Droslither.
(() => {
  "use strict";
  if (!/^(www\.)?slither\.(io|com)$/.test(location.hostname)) throw Error("Open the Slither game tab");
  let ws, retries = 0, lastLive;
  // Two small viewport marks bind the live socket to the captured tab.
  // Avoid near-black, near-white and desaturated proof colours.
  let proof;
  do {
    proof = crypto.getRandomValues(new Uint32Array(1))[0] & 0xFFFFFF;
    const rgb = [proof >> 16, (proof >> 8) & 255, proof & 255];
    if (Math.max(...rgb) - Math.min(...rgb) > 96) break;
  } while (true);
  const marks = [];
  function showMarks() {
    if (marks.length) return;
    const hex = "#" + proof.toString(16).padStart(6, "0");
    for (const [x, y] of [[0.06,0.54], [0.94,0.44]]) {
      const mark = document.createElement("div");
      mark.setAttribute("aria-hidden", "true");
      mark.style.cssText = `position:fixed;left:${x*100}%;top:${y*100}%;transform:translate(-50%,-50%);width:14px;height:14px;pointer-events:none;z-index:2147483647;border:1px solid #fff;background:${hex}`;
      document.documentElement.append(mark);
      marks.push(mark);
    }
  }
  const valid = p => p && Number.isFinite(p.xx) && Number.isFinite(p.yy);
  const point = p => [p.xx+(Number.isFinite(p.fx)?p.fx:0),p.yy+(Number.isFinite(p.fy)?p.fy:0)];
  const diameter = p => Number.isFinite(p.sc) && p.sc>0 && p.sc<=6 ? 29*p.sc : null;
  const food = p => valid(p) && !p.eaten && Number.isFinite(p.sz) && p.sz > 0;
  const pellet = p => [p.xx, p.yy, p.sz];
  let buttonMark;
  function restart() {
    // Observe only. No DOM activation, injected mouse event or fixed fallback point.
    buttonMark?.remove();
    if (!marks.length || document.hidden || !document.hasFocus()) return;
    const hits = new Map();
    for (const el of document.querySelectorAll("button,input[type=button],input[type=submit],[role=button],div,span")) {
      if (el.childElementCount > 4 || !/^(play again|play)$/i.test((el.value || el.textContent || "").trim())) continue;
      const r = el.getBoundingClientRect(), x = r.left+r.width/2, y = r.top+r.height/2;
      if (r.width<60 || r.width>400 || r.height<22 || r.height>120 ||
          Math.abs(x/innerWidth-0.5)>0.19 || y/innerHeight<0.32 || y/innerHeight>0.85) continue;
      const hit = document.elementFromPoint(x,y);
      if (!hit || !el.contains(hit) || el.disabled || !el.checkVisibility({opacityProperty:true,visibilityProperty:true})) continue;
      if (!(el.matches("button,input,[role=button]") || getComputedStyle(el).cursor==="pointer")) continue;
      hits.set(hit,[x/innerWidth,y/innerHeight,r.width/innerWidth,r.height/innerHeight]);
    }
    if (hits.size !== 1) return;
    const rect = [...hits.values()][0];
    buttonMark = marks[0].cloneNode(false);
    buttonMark.style.left = rect[0]*100 + "%";
    buttonMark.style.top = rect[1]*100 + "%";
    document.documentElement.append(buttonMark);
    return rect;
  }
  function receive({data}) {
    if (!/^\d+$/.test(data) || ws.bufferedAmount > 0) return;
    retries = 0;
    const seq = Number(data), w = window, me = w.slither;
    const reply = state => ws.send(JSON.stringify({seq, proof, ...state}));
    try {
    buttonMark?.remove();
    if (document.hidden) return reply({state:"hidden"});
    const dying = me ?? lastLive?.object;
    if (dying && (dying.dead || dying.dying)) {
      // The client replaces a removed snake's ID with -1234 before
      // flagging death. Bind that event to the same JS object last sent live.
      const player = Number.isSafeInteger(dying.id) ? dying.id : undefined;
      const endedPlayer = dying === lastLive?.object &&
        (player === lastLive.id || player === -1234 || player === undefined) ? lastLive.id : undefined;
      return reply({state:"dead", player, endedPlayer, restart:restart()});
    }
    if (!me) return reply({state:"idle", restart:restart()});
    if (me !== lastLive?.object || me.id !== lastLive.id) lastLive = undefined;
    const reject = (rule, value, state = "invalid") => reply({state, issue:{rule, value}});
    const finite = value => Number.isFinite(value) && Math.abs(value) < 1000000;
    const validPoint = p => valid(p) && point(p).every(finite);
    if (!validPoint(me) || !finite(me.ang) || (!Number.isSafeInteger(me.id) || me.id < 0)) return reject("player.pose");
    if (!Array.isArray(w.foods) || !Array.isArray(w.slithers)) return reject("world.arrays");
    const camera = [w.view_xx, w.view_yy, w.gsc, w.mww || 2*w.mww2, w.mhh || 2*w.mhh2, w.grd];
    if (!camera.every(finite) || camera[2]<0.001 || camera[2]>20 ||
        camera.slice(3,5).some(n => n<100 || n>32000)) return reject("camera");
    if (!(w.grd>0 && finite(w.flux_grd) && w.flux_grd>=1)) return reject("boundary.radius", undefined, "radius");
    const playerWidth = diameter(me);
    if (!(playerWidth>=1)) return reject("player.width");
    const other = w.slithers.filter(s => s && s !== me && s.id !== me.id && !s.dead && !s.dying);
    const ids = [], widths = [], snakes = [], seen = new Set();
    let skippedBodies = 0;
    for (const snake of other) {
      // Only omit a body when all of its known segments lie beyond the same
      // viewport edge, including the maximum client diameter.
      if (!validPoint(snake) || !Array.isArray(snake.pts) ||
          snake.pts.length >= 4096 || Array.from(snake.pts).some(p => !validPoint(p)))
        return reject("opponent.positions", other.length);
      const head = point(snake);
      const pts = snake.pts.map(point);
      const all = [head, ...pts];
      const idOK = Number.isSafeInteger(snake.id) && !seen.has(snake.id);
      // The client uses sc = 1 + (sct - 2) / 106, capped at 6.
      const width = diameter(snake) ?? (Number.isSafeInteger(snake.sct) && snake.sct>=2
        ? 29*Math.min(6,1+(snake.sct-2)/106) : null);
      if (!idOK || !(width>=1)) {
        const far = [0,1].some(axis => {
          const bound = camera[axis+3]/(2*camera[2])+174;
          return [-1,1].some(side => all.every(p => side*(p[axis]-camera[axis])>bound));
        });
        if (far && pts.length) { skippedBodies++; continue; }
        return reject(idOK ? "opponent.width" : "opponent.identity", other.length);
      }
      const d = p => Math.hypot(p[0]-head[0], p[1]-head[1]);
      if (pts.length && d(pts[0]) > d(pts[pts.length-1])) pts.reverse();
      seen.add(snake.id);
      ids.push(snake.id); widths.push(width); snakes.push([head, ...pts]);
      if (snakes.length>128) return reject("opponent.count", snakes.length);
    }
    const foods = w.foods.filter(p => food(p) && [p.xx,p.yy,p.sz].every(finite));
    const preySource = Array.isArray(w.preys) ? w.preys : [];
    const prey = preySource.filter(p => food(p) && [p.xx,p.yy,p.sz].every(finite));
    const omittedFood = w.foods.length+preySource.length-foods.length-prey.length;
    const excessFood = Math.max(0,foods.length+prey.length-2400);
    if (excessFood) {
      // Food is optional for safety. Limit the payload, retaining nearest pellets.
      foods.push(...prey);
      foods.sort((a,b) => Math.hypot(a.xx-me.xx,a.yy-me.yy)-Math.hypot(b.xx-me.xx,b.yy-me.yy));
      foods.length = 2400; prey.length = 0;
    }
    const aim = Number.isFinite(w.xm) && Number.isFinite(w.ym) && Math.hypot(w.xm,w.ym) > 16
      ? Math.atan2(w.ym,w.xm) : undefined;
    const message = JSON.stringify({seq, aim, proof, state:"live", player:me.id, pose:[...point(me),me.ang], camera,
        ids,widths,playerWidth,radius:w.flux_grd,
        omittedFood:omittedFood+excessFood,skippedBodies,
        food:foods.map(pellet), prey:prey.map(pellet), snakes});
    if (message.length > 500000) return reject("payload.bytes", message.length);
    ws.send(message);
    lastLive = {object:me, id:me.id};
    } catch { if (ws.readyState===1) reply({state:"invalid",issue:{rule:"reader.exception"}}); }
  }
  function connect() {
    const socket = new WebSocket("ws://127.0.0.1:__PORT__/", "__KEY__");
    ws = socket;
    socket.onopen = showMarks;
    socket.onmessage = event => { if (ws === socket) receive(event); };
    socket.onclose = () => {
      if (ws !== socket) return;
      buttonMark?.remove();
      if (retries < 2) {
        setTimeout(connect, ++retries * 110);
      } else {
        marks.splice(0).forEach(mark => mark.remove());
        console.info("Droslither disconnected");
      }
    };
  }
  connect();
  return "Droslither reader started";
})();
