// Paste once in the game tab. This reader only returns game geometry to Droslither.
(() => {
  "use strict";
  if (!/^(www\.)?slither\.(io|com)$/.test(location.hostname)) throw Error("Open the Slither game tab");
  const ws = new WebSocket("ws://127.0.0.1:__PORT__/", "__KEY__");
  // Two small viewport marks bind the live socket to the captured tab.
  // Avoid near-black, near-white and desaturated proof colours.
  let proof;
  do {
    proof = crypto.getRandomValues(new Uint32Array(1))[0] & 0xFFFFFF;
    const rgb = [proof >> 16, (proof >> 8) & 255, proof & 255];
    if (Math.max(...rgb) - Math.min(...rgb) > 96) break;
  } while (true);
  const marks = [];
  ws.onopen = () => {
    const hex = "#" + proof.toString(16).padStart(6, "0");
    for (const [x, y] of [[0.06,0.54], [0.94,0.44]]) {
      const mark = document.createElement("div");
      mark.setAttribute("aria-hidden", "true");
      mark.style.cssText = `position:fixed;left:${x*100}%;top:${y*100}%;transform:translate(-50%,-50%);width:14px;height:14px;pointer-events:none;z-index:2147483647;border:1px solid #fff;background:${hex}`;
      document.documentElement.append(mark);
      marks.push(mark);
    }
  };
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
  ws.onmessage = ({data}) => {
    if (!/^\d+$/.test(data) || ws.bufferedAmount > 0) return;
    const seq = Number(data), w = window, me = w.slither;
    const reply = state => ws.send(JSON.stringify({seq, proof, ...state}));
    try {
    buttonMark?.remove();
    if (document.hidden) return reply({state:"hidden"});
    if (!me) return reply({state:"idle", restart:restart()});
    if (me.dead || me.dying) return reply({state:"dead", restart:restart()});
    if (!valid(me) || !Number.isFinite(me.ang) || !Array.isArray(w.foods) || !Array.isArray(w.slithers))
      return reply({state:"invalid"});
    const other = w.slithers.filter(s => valid(s) && s !== me && s.id !== me.id && !s.dead && !s.dying);
    const camera = [w.view_xx, w.view_yy, w.gsc, w.mww || 2*w.mww2, w.mhh || 2*w.mhh2, w.grd];
    if (!camera.every(Number.isFinite) || !Number.isSafeInteger(me.id) || other.length > 128)
      return reply({state:"invalid"});
    if (!(w.grd>0 && Number.isFinite(w.flux_grd) && w.flux_grd>0)) return reply({state:"radius"});
    const ids = other.map(s=>s.id), widths = other.map(diameter);
    if (!diameter(me) || widths.includes(null) || !ids.every(Number.isSafeInteger) ||
        new Set(ids).size!==ids.length) return reply({state:"invalid"});
    const foods=w.foods.filter(food), prey=(w.preys||[]).filter(food);
    if (foods.length+prey.length>2400) return reply({state:"limit"});
    const snakes = other.map(s => {
      if ((s.pts||[]).some(p=>!valid(p))) return null;
      const pts = (s.pts || []).map(point);
      const d = p => Math.hypot(p[0]-s.xx, p[1]-s.yy);
      if (pts.length >= 4096) return null;
      if (pts.length && d(pts[0]) > d(pts[pts.length-1])) pts.reverse();
      return [point(s), ...pts];
    });
    if (snakes.includes(null)) return reply({state:"invalid"});
    const aim = Number.isFinite(w.xm) && Number.isFinite(w.ym) && Math.hypot(w.xm,w.ym) > 16
      ? Math.atan2(w.ym,w.xm) : undefined;
    const message = JSON.stringify({seq, aim, proof, state:"live", player:me.id, pose:[...point(me),me.ang], camera,
        ids,widths,playerWidth:diameter(me),radius:w.flux_grd,
        food:foods.map(pellet), prey:prey.map(pellet), snakes});
    if (message.length > 500000) return reply({state:"invalid"});
    ws.send(message);
    } catch { if (ws.readyState===1) reply({state:"invalid"}); }
  };
  ws.onclose = () => { buttonMark?.remove(); marks.forEach(mark => mark.remove()); console.info("Droslither disconnected"); };
  return "Droslither reader started";
})();
