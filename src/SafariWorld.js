// Paste once in the game tab. This reader only returns game geometry to Droslither.
(() => {
  "use strict";
  if (!/^(www\.)?slither\.(io|com)$/.test(location.hostname)) throw Error("Open the Slither game tab");
  const ws = new WebSocket("ws://127.0.0.1:__PORT__/", "__KEY__");
  const valid = p => p && Number.isFinite(p.xx) && Number.isFinite(p.yy);
  const point = p => [p.xx, p.yy];
  const food = p => valid(p) && !p.eaten && Number.isFinite(p.sz) && p.sz > 0;
  const pellet = p => [p.xx, p.yy, p.sz];
  ws.onmessage = ({data}) => {
    if (!/^\d+$/.test(data) || ws.bufferedAmount > 0) return;
    const seq = Number(data), w = window, me = w.slither;
    const reply = state => ws.send(JSON.stringify({seq, ...state}));
    if (document.hidden || !me) return reply({state:"idle"});
    if (me.dead || me.dying) return reply({state:"dead"});
    if (!valid(me) || !Number.isFinite(me.ang) || !w.foods?.length || !Array.isArray(w.slithers))
      return reply({state:"idle"});
    const other = w.slithers.filter(s => valid(s) && s !== me && s.id !== me.id && !s.dead && !s.dying);
    const camera = [w.view_xx, w.view_yy, w.gsc, w.mww || 2*w.mww2, w.mhh || 2*w.mhh2, w.grd || 0];
    if (!camera.every(Number.isFinite) || !Number.isSafeInteger(me.id) || other.length > 128)
      return reply({state:"idle"});
    const snakes = other.map(s => {
      const pts = (s.pts || []).filter(valid).map(point);
      const d = p => Math.hypot(p[0]-s.xx, p[1]-s.yy);
      if (pts.length && d(pts[0]) > d(pts[pts.length-1])) pts.reverse();
      return [point(s), ...pts];
    });
    const aim = Number.isFinite(w.xm) && Number.isFinite(w.ym) && Math.hypot(w.xm,w.ym) > 16
      ? Math.atan2(w.ym,w.xm) : undefined;
    const message = JSON.stringify({seq, aim, state:"live", player:me.id, pose:[me.xx,me.yy,me.ang], camera,
        food:w.foods.filter(food).map(pellet), prey:(w.preys||[]).filter(food).map(pellet), snakes});
    if (message.length > 500000) return reply({state:"idle"});
    ws.send(message);
  };
  ws.onclose = () => console.info("Droslither disconnected");
  return "Droslither reader started";
})();
