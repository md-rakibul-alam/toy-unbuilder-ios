// Copies toys, levels, sounds and test recordings from the web game (../toy-unbuilder) into this project.
// Run it again whenever the web game's toys or levels change:  node tools/export-data.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
const here = path.dirname(fileURLToPath(import.meta.url)), web = path.join(here, '../../toy-unbuilder/'), out = path.join(here, '..');
const from = (p) => import(pathToFileURL(path.join(web, p)));
const THREE = await from('node_modules/three/build/three.module.js');
const { TOYS, buildToy, kit } = await from('src/toys.js');
const { PLAN, ITEMS, FINISH } = await from('src/plan.js');
const { Game, rng, stacked } = await from('src/logic.js');
const LEVELS = JSON.parse(fs.readFileSync(path.join(web, 'src/levels.json')));
const r4 = (a) => a.map(x => Math.round(x * 1e5) / 1e5 || 0);

/* ---------- toys: every shape as [kind, sizes, colour, look, position, rotation, scale] */
const mat = (c, o) => Object.assign(new THREE.MeshBasicMaterial({ side: 2 }), { userData: { c, o: o ?? 0 } });
function shape(m) {
  const g = m.geometry, p = g.parameters; let kind, size;
  switch (g.type) {
    case 'SphereGeometry': [kind, size] = p.phiLength < 6 ? ['half', []] : ['ball', []]; break;
    case 'CylinderGeometry': [kind, size] = ['cyl', [p.radiusTop, p.radiusBottom, p.height]]; break;
    case 'ConeGeometry': [kind, size] = ['cyl', [0, p.radius, p.height]]; break;
    case 'CapsuleGeometry': [kind, size] = ['cap', [p.radius, p.height ?? p.length]]; break;
    case 'TorusGeometry': [kind, size] = ['tor', [p.radius, p.tube, p.arc]]; break;
    case 'LatheGeometry': [kind, size] = ['lathe', p.points.flatMap(q => [q.x, q.y])]; break;
    default: {
      if (!/Box/.test(g.type)) throw new Error('unknown shape ' + g.type);
      g.computeBoundingBox(); const s = g.boundingBox.getSize(new THREE.Vector3());
      const rad = p.radius ?? g.userData.radius; if (rad === undefined) throw new Error('box without radius ' + JSON.stringify(p));
      [kind, size] = ['box', [s.x, s.y, s.z, rad]];
    }
  }
  if (size.some(x => !Number.isFinite(x))) throw new Error('bad size ' + g.type + JSON.stringify(p));
  const pos = new THREE.Vector3(), q = new THREE.Quaternion(), s = new THREE.Vector3(); m.matrixWorld.decompose(pos, q, s);
  return [kind, r4(size), m.material.userData.c, m.material.userData.o, r4(pos.toArray()), r4(q.toArray()), r4(s.toArray())];
}
function record(group) {
  group.updateMatrixWorld(true); const shapes = [], eyes = [];
  const walk = (o) => {
    if (o.userData.eye) { eyes.push(r4([...o.position.toArray(), o.rotation.y, o.children.find(c => c.userData.pupil).userData.pupil])); return; }
    if (o.isMesh) shapes.push(shape(o));
    o.children.forEach(walk);
  };
  walk(group); return { shapes, eyes };
}
const built = TOYS.map(d => buildToy(d, mat));
const toys = TOYS.map((d, t) => {
  const g = new THREE.Group(); d.surprise(kit(g, mat));
  return {
    name: d.name, kind: d.kind, bg: d.bg, lines: d.lines, prize: d.prize, at: d.at || [0, 0, 0], surprise: record(g),
    parts: d.parts.map(p => { const b = built[t].parts[p.id]; return { id: p.id, holds: p.holds, out: r4(b.out.toArray()), ...record(b.group) }; }),
    screws: built[t].screws.map(s => ({ part: s.part, pos: r4(s.pos.toArray()), normal: r4(s.normal.toArray()), blockers: s.blockers })),
  };
});
const save = (f, v) => { fs.writeFileSync(path.join(out, f), v); console.log(f, (v.length / 1024).toFixed(0) + ' KB'); };
save('data/toys.json', '[\n' + toys.map(t => JSON.stringify(t)).join(',\n') + '\n]\n');
save('data/levels.json', '[\n' + LEVELS.map(l => JSON.stringify(l)).join(',\n') + '\n]\n');
save('data/plan.json', JSON.stringify({ finish: FINISH, plan: PLAN, items: ITEMS }));
console.log('shapes per toy', toys.map(t => t.parts.reduce((n, p) => n + p.shapes.length + p.eyes.length * 3, 0) + t.surprise.shapes.length).join(' '));

/* ---------- recordings: random games, bad taps included, that the Godot rules must repeat exactly */
const say = (e) => ({ place: () => `P${e.screw},${e.box},${e.hole}`, slot: () => `S${e.screw},${e.slot}`, move: () => `M${e.screw},${e.slot},${e.box},${e.hole}`, done: () => `D${e.box},${e.next ?? '-'}`,
  pop: () => 'O' + e.part, reveal: () => 'R' + e.screw, unlock: () => `U${e.screw},${e.key}`, win: () => 'W', lose: () => 'L' })[e.t]();
const tell = (r) => (r.ok ? r.out.join('+') + ' ' + r.events.map(say).join(' ') : 'X' + r.reason + (r.by ?? r.key ?? r.left ?? r.mate ?? r.top ?? ''));
const games = LEVELS.flatMap((lv, n) => [0, 1, 2].map(kind => {
  const toy = stacked(built[PLAN[n].toy], lv.stack), g = new Game(toy, lv), r = rng(n * 3 + kind), taps = [], log = [];
  const go = (i) => { taps.push(i); const x = g.tap(i); log.push(tell(x) + ' ' + g.availableList().join('.')); return x.ok && x.events.at(-1).t === 'lose'; };
  if (kind === 0) for (const i of lv.order) { if (!g.removed.has(i)) go(i); }
  else for (let k = 0; k < 400 && !g.won; k++) {
    const a = g.availableList(), m = a.filter(i => g.boxFor(lv.colors[i]) >= 0), pick = (l) => l[Math.floor(r() * l.length)];
    if (go(r() < 0.2 || !a.length ? Math.floor(r() * toy.screws.length) : m.length && r() < 0.85 ? pick(m) : pick(a))) { if (g.slots.length > (lv.slots ?? 5) + 1) break; g.addSlots(1); taps.push(-1); log.push('+'); }
  }
  return { n, taps, log, won: g.won, peak: g.peak };
}));
save('tests/games.json', JSON.stringify(games));

/* ---------- sounds, the same synthesis as the web game's audio.js */
const RATE = 32000, SCALE = [0, 2, 4, 7, 9], hz = (n) => 392 * 2 ** ((SCALE[((n % 5) + 5) % 5] + 12 * Math.floor(n / 5)) / 12);
let buf, loop = 0; const rnd = rng(5);
const put = (i, v) => { if (loop) i %= loop; while (buf.length <= i) buf.push(0); buf[i] += v; };
const WAVE = { sine: p => Math.sin(p * 2 * Math.PI), triangle: p => 1 - 4 * Math.abs(((p + 0.25) % 1) - 0.5), square: p => (p % 1 < 0.5 ? 1 : -1), sawtooth: p => 2 * ((p + 0.5) % 1) - 1 };
function tone(f, { t = 0, d = 0.2, v = 0.3, type = 'sine', to } = {}) {
  let ph = 0; const s = Math.round(t * RATE), n = Math.floor(d * RATE);
  for (let i = 0; i < n; i++) { const x = i / RATE, gain = x < 0.006 ? v * x / 0.006 : v * (0.0001 / v) ** ((x - 0.006) / (d - 0.006)); put(s + i, WAVE[type](ph) * gain); ph += f * (to ? (to / f) ** (x / d) : 1) / RATE; }
}
function noise({ t = 0, d = 0.12, v = 0.3, f = 1200, q = 1 } = {}) {
  const w = 2 * Math.PI * f / RATE, al = Math.sin(w) / (2 * q), a0 = 1 + al, b0 = al / a0, a1 = -2 * Math.cos(w) / a0, a2 = (1 - al) / a0; let x1 = 0, x2 = 0, y1 = 0, y2 = 0; const s = Math.round(t * RATE);
  for (let i = 0; i < d * RATE; i++) { const x = rnd() * 2 - 1, y = b0 * x - b0 * x2 - a1 * y1 - a2 * y2; x2 = x1; x1 = x; y2 = y1; y1 = y; put(s + i, y * v * (0.0001 / v) ** (i / RATE / d)); }
}
const src = fs.readFileSync(path.join(web, 'src/audio.js'), 'utf8'), sfx = new Function('tone', 'noise', 'hz', src.match(/export const sfx = (\{[\s\S]*?\n\});/)[0].replace('export const sfx =', 'return'))(tone, noise, hz);
function wav(name, make, len = 0) {
  buf = []; loop = len; make(); const b = Buffer.alloc(44 + buf.length * 2);
  b.write('RIFF', 0); b.writeUInt32LE(36 + buf.length * 2, 4); b.write('WAVEfmt ', 8); b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22); b.writeUInt32LE(RATE, 24); b.writeUInt32LE(RATE * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34); b.write('data', 36); b.writeUInt32LE(buf.length * 2, 40);
  let peak = 0; buf.forEach((v, i) => { v *= 0.5; peak = Math.max(peak, Math.abs(v)); b.writeInt16LE(Math.round(Math.max(-1, Math.min(1, v)) * 32767), 44 + i * 2); });
  fs.writeFileSync(path.join(out, 'sounds', name + '.wav'), b); return `${name} ${(buf.length / RATE).toFixed(2)}s/${peak.toFixed(2)}`;
}
const made = Object.keys(sfx).filter(k => k !== 'plink' && k !== 'star').map(k => wav(k, sfx[k]));
for (let n = 0; n <= 20; n++) made.push(wav('plink' + n, () => sfx.plink(n)));
for (let n = 0; n < 3; n++) made.push(wav('star' + n, () => sfx.star(n)));
const TUNE = new Function('return ' + src.match(/const TUNE = (\[[^\]]*\])/)[1])();
made.push(wav('music', () => TUNE.forEach((n, i) => { const t = i * 0.21; if (n !== null) tone(hz(n), { t, d: 0.4, v: 0.5, type: 'triangle' }); if (i % 8 === 0) tone(hz([0, 3, 1, 2][i / 8]) / 4, { t, d: 0.7, v: 0.8 }); }), Math.round(32 * 0.21 * RATE)));
console.log(made.join(', '));
