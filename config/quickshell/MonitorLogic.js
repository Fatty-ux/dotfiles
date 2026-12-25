.pragma library
// Sums for the Monitors tab: sizes, valid scales and where screens sit next to each other.

function copy(list) { return JSON.parse(JSON.stringify(list)); }
function find(list, id) { return list.find(s => s.id === id) || null; }
function shown(s) { return s.enabled && s.mirror === ""; }
function same(a, b) {
    const pick = l => JSON.stringify(l.map(s => [s.id, s.enabled, s.res, s.hz, Number(s.scale).toFixed(4), s.transform, s.vrr,
                                                 s.bit10, s.hdr, s.hdr ? s.sdr : 1, s.mirror, s.x, s.y, s.main]).sort());
    return pick(a) === pick(b);
}

// size on the desktop, after scale and rotation
function size(s) {
    const p = s.res.split("x").map(Number);
    const w = Math.round(p[0] / s.scale), h = Math.round(p[1] / s.scale);
    return s.transform % 2 ? { w: h, h: w } : { w: w, h: h };
}
function rates(s, res) { const m = s.modes.find(x => x.res === res); return m ? m.hz : []; }
function hzText(h) { const n = Number(h); return Math.abs(n - Math.round(n)) < 0.06 ? String(Math.round(n)) : n.toFixed(2); }
function resText(r) { return r.replace("x", "×"); }

// Hyprland only takes scales that give whole pixels, so offer the nearest ones that do
function scales(s) {
    const p = s.res.split("x").map(Number), out = [];
    for (const want of [0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]) {
        if (p[0] / want < 960 || p[1] / want < 540) continue;
        let best = 0;
        for (let i = 0; i <= 14 && !best; i++)
            for (const n of [want * 120 + i, want * 120 - i])
                if (!best && (p[0] * 120) % n === 0 && (p[1] * 120) % n === 0) best = n / 120;
        if (best && !out.some(x => Math.abs(x - best) < 0.02)) out.push(best);
    }
    if (!out.some(x => Math.abs(x - s.scale) < 0.02)) out.push(s.scale);
    return out.sort((a, b) => a - b);
}

function hits(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }
function box(s) { const z = size(s); return { x: s.x, y: s.y, w: z.w, h: z.h }; }
// the top-left corner of everything is always 0, 0
function toZero(list) {
    const on = list.filter(shown);
    if (!on.length) return list;
    const x0 = Math.min(...on.map(s => s.x)), y0 = Math.min(...on.map(s => s.y));
    for (const s of on) { s.x -= x0; s.y -= y0; }
    return list;
}
// put a screen as close as possible to (x, y), touching another screen and never on top of one
function place(list, id, x, y) {
    const me = find(list, id), z = size(me), others = list.filter(s => s.id !== id && shown(s)).map(box);
    if (!others.length) { me.x = 0; me.y = 0; return list; }
    const line = (v, edges, near) => {            // stick to matching edges and centres
        let b = v, d = near;
        for (const e of edges) if (Math.abs(e - v) < d) { d = Math.abs(e - v); b = e; }
        return Math.round(b);
    };
    let best = null;
    for (const o of others) {
        const cy = Math.max(o.y - z.h + 100, Math.min(o.y + o.h - 100, y)), cx = Math.max(o.x - z.w + 100, Math.min(o.x + o.w - 100, x));
        const sy = line(cy, [o.y, o.y + o.h - z.h, o.y + (o.h - z.h) / 2], 160), sx = line(cx, [o.x, o.x + o.w - z.w, o.x + (o.w - z.w) / 2], 160);
        // which side of that screen it was dropped on, judged from the middle of both
        const dx = (x + z.w / 2 - o.x - o.w / 2) / (z.w + o.w), dy = (y + z.h / 2 - o.y - o.h / 2) / (z.h + o.h);
        const side = Math.abs(dx) >= Math.abs(dy) ? (dx < 0 ? 0 : 1) : (dy < 0 ? 2 : 3);
        const spots = [{ x: o.x - z.w, y: sy }, { x: o.x + o.w, y: sy }, { x: sx, y: o.y - z.h }, { x: sx, y: o.y + o.h }];
        for (let i = 0; i < 4; i++) {
            const c = spots[i];
            const b = { x: c.x, y: c.y, w: z.w, h: z.h };
            if (others.some(p => hits(b, p))) continue;
            const d = Math.hypot(c.x - x, c.y - y) + (i === side ? 0 : 4000);
            if (!best || d < best.d) best = { x: c.x, y: c.y, d: d };
        }
    }
    if (best) { me.x = best.x; me.y = best.y; }
    return toZero(list);
}
// after a screen changed size or was turned on or off: close gaps and move screens off each other
function settle(list) {
    const on = list.filter(shown).sort((a, b) => a.x - b.x || a.y - b.y), done = [];
    for (const s of on) {
        const b = box(s);
        const touches = done.length === 0 || (!done.some(o => hits(b, box(o)))
            && done.some(o => { const c = box(o); return hits({ x: b.x - 1, y: b.y, w: b.w + 2, h: b.h }, c) || hits({ x: b.x, y: b.y - 1, w: b.w, h: b.h + 2 }, c); }));
        done.push(s);
        if (!touches) place(done, s.id, s.x, s.y);
    }
    return toZero(list);
}

// change one thing about one screen; returns a new list
function change(list, id, key, value) {
    const out = copy(list), s = find(out, id);
    if (!s) return out;
    const before = size(s), wasShown = shown(s);
    s[key] = value;
    if (key === "res") {                          // keep the speed if it can, else its fastest
        const r = rates(s, value);
        if (r.indexOf(s.hz) < 0) s.hz = r.find(h => Math.abs(h - s.hz) < 1) || r[0];
        if (!scales(s).some(x => Math.abs(x - s.scale) < 0.001) || size(s).w < 960) s.scale = 1;
        const p = value.split("x").map(Number);
        if ((p[0] / s.scale) % 1 || (p[1] / s.scale) % 1) s.scale = 1;
    }
    if (key === "main") for (const o of out) o.main = o.id === id;
    if (key === "enabled" && value) s.mirror = "";
    if (key === "enabled" || key === "mirror") {
        for (const o of out) if (o.mirror === s.name && !shown(s)) o.mirror = "";
        if (!out.some(o => o.main && shown(o))) {
            for (const o of out) o.main = false;
            const f = out.find(shown); if (f) f.main = true;
        }
    }
    if (shown(s) && !wasShown) {                  // back on: to the right of the others
        s.x = Math.max(0, ...out.filter(o => o.id !== id && shown(o)).map(o => box(o).x + box(o).w)); s.y = 0;
    }
    const now = size(s);
    if (shown(s) && wasShown && (now.w !== before.w || now.h !== before.h))
        for (const o of out) {                    // neighbours slide along with the edge that moved
            if (o.id === id || !shown(o)) continue;
            if (o.x >= s.x + before.w) o.x += now.w - before.w;
            else if (o.y >= s.y + before.h) o.y += now.h - before.h;
        }
    return settle(out);
}
function best(list, id) {
    const s = find(list, id);
    return change(change(list, id, "res", s.modes[0].res), id, "hz", s.modes[0].hz[0]);
}
