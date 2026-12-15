/** Local 3D garage geometry: meshes, Portuguese paint, projection. No network and no GPU context. */

const NEUTRAL = {hull: '#e4e8ee', accent: null, neutral: true, label: ''};

const PHRASES = [
  ['azul marinho', '#16325c'],
  ['azul royal', '#1f4fa3'],
  ['azul rei', '#1f4fa3'],
  ['azul celeste', '#7eb6e6'],
  ['azul piscina', '#1aa7b8'],
  ['azul claro', '#8ec4ee'],
  ['azul bebe', '#a9d4f5'],
  ['azul escuro', '#16325c'],
  ['verde limao', '#b5dc45'],
  ['verde lima', '#9ccc3c'],
  ['verde agua', '#3fbfae'],
  ['verde escuro', '#0f5c34'],
  ['verde claro', '#8ed39a'],
  ['vermelho escuro', '#8e1b24'],
  ['vermelho claro', '#f08a8a'],
  ['amarelo ouro', '#e2b43a'],
  ['amarelo claro', '#ffe56a'],
  ['laranja escuro', '#d85a12'],
  ['cinza claro', '#d5dbe3'],
  ['cinza escuro', '#5c6570'],
  ['branco gelo', '#f7f9fc'],
  ['off white', '#f4f1ea'],
  ['verde', '#1f8a45'],
  ['azul', '#1e5aa8'],
  ['vermelho', '#d22630'],
  ['amarelo', '#f0c400'],
  ['laranja', '#f07a14'],
  ['preto', '#1b1e24'],
  ['branco', '#f5f7fb'],
  ['cinza', '#b7c0ca'],
  ['prata', '#d5dbe3'],
  ['grafite', '#3e4652'],
  ['chumbo', '#4a5360'],
  ['marinho', '#16325c'],
  ['navy', '#16325c'],
  ['turquesa', '#14a3b0'],
  ['ciano', '#19b4c8'],
  ['rosa', '#e98ab0'],
  ['pink', '#e98ab0'],
  ['magenta', '#c43b78'],
  ['roxo', '#6b46a8'],
  ['lilas', '#b9a0d6'],
  ['violeta', '#7a4ea3'],
  ['marrom', '#8a5a32'],
  ['castanho', '#7a4a28'],
  ['bege', '#e4d2b0'],
  ['areia', '#e0cba2'],
  ['creme', '#f3e6c8'],
  ['marfim', '#f6efdc'],
  ['dourado', '#c6a15a'],
  ['ouro', '#c6a15a'],
  ['bronze', '#8d6239'],
  ['vinho', '#722033'],
  ['bordo', '#7a2436'],
  ['champagne', '#f2e4c4'],
  ['champanhe', '#f2e4c4'],
  ['gelo', '#f7f9fc'],
  ['perola', '#f6f3ee'],
  ['black', '#1b1e24'],
  ['white', '#f5f7fb'],
  ['red', '#d22630'],
  ['blue', '#1e5aa8'],
  ['green', '#1f8a45'],
  ['yellow', '#f0c400'],
  ['orange', '#f07a14'],
  ['grey', '#b7c0ca'],
  ['gray', '#b7c0ca'],
  ['lime', '#b5dc45'],
  ['gold', '#c6a15a'],
  ['silver', '#d5dbe3'],
  ['brown', '#8a5a32'],
  ['purple', '#6b46a8'],
].sort((a, b) => b[0].length - a[0].length);

const STAGES = new Map([
  ['stored', 'Guardada'],
  ['guardada', 'Guardada'],
  ['armazenada', 'Guardada'],
  ['requested', 'Solicitada'],
  ['solicitada', 'Solicitada'],
  ['solicitacao', 'Solicitada'],
  ['preparing', 'Preparando'],
  ['preparando', 'Preparando'],
  ['ready', 'Pronta'],
  ['pronta', 'Pronta'],
  ['navigating', 'Navegando'],
  ['navegando', 'Navegando'],
  ['ascent', 'Subida'],
  ['ascending', 'Subida'],
  ['subida', 'Subida'],
  ['returned', 'Retornada'],
  ['retornada', 'Retornada'],
]);

const HEAT_COLORS = ['#e7eef3', '#d3eadc', '#f4e4a6', '#f0c48c', '#e59a94'];
const LEVEL_ORDER = ['MPB', 'A', 'B', 'C', 'D', 'E', 'F', 'LANCHA-ESTACAO', 'LANCHAS-MPB', 'RESERVA-BONFIM', 'JET-FORA', 'BOX'];

export function fold(value) {
  return String(value ?? '')
    .normalize('NFD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/[^a-z0-9#]+/g, ' ')
    .trim();
}

function hasPhrase(text, phrase) {
  return new RegExp('(?:^| )' + phrase.replace(/ /g, ' ') + '(?: |$)').test(text);
}

export function hexToRgb(hex) {
  const n = parseInt(String(hex).replace('#', ''), 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

export function rgbToHex(r, g, b) {
  const c = (v) => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0');
  return '#' + c(r) + c(g) + c(b);
}

export function mixHex(a, b, t) {
  const A = hexToRgb(a);
  const B = hexToRgb(b);
  return rgbToHex(A[0] + (B[0] - A[0]) * t, A[1] + (B[1] - A[1]) * t, A[2] + (B[2] - A[2]) * t);
}

export function luminance(hex) {
  const [r, g, b] = hexToRgb(hex);
  return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
}

function documentColors(text) {
  const padded = ' ' + text + ' ';
  const hits = [];
  for (const [name, hex] of PHRASES) {
    const needle = ' ' + name + ' ';
    let from = 0;
    while (from < padded.length) {
      const at = padded.indexOf(needle, from);
      if (at < 0) break;
      hits.push({at, end: at + needle.length, hex, name});
      from = at + 1;
    }
  }
  hits.sort((a, b) => a.at - b.at || (b.end - b.at) - (a.end - a.at));
  const chosen = [];
  for (const hit of hits) {
    if (chosen.some((item) => hit.at < item.end && item.at < hit.end)) continue;
    chosen.push(hit);
  }
  return chosen;
}

export function paintOf(input) {
  const raw = String(input ?? '').trim();
  if (/^#[0-9a-f]{6}$/i.test(raw)) return {hull: raw.toLowerCase(), accent: null, neutral: false, label: raw};
  const text = fold(raw);
  if (!text || /^(nao|sem|desconhec|indefinid|n a|na|null|none|outro|personaliz|variad|multicol|divers|especial|indefinida)/.test(text)) {
    return {...NEUTRAL};
  }
  const colors = documentColors(text);
  if (!colors.length) return {...NEUTRAL};
  let hull = colors[0].hex;
  const phrase = colors[0].name;
  if (!phrase.includes('claro') && hasPhrase(text, 'claro')) hull = mixHex(hull, '#ffffff', 0.34);
  if (!phrase.includes('escuro') && !phrase.includes('marinho') && hasPhrase(text, 'escuro')) hull = mixHex(hull, '#12151c', 0.32);
  if (hasPhrase(text, 'metalico') || hasPhrase(text, 'metalizado') || hasPhrase(text, 'perolizado')) hull = mixHex(hull, '#e7edf3', 0.22);
  const second = colors[1];
  const accent = second && second.hex.toLowerCase() !== hull.toLowerCase() ? second.hex : null;
  return {hull, accent, neutral: false, label: raw};
}

const HEX6 = /^#[0-9a-f]{6}$/i;

function pickHex(value, fallback) {
  return typeof value === 'string' && HEX6.test(value.trim()) ? value.trim().toLowerCase() : fallback;
}

export function jetOverride(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const paint = {};
  for (const key of ['hull', 'panel', 'seat', 'hood']) {
    const hex = pickHex(raw[key], null);
    if (hex) paint[key] = hex;
  }
  return Object.keys(paint).length ? paint : null;
}

export function jetPaint(input, override) {
  const base = paintOf(input);
  const extra = jetOverride(override);
  const hull = extra?.hull || base.hull;
  const panel = extra?.panel || base.accent || (base.neutral ? '#f4f6f8' : '#f5f7fb');
  const seat = extra?.seat || (base.neutral ? '#2a2e34' : hull);
  const hood = extra?.hood || hull;
  return {
    hull,
    panel,
    seat,
    hood,
    accent: panel,
    bottom: mixHex(hull, '#10141c', base.neutral ? 0.02 : 0.07),
    neutral: base.neutral && !extra,
    label: base.label,
  };
}

export function kindOf(type) {
  const text = fold(type);
  if (!text) return 'unknown';
  if (/catamara|catamaran/.test(text)) return 'catamaran';
  if (/jet ski|jetski|moto aquatica|moto de agua|personal water|\bpwc\b|wave runner|waverunner/.test(text)) return 'jetski';
  if (/lancha|barco|iate|veleiro|escuna|bote|caiaque|kayak|banana|yacht|\bboat\b|ship|traineira|saveiro|rebocador/.test(text)) return 'boat';
  return 'unknown';
}

export function stageLabel(stage) {
  if (stage == null) return '';
  const text = fold(stage);
  if (!text) return '';
  if (STAGES.has(text)) return STAGES.get(text);
  const clean = String(stage).replace(/\s+/g, ' ').trim();
  return clean.length <= 18 ? clean : '';
}

export function heatStep(value) {
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0) return 0;
  return Math.max(0, Math.min(4, Math.round(n)));
}

export function baySummary(slot, flags = {}) {
  const parts = ['Vaga ' + slot.code];
  if (!slot.occupied) parts.push('livre');
  else {
    parts.push(slot.name || 'sem nome');
    parts.push(slot.vessel_type || 'tipo não informado');
  }
  const stage = stageLabel(slot.stage);
  if (stage) parts.push(stage);
  if (slot.warning) parts.push('com alerta');
  if (slot.restricted) parts.push('ocupação restrita');
  if (flags.heat && slot.occupied) parts.push('uso ' + heatStep(slot.heat) + ' de 4');
  if (flags.selected) parts.push('selecionada');
  if (flags.highlighted) parts.push('destacada');
  return parts.join(', ');
}

function sub(a, b) { return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]; }
function add(a, b) { return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]; }
function mul(a, s) { return [a[0] * s, a[1] * s, a[2] * s]; }
function dot(a, b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
function cross(a, b) {
  return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
}
function norm(a) {
  const l = Math.hypot(a[0], a[1], a[2]) || 1;
  return [a[0] / l, a[1] / l, a[2] / l];
}
function centroid(pts) {
  let x = 0, y = 0, z = 0;
  for (const p of pts) { x += p[0]; y += p[1]; z += p[2]; }
  const n = pts.length || 1;
  return [x / n, y / n, z / n];
}
function faceNormal(pts) {
  const a = pts[0], b = pts[1], c = pts[2];
  return norm(cross(sub(b, a), sub(c, a)));
}
function area(pts) {
  const a = pts[0], b = pts[1], c = pts[2];
  const cr = cross(sub(b, a), sub(c, a));
  return Math.hypot(cr[0], cr[1], cr[2]);
}
function smoothstep(e0, e1, x) {
  const t = Math.max(0, Math.min(1, (x - e0) / ((e1 - e0) || 1)));
  return t * t * (3 - 2 * t);
}

function orient(faces, inside) {
  return faces.map((face) => {
    if (area(face.pts) < 1e-7) return null;
    const c = centroid(face.pts);
    const n = faceNormal(face.pts);
    const pts = dot(n, sub(c, inside)) < 0 ? [...face.pts].reverse() : face.pts;
    return {mat: face.mat, pts, cast: face.cast !== false};
  }).filter(Boolean);
}

function loft(rings, matOf, caps) {
  const faces = [];
  for (let i = 0; i < rings.length - 1; i++) {
    const a = rings[i];
    const b = rings[i + 1];
    const n = a.length;
    const t = i / (rings.length - 1);
    for (let k = 0; k < n; k++) {
      const k2 = (k + 1) % n;
      const pts = [a[k], b[k], b[k2], a[k2]];
      if (area(pts) < 1e-7) continue;
      faces.push({pts, mat: matOf(t, k), cast: true});
    }
  }
  if (caps) {
    faces.push({pts: [...rings[0]].reverse(), mat: caps[0], cast: true});
    faces.push({pts: [...rings[rings.length - 1]], mat: caps[1], cast: true});
  }
  return faces;
}

function box(cx, cy, cz, sx, sy, sz, mat, cast = false) {
  const x0 = cx - sx / 2, x1 = cx + sx / 2;
  const y0 = cy - sy / 2, y1 = cy + sy / 2;
  const z0 = cz - sz / 2, z1 = cz + sz / 2;
  const p = (x, y, z) => [x, y, z];
  return orient([
    {pts: [p(x0, y0, z1), p(x1, y0, z1), p(x1, y1, z1), p(x0, y1, z1)], mat, cast},
    {pts: [p(x1, y0, z0), p(x0, y0, z0), p(x0, y1, z0), p(x1, y1, z0)], mat, cast},
    {pts: [p(x0, y1, z0), p(x1, y1, z0), p(x1, y1, z1), p(x0, y1, z1)], mat, cast},
    {pts: [p(x0, y0, z1), p(x1, y0, z1), p(x1, y0, z0), p(x0, y0, z0)], mat, cast},
    {pts: [p(x1, y0, z0), p(x1, y0, z1), p(x1, y1, z1), p(x1, y1, z0)], mat, cast},
    {pts: [p(x0, y0, z1), p(x0, y0, z0), p(x0, y1, z0), p(x0, y1, z1)], mat, cast},
  ], [cx, cy, cz]);
}

function cylinder(a, b, r, mat, sides = 8, cast = false) {
  const axis = sub(b, a);
  const len = Math.hypot(axis[0], axis[1], axis[2]) || 1;
  const dir = mul(axis, 1 / len);
  const tmp = Math.abs(dir[1]) < 0.9 ? [0, 1, 0] : [1, 0, 0];
  const u = norm(cross(dir, tmp));
  const v = norm(cross(dir, u));
  const ringAt = (p) => {
    const ring = [];
    for (let i = 0; i < sides; i++) {
      const ang = (i / sides) * Math.PI * 2;
      ring.push(add(p, add(mul(u, Math.cos(ang) * r), mul(v, Math.sin(ang) * r))));
    }
    return ring;
  };
  const faces = loft([ringAt(a), ringAt(b)], () => mat, [mat, mat]);
  return orient(faces, mul(add(a, b), 0.5)).map((face) => ({...face, cast}));
}

function cushion(x0, x1, y, z, halfW, height, mat) {
  const rings = [];
  const steps = 8;
  const sides = 9;
  for (let i = 0; i <= steps; i++) {
    const t = i / steps;
    const x = x0 + (x1 - x0) * t;
    const taper = 0.72 + 0.28 * Math.sin(Math.PI * t);
    const ring = [];
    for (let k = 0; k < sides; k++) {
      const a = (k / sides) * Math.PI * 2;
      ring.push([x, y + Math.sin(a) * height * taper, z + Math.cos(a) * halfW * taper]);
    }
    rings.push(ring);
  }
  return orient(loft(rings, () => mat, [mat, mat]), [(x0 + x1) / 2, y, z]).map((face) => ({...face, cast: true}));
}

function sheenStrip(x0, x1, yOf, halfW) {
  const faces = [];
  const n = 7;
  for (let i = 0; i < n; i++) {
    const t0 = i / n;
    const t1 = (i + 1) / n;
    const xa = x0 + (x1 - x0) * t0;
    const xb = x0 + (x1 - x0) * t1;
    const w = halfW * Math.sin(Math.PI * ((t0 + t1) / 2));
    faces.push({
      pts: [[xa, yOf(t0) + 0.018, -w], [xb, yOf(t1) + 0.018, -w], [xb, yOf(t1) + 0.018, w], [xa, yOf(t0) + 0.018, -w + 2 * w]],
      mat: 'sheen',
      cast: false,
    });
  }
  return orient(faces, [ (x0 + x1) / 2, yOf(0.5) - 1, 0 ]).map((face) => ({...face, cast: false, mat: 'sheen'}));
}

function hullMesh({length, beam, stations, deckOf, keelOf, beamOf, matOf, cap}) {
  const rings = [];
  const x0 = -length / 2;
  for (let i = 0; i <= stations; i++) {
    const t = i / stations;
    const x = x0 + length * t;
    const b = Math.max(0.02, beamOf(t) * (beam / 2));
    const yd = deckOf(t);
    const yk = keelOf(t);
    const yChine = yk + (yd - yk) * 0.32;
    const yStripe = yChine + (yd - yChine) * 0.58;
    rings.push([
      [x, yd + 0.012, 0],
      [x, yd, b * 0.58],
      [x, yd - 0.015, b],
      [x, (yd + yStripe) / 2, b * 0.99],
      [x, yStripe, b * 0.96],
      [x, yChine, b * 0.84],
      [x, (yChine + yk) / 2, b * 0.4],
      [x, yk, 0],
      [x, (yChine + yk) / 2, -b * 0.4],
      [x, yChine, -b * 0.84],
      [x, yStripe, -b * 0.96],
      [x, (yd + yStripe) / 2, -b * 0.99],
      [x, yd - 0.015, -b],
      [x, yd, -b * 0.58],
    ]);
  }
  // Ring winding defines the exterior. A single interior point would flip
  // faces at the bow where the keel rises and the deck narrows.
  return loft(rings,matOf,cap).map(face=>face.pts.length===4 ? {...face,pts:face.pts.reverse()} : face);
}

function windshield(x, z0, z1, y, height, lean, segs = 9) {
  const frames = [];
  for (let i = 0; i <= segs; i++) {
    const t = i / segs;
    const z = z0 + (z1 - z0) * t;
    const arch = Math.sin(t * Math.PI);
    const yb = y + arch * 0.05;
    const top = yb + height * (0.78 + arch * 0.22);
    const inset = arch * 0.12;
    frames.push([
      [x + inset, yb, z],
      [x + inset - 0.028, yb, z],
      [x + inset - 0.028 - lean, top, z],
      [x + inset - lean, top, z],
    ]);
  }
  const faces = [];
  for (let i = 0; i < frames.length - 1; i++) {
    const a = frames[i];
    const b = frames[i + 1];
    for (let k = 0; k < 4; k++) {
      const k2 = (k + 1) % 4;
      faces.push({pts: [a[k], b[k], b[k2], a[k2]], mat: k === 2 ? 'sheen' : 'glass', cast: false});
    }
  }
  return orient(faces, [x - 0.4, y + height * 0.4, 0]).map((face) => ({...face, cast: false}));
}

function curveAt(samples, t) {
  const x = Math.max(0, Math.min(1, t));
  for (let i = 1; i < samples.length; i++) {
    if (x <= samples[i][0]) {
      const a = samples[i - 1];
      const b = samples[i];
      return a[1] + (b[1] - a[1]) * ((x - a[0]) / (b[0] - a[0] || 1));
    }
  }
  return samples[samples.length - 1][1];
}

function roundedSection(sample) {
  const {x, y, z, halfW, height} = sample;
  const h = height;
  const w = halfW;
  return [
    [x, y + h * 0.18, z - w],
    [x, y + h * 0.76, z - w * 0.95],
    [x, y + h, z - w * 0.48],
    [x, y + h, z + w * 0.48],
    [x, y + h * 0.76, z + w * 0.95],
    [x, y + h * 0.18, z + w],
    [x, y + h * 0.03, z + w * 0.42],
    [x, y + h * 0.03, z - w * 0.42],
  ];
}

function sculpt(samples, mat) {
  const rings = samples.map(roundedSection);
  const mid = samples[Math.floor(samples.length / 2)] || samples[0];
  return orient(loft(rings, () => mat, [mat, mat]), [mid.x, mid.y + mid.height * 0.35, mid.z]).map((face) => ({...face, cast: true}));
}

function buildJetski() {
  // Side profile of a current personal watercraft: square swim platform,
  // deep lower hull, horizontal side band, long seat, raised hood and low bars.
  const length = 3.32;
  const beam = 1.24;
  const stations = 32;
  const x0 = -length / 2;
  const beamFrac = [[0, 0.9], [0.05, 0.98], [0.16, 1], [0.4, 0.98], [0.58, 0.9], [0.72, 0.68], [0.84, 0.4], [0.92, 0.2], [1, 0.07]];
  const deckLine = [[0, 0.48], [0.08, 0.46], [0.28, 0.48], [0.5, 0.51], [0.66, 0.56], [0.8, 0.64], [0.92, 0.62], [1, 0.56]];
  const keelLine = [[0, 0.18], [0.14, 0.1], [0.38, 0.06], [0.58, 0.055], [0.74, 0.1], [0.86, 0.18], [0.94, 0.28], [1, 0.36]];
  const bandBotF = [[0, 0.4], [0.16, 0.46], [0.5, 0.48], [0.74, 0.56], [0.9, 0.66], [1, 0.74]];
  const bandTopF = [[0, 0.64], [0.16, 0.7], [0.5, 0.72], [0.74, 0.78], [0.9, 0.86], [1, 0.92]];
  const rings = [];
  for (let i = 0; i <= stations; i++) {
    const t = i / stations;
    const x = x0 + length * t;
    const b = Math.max(0.04, curveAt(beamFrac, t) * (beam / 2));
    const yd = curveAt(deckLine, t);
    const yk = curveAt(keelLine, t);
    const span = Math.max(0.08, yd - yk);
    const yBandT = yk + span * curveAt(bandTopF, t);
    const yBandB = yk + span * curveAt(bandBotF, t);
    const yChine = yk + span * 0.2;
    const yBelly = yk + span * 0.06;
    const half = [
      [x, yd + 0.012, 0],
      [x, yd + 0.004, b * 0.3],
      [x, yd - 0.012, b * 0.66],
      [x, yd + 0.004, b * 0.97],
      [x, yd - 0.012, b],
      [x, yBandT, b * 0.99],
      [x, (yBandT + yBandB) / 2, b * 0.984],
      [x, yBandB, b * 0.968],
      [x, (yBandB + yChine) / 2, b * 0.92],
      [x, yChine, b * 0.76],
      [x, yBelly, b * 0.38],
      [x, yk, 0],
    ];
    const mirror = half.slice(1, 11).reverse().map((p) => [p[0], p[1], -p[2]]);
    rings.push(half.concat(mirror));
  }
  const faces = loft(rings, (t, k) => {
    const s = k <= 11 ? k : 21 - k;
    const rear = t < 0.14;
    const bow = t > 0.6;
    const nose = t > 0.9;
    if (s <= 2) return rear ? 'rubber' : bow ? 'hood' : 'hull';
    if (s === 3) return rear ? 'rubber' : 'hull';
    if (s >= 4 && s <= 6) {
      if (t < 0.05) return 'rubber';
      if (nose) return 'hood';
      return 'panel';
    }
    return 'hull';
  }, ['rubber', 'hood']).map((face) => face.pts.length === 4 ? {...face, pts: [...face.pts].reverse()} : face);
  const xOf = (t) => x0 + length * t;
  const deckAt = (t) => curveAt(deckLine, t);
  faces.push(...box(xOf(0.055), deckAt(0.06) + 0.02, 0, 0.3, 0.02, 0.92, 'traction', true));
  faces.push(...cylinder([xOf(-0.012), 0.36, -0.3], [xOf(-0.012), 0.36, 0.3], 0.016, 'rubber', 6));
  faces.push(...cylinder([xOf(-0.012), 0.36, -0.3], [xOf(0.04), 0.28, -0.3], 0.014, 'rubber', 5));
  faces.push(...cylinder([xOf(-0.012), 0.36, 0.3], [xOf(0.04), 0.28, 0.3], 0.014, 'rubber', 5));
  faces.push(...cylinder([xOf(0.03), 0.18, 0], [xOf(-0.045), 0.17, 0], 0.05, 'metalDark', 8));
  faces.push(...sculpt([
    {x: xOf(0.17), y: deckAt(0.17) + 0.015, z: 0, halfW: 0.2, height: 0.13},
    {x: xOf(0.26), y: deckAt(0.26) + 0.02, z: 0, halfW: 0.22, height: 0.12},
    {x: xOf(0.4), y: deckAt(0.4) + 0.025, z: 0, halfW: 0.19, height: 0.1},
    {x: xOf(0.52), y: deckAt(0.52) + 0.02, z: 0, halfW: 0.15, height: 0.08},
    {x: xOf(0.61), y: deckAt(0.61) + 0.015, z: 0, halfW: 0.11, height: 0.055},
  ], 'seat'));
  const grabY = deckAt(0.19) + 0.2;
  faces.push(...cylinder([xOf(0.175), grabY, -0.1], [xOf(0.175), grabY, 0.1], 0.012, 'rubber', 6));
  faces.push(...cylinder([xOf(0.175), grabY, -0.1], [xOf(0.21), deckAt(0.21) + 0.12, -0.1], 0.01, 'rubber', 5));
  faces.push(...cylinder([xOf(0.175), grabY, 0.1], [xOf(0.21), deckAt(0.21) + 0.12, 0.1], 0.01, 'rubber', 5));
  for (const side of [-1, 1]) {
    faces.push(...box(xOf(0.4), deckAt(0.4) + 0.02, side * 0.34, 0.82, 0.018, 0.14, 'traction', true));
    faces.push(...box(xOf(0.08), deckAt(0.08) - 0.01, side * 0.52, 0.16, 0.05, 0.05, 'rubber'));
    faces.push(...box(xOf(0.16), deckAt(0.16) - 0.09, side * 0.58, 0.09, 0.028, 0.02, 'marker'));
    faces.push(...box(xOf(0.84), deckAt(0.84) - 0.07, side * 0.24, 0.08, 0.026, 0.018, 'marker'));
  }
  for (const side of [-1, 1]) {
    let prev = null;
    for (let i = 3; i <= 26; i++) {
      const t = i / stations;
      const next = [xOf(t), deckAt(t) + 0.008, side * curveAt(beamFrac, t) * (beam / 2)];
      if (prev) faces.push(...cylinder(prev, next, 0.011, 'rubber', 5));
      prev = next;
    }
  }
  faces.push(...sculpt([
    {x: xOf(0.63), y: deckAt(0.63) + 0.005, z: 0, halfW: 0.14, height: 0.05},
    {x: xOf(0.72), y: deckAt(0.72) - 0.005, z: 0, halfW: 0.18, height: 0.09},
    {x: xOf(0.82), y: deckAt(0.82) - 0.01, z: 0, halfW: 0.13, height: 0.1},
    {x: xOf(0.91), y: deckAt(0.91) - 0.015, z: 0, halfW: 0.07, height: 0.06},
    {x: xOf(0.97), y: deckAt(0.97) - 0.01, z: 0, halfW: 0.03, height: 0.03},
  ], 'hood'));
  for (const side of [-1, 1]) {
    const z = side * 0.16;
    for (let i = 0; i < 2; i++) {
      const x = xOf(0.76) + i * 0.05;
      const y = deckAt(0.78) + 0.05 + i * 0.012;
      faces.push(...orient([{
        pts: [[x, y, z], [x + 0.09, y + 0.045, z + side * 0.012], [x + 0.085, y + 0.062, z + side * 0.012], [x - 0.006, y + 0.016, z]],
        mat: 'rubber',
        cast: false,
      }], [x, y, 0]).map((face) => ({...face, cast: false})));
    }
  }
  faces.push(...windshield(xOf(0.66), -0.18, 0.18, deckAt(0.66) + 0.07, 0.14, 0.18, 2));
  faces.push(...box(xOf(0.7), deckAt(0.7) + 0.1, 0, 0.012, 0.045, 0.09, 'screen'));
  const barX = xOf(0.59);
  const barY = deckAt(0.59) + 0.24;
  faces.push(...cylinder([barX + 0.045, deckAt(0.62) + 0.07, 0], [barX, barY, 0], 0.018, 'metalDark', 8));
  faces.push(...cylinder([barX - 0.02, barY, -0.18], [barX + 0.012, barY + 0.01, 0.18], 0.016, 'metalDark', 8));
  faces.push(...cylinder([barX - 0.02, barY, -0.18], [barX - 0.055, barY - 0.01, -0.27], 0.024, 'rubber', 6));
  faces.push(...cylinder([barX + 0.012, barY, 0.18], [barX - 0.02, barY - 0.01, 0.27], 0.024, 'rubber', 6));
  for (const side of [-1, 1]) {
    faces.push(...cylinder([barX, barY, side * 0.08], [barX - 0.015, barY + 0.055, side * 0.16], 0.008, 'metalDark', 5));
    faces.push(...box(barX - 0.02, barY + 0.065, side * 0.17, 0.02, 0.028, 0.04, 'metal'));
  }
  faces.push(...box(xOf(0.985), deckAt(0.985), 0, 0.05, 0.035, 0.06, 'rubber'));
  faces.push(...box(0, 0.1, 0.28, 2.2, 0.06, 0.07, 'cradle'));
  faces.push(...box(0, 0.1, -0.28, 2.2, 0.06, 0.07, 'cradle'));
  faces.push(...box(-0.85, 0.08, 0.28, 0.07, 0.1, 0.09, 'cradle'));
  faces.push(...box(0.55, 0.08, 0.28, 0.07, 0.1, 0.09, 'cradle'));
  faces.push(...box(-0.85, 0.08, -0.28, 0.07, 0.1, 0.09, 'cradle'));
  faces.push(...box(0.55, 0.08, -0.28, 0.07, 0.1, 0.09, 'cradle'));
  return faces;
}

function buildBoat() {
  const length = 6.9;
  const deckAt = (t) => 0.94 + 0.04 * Math.sin(t * Math.PI) + t*t*0.14;
  const faces = hullMesh({
    length,
    beam: 2.46,
    stations: 28,
    deckOf: deckAt,
    keelOf: (t) => 0.13 + t**5*0.89,
    beamOf: (t) => {
      const nose = t**4.5;
      const hip = 0.91 + 0.09 * Math.sin(t*Math.PI);
      return hip * (1 - 0.985 * nose);
    },
    matOf: (_t, k) => {
      if (k === 0 || k === 13) return 'deck';
      if (k === 1 || k === 12 || k === 2 || k === 11) return 'topside';
      if (k === 3 || k === 10) return 'hull';
      if (k === 4 || k === 9) return 'stripe';
      return 'topside';
    },
    cap: ['bottom', 'topside'],
  });
  const xOf = (t) => -length / 2 + length * t;
  faces.push(...box(xOf(.33),1.035,0,3.78,.06,1.84,'wood'));
  for(let i=-5;i<=5;i++){
    faces.push(...box(xOf(.052),1.012,i*.165,.65,.055,.151,'wood'));
  }
  for(const side of [-1,1]){
    faces.push(...cushion(xOf(.12),xOf(.47),1.22,side*.81,.155,.22,'upholstery'));
    faces.push(...cushion(xOf(.18),xOf(.46),1.13,side*.57,.26,.105,'upholstery'));
    faces.push(...cushion(xOf(.675),xOf(.785),1.143,side*.305,.23,.085,'upholstery'));
    faces.push(...box(xOf(.475),1.3,side*.43,.11,.47,.5,'upholstery'));
    faces.push(...cylinder([xOf(.4),1.1,side*.96],[xOf(.61),1.48,side*.89],.038,'metalDark',6));
    faces.push(...cylinder([xOf(.61),1.48,side*.89],[xOf(.66),1.07,side*.89],.035,'metal',6));
    const glass=[[xOf(.4),1.1,side*.96],[xOf(.61),1.48,side*.89],[xOf(.66),1.07,side*.89]];
    faces.push({pts:side===1?glass.reverse():glass,mat:'glass'});
  }
  faces.push(...cushion(xOf(0.5), xOf(0.64), deckAt(0.57) + 0.16, 0.42, 0.22, 0.16, 'upholstery'));
  faces.push(...cushion(xOf(0.5), xOf(0.64), deckAt(0.57) + 0.16, -0.42, 0.22, 0.16, 'upholstery'));
  faces.push(...cushion(xOf(.13), xOf(.25),1.17,0,.85,.13,'upholstery'));
  faces.push(...box(xOf(.115),1.3,0,.14,.43,1.7,'upholstery'));
  faces.push(...box(xOf(0.55), deckAt(0.55) + 0.22, 0, 0.38, 0.28, 0.46, 'console'));
  faces.push(...box(xOf(0.55) + 0.12, deckAt(0.55) + 0.38, 0, 0.04, 0.12, 0.28, 'screen'));
  faces.push(...windshield(xOf(.66),-.89,.89,1.06,.5,.35));
  faces.push(...cylinder([xOf(.61),1.48,-.89],[xOf(.61),1.48,.89],.04,'metalDark',6));
  faces.push(...cylinder([xOf(0.48), deckAt(0.55) + 0.34, 0.16], [xOf(0.36), deckAt(0.55) + 0.4, 0.16], 0.025, 'metalDark', 6));
  faces.push(...torus([xOf(0.34), deckAt(0.55) + 0.42, 0.16], 0.13, 0.018, [1, 0.15, 0], 'metalDark'));
  faces.push(...sheenStrip(xOf(0.72), xOf(0.96), (u) => deckAt(0.72 + u * 0.24), 0.08));
  faces.push(...box(-0.2, 0.1, 0.55, 3.4, 0.08, 0.1, 'cradle'));
  faces.push(...box(-0.2, 0.1, -0.55, 3.4, 0.08, 0.1, 'cradle'));
  for (const z of [0.55, -0.55]) {
    for (const x of [-1.5, 1.1]) faces.push(...box(x, 0.07, z, 0.1, 0.12, 0.12, 'cradle'));
  }
  return faces;
}

function torus(center, radius, tube, normal, mat) {
  const nrm = norm(normal);
  const tmp = Math.abs(nrm[1]) < 0.85 ? [0, 1, 0] : [1, 0, 0];
  const u = norm(cross(nrm, tmp));
  const v = norm(cross(nrm, u));
  const segs = 10;
  const sides = 6;
  const frames = [];
  for (let i = 0; i < segs; i++) {
    const a = (i / segs) * Math.PI * 2;
    const radial = add(mul(u, Math.cos(a)), mul(v, Math.sin(a)));
    const c = add(center, mul(radial, radius));
    const side = norm(cross(nrm, radial));
    const ring = [];
    for (let k = 0; k < sides; k++) {
      const b = (k / sides) * Math.PI * 2;
      ring.push(add(c, add(mul(radial, Math.cos(b) * tube), mul(side, Math.sin(b) * tube))));
    }
    frames.push(ring);
  }
  frames.push(frames[0].map((p) => [...p]));
  return orient(loft(frames, () => mat), center).map((face) => ({...face, cast: false}));
}

function buildCatamaran() {
  const length = 7.3;
  const gap = 1.42;
  const faces = [];
  for (const side of [1, -1]) {
    const hull = hullMesh({
      length,
      beam: 0.82,
      stations: 15,
      deckOf: (t) => 0.7 + smoothstep(0.62, 1, t) * 0.34,
      keelOf: (t) => 0.14 + smoothstep(0.6, 1, t) * 0.38,
      beamOf: (t) => {
        const nose = smoothstep(0.62, 1, t);
        return (0.76 + 0.24 * Math.sin(Math.min(1, t / 0.5) * Math.PI)) * (1 - 0.96 * nose);
      },
      matOf: (_t, k) => (k <= 1 || k >= 12 ? 'topside' : k === 3 || k === 10 ? 'stripe' : k >= 6 && k <= 7 ? 'bottom' : 'hull'),
      cap: ['bottom', 'topside'],
    });
    for (const face of hull) {
      faces.push({...face, pts: face.pts.map((p) => [p[0], p[1], p[2] + side * gap])});
    }
    faces.push(...box(-0.15, 0.1, side * gap, 3.6, 0.07, 0.1, 'cradle'));
  }
  faces.push(...box(0.05, 0.9, 0, 4.5, 0.16, 3.05, 'deck', true));
  faces.push(...box(2.45, 0.78, 0, 1.55, 0.045, 1.7, 'net'));
  faces.push(...box(-0.05, 1.34, 0, 1.85, 0.7, 1.45, 'topside', true));
  faces.push(...box(-0.05, 1.48, 0.74, 1.45, 0.32, 0.045, 'glass'));
  faces.push(...box(-0.05, 1.48, -0.74, 1.45, 0.32, 0.045, 'glass'));
  faces.push(...windshield(0.92, -0.78, 0.78, 1.16, 0.58, 0.24));
  faces.push(...cushion(-1.35, -0.45, 1.12, 0.38, 0.32, 0.1, 'upholstery'));
  faces.push(...cushion(-1.35, -0.45, 1.12, -0.38, 0.32, 0.1, 'upholstery'));
  faces.push(...box(-2.7, 0.48, 0, 0.72, 0.08, 3.15, 'wood'));
  faces.push(...sheenStrip(1.15, 2.35, () => 0.86, 0.08));
  return faces;
}

function buildUnknown() {
  const length = 4.7;
  const faces = hullMesh({
    length,
    beam: 1.7,
    stations: 12,
    deckOf: (t) => 0.62 + smoothstep(0.7, 1, t) * 0.28,
    keelOf: (t) => 0.16 + smoothstep(0.7, 1, t) * 0.3,
    beamOf: (t) => (0.72 + 0.28 * Math.sin(Math.min(1, t / 0.55) * Math.PI)) * (1 - 0.94 * smoothstep(0.68, 1, t)),
    matOf: () => 'canvas',
    cap: ['canvas', 'canvas'],
  });
  faces.push(...box(0.1, 0.92, 0, 2.4, 0.28, 1.15, 'canvas', true));
  faces.push(...box(-0.2, 0.78, 0, 1.3, 0.08, 0.08, 'rubber'));
  faces.push(...box(0.7, 0.78, 0, 1.1, 0.08, 0.08, 'rubber'));
  faces.push(...box(0, 0.1, 0.4, 2.4, 0.07, 0.08, 'cradle'));
  faces.push(...box(0, 0.1, -0.4, 2.4, 0.07, 0.08, 'cradle'));
  return faces;
}

const MESHES = {
  jetski: buildJetski(),
  boat: buildBoat(),
  catamaran: buildCatamaran(),
  unknown: buildUnknown(),
};

export function meshStats(kind) {
  const mesh = MESHES[kind] || MESHES.unknown;
  const min = [Infinity, Infinity, Infinity];
  const max = [-Infinity, -Infinity, -Infinity];
  const materials = new Set();
  for (const face of mesh) {
    materials.add(face.mat);
    for (const p of face.pts) {
      for (let i = 0; i < 3; i++) {
        min[i] = Math.min(min[i], p[i]);
        max[i] = Math.max(max[i], p[i]);
      }
    }
  }
  return {
    faces: mesh.length,
    materials: [...materials].sort(),
    length: max[0] - min[0],
    beam: max[2] - min[2],
    height: max[1] - min[1],
    minX: min[0], maxX: max[0], minY: min[1], maxY: max[1], minZ: min[2], maxZ: max[2],
  };
}

export function craftMesh(kind) {
  return (MESHES[kind] || MESHES.unknown).map((face) => ({
    mat: face.mat,
    pts: face.pts.map((p) => [p[0], p[1], p[2]]),
  }));
}

function fitProjection(faces, cam, paint, width, height) {
  const viewW = Math.max(1, Number(width) || 1);
  const viewH = Math.max(1, Number(height) || 1);
  const colors = palette(paint && typeof paint === 'object' ? paint : NEUTRAL);
  const drawn = [];
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  for (const face of faces) {
    const normal = faceNormal(face.pts);
    if (dot(normal, norm(sub(cam.pos, centroid(face.pts)))) <= 0) continue;
    const pts = face.pts.map((p) => projectPoint(p, cam));
    if (pts.some((p) => !Number.isFinite(p.x) || !Number.isFinite(p.y) || p.depth < 0.2)) continue;
    for (const p of pts) {
      minX = Math.min(minX, p.x);
      minY = Math.min(minY, p.y);
      maxX = Math.max(maxX, p.x);
      maxY = Math.max(maxY, p.y);
    }
    const shaded = shade(face.mat, normal, norm(sub(cam.pos, centroid(face.pts))), colors);
    drawn.push({
      pts,
      fill: shaded.color,
      opacity: shaded.opacity,
      depth: pts.reduce((sum, p) => sum + p.depth, 0) / pts.length,
      layer: layerOf(face.mat),
    });
  }
  if (!drawn.length) return {width: viewW, height: viewH, paths: []};
  const boundsW = Math.max(1, maxX - minX);
  const boundsH = Math.max(1, maxY - minY);
  const margin = 12;
  const scale = Math.min((viewW - margin * 2) / boundsW, (viewH - margin * 2) / boundsH);
  const ox = (viewW - boundsW * scale) / 2 - minX * scale;
  const oy = (viewH - boundsH * scale) / 2 - minY * scale;
  const paths = drawn.sort((a, b) => {
    const delta = b.depth - a.depth;
    return Math.abs(delta) > 0.05 ? delta : a.layer - b.layer || delta;
  }).map((face) => ({
    d: pathFrom(face.pts.map((p) => ({x: p.x * scale + ox, y: p.y * scale + oy}))),
    fill: face.fill,
    opacity: face.opacity,
  }));
  return {width: viewW, height: viewH, paths};
}

export function renderCraft(kind, input, width, height, view = 'side') {
  const documentColor = input && typeof input === 'object' ? input.document : input;
  const override = input && typeof input === 'object' ? input.paint : null;
  const paint = kind === 'jetski' ? jetPaint(documentColor, override) : paintOf(documentColor);
  const faces = craftMesh(kind).filter((face) => face.mat !== 'cradle');
  const cam = view === 'three'
    ? makeCamera([0, 0.42, 0], 0.62, 0.42, 7.2, 9.4)
    : makeCamera([0, 0.46, 0], 0, 0.14, 11, 18);
  return fitProjection(faces, cam, paint, width, height);
}

export function culledCount(kind) {
  const mesh = MESHES[kind] || MESHES.unknown;
  const cam = makeCamera([0, 0.5, 0], -0.25, 0.95, 16, 18);
  let vis = 0;
  for (const face of mesh) if (frontFacing(face.pts, cam)) vis += 1;
  return {all: mesh.length, vis};
}

function cleanSlot(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const code = typeof raw.code === 'string' ? raw.code.trim() : '';
  const block = typeof raw.block === 'string' ? raw.block.trim() : '';
  if (!code || !block) return null;
  return {
    code,
    block,
    occupied: raw.occupied === true,
    name: typeof raw.name === 'string' && raw.name.trim() ? raw.name.trim() : null,
    vessel_type: typeof raw.vessel_type === 'string' && raw.vessel_type.trim() ? raw.vessel_type.trim() : null,
    hull_color: typeof raw.hull_color === 'string' && raw.hull_color.trim() ? raw.hull_color.trim() : null,
    paint: jetOverride(raw.paint),
    stage: typeof raw.stage === 'string' && raw.stage.trim() ? raw.stage.trim() : null,
    heat: heatStep(raw.heat),
    warning: raw.warning === true,
    restricted: raw.restricted === true,
  };
}

function compareCode(a, b) {
  return a.code.localeCompare(b.code, 'pt-BR', {numeric: true, sensitivity: 'base'});
}

function levelRank(block) {
  const key = block.toUpperCase();
  const index = LEVEL_ORDER.indexOf(key);
  return index < 0 ? LEVEL_ORDER.length + key.charCodeAt(0) : index;
}

function columnSize(slots, pair) {
  const kinds = slots.filter((slot) => slot.occupied).map((slot) => kindOf(slot.vessel_type));
  if (kinds.includes('catamaran')) return {depth: 9.4, pitch: 4.55};
  if (kinds.includes('boat') || kinds.includes('unknown')) return {depth: 8.7, pitch: 3.85};
  if (!kinds.length && !pair) return {depth: 8.2, pitch: 3.7};
  return {depth: 5.05, pitch: 2.72};
}

export function arrangeSlots(slots, pair, compact=false) {
  const clean = (Array.isArray(slots) ? slots : []).map(cleanSlot).filter(Boolean);
  const groups = new Map();
  for (const slot of clean) {
    const key = slot.block.toUpperCase();
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(slot);
  }
  for (const list of groups.values()) list.sort(compareCode);
  const keys = [...groups.keys()].sort((a, b) => levelRank(a) - levelRank(b) || a.localeCompare(b));
  let ordered = keys;
  if (pair) {
    const rest = keys.filter((key) => key !== 'A' && key !== 'B');
    ordered = [...(groups.has('A') ? ['A'] : []), ...(groups.has('B') ? ['B'] : []), ...rest];
  }
  const columns = [];
  const aisleGap = pair ? (compact ? 5.9 : 4.35) : 3.7;
  if (pair) {
    const left = groups.get('A') || [];
    const right = groups.get('B') || [];
    const leftSize = columnSize(left, true);
    const rightSize = columnSize(right, true);
    // Two jet cradles fit side by side in a wide bay. Never synthesize a
    // second space in the final row or squeeze an existing boat into one.
    for (const [side, block, facing, size] of [[left,'A',1,leftSize],[right,'B',-1,rightSize]]) {
      const lanes = !compact && side.length >= 6 && size.depth === 5.05 ? 2 : 1;
      if(lanes===2) size.pitch=3.55;
      for (let lane=0;lane<lanes;lane++) {
        const row=side.filter((_,i)=>i%lanes===lane);
        if (!row.length) continue;
        const inner=-facing*(aisleGap/2 + size.depth*lane);
        const outer=inner-facing*size.depth;
        columns.push({...placeColumn(row,block,facing,Math.min(inner,outer),Math.max(inner,outer),size),
          outerWall:lane===lanes-1});
      }
    }
    columns.sort((a,b)=>a.xOuter-b.xOuter);
    let cursor = (right.length ? aisleGap / 2 + rightSize.depth : aisleGap / 2) + aisleGap;
    for (const key of ordered) {
      if (key === 'A' || key === 'B') continue;
      const size = columnSize(groups.get(key), false);
      columns.push(placeColumn(groups.get(key), key, 1, cursor, cursor + size.depth, size));
      cursor += size.depth + aisleGap;
    }
  } else {
    for (const key of ordered) {
      const size = columnSize(groups.get(key), false);
      const spaces=groups.get(key);
      const split=spaces.length>=4 && !compact ? Math.ceil(spaces.length/2) : spaces.length;
      columns.push(placeColumn(spaces.slice(0,split), key, 1, -aisleGap/2-size.depth, -aisleGap/2, size));
      if (split<spaces.length) columns.push(placeColumn(spaces.slice(split), key, -1, aisleGap/2, aisleGap/2+size.depth, size));
    }
  }
  let x0 = Infinity, x1 = -Infinity, z0 = Infinity, z1 = -Infinity;
  for (const column of columns) {
    x0 = Math.min(x0, column.xOuter, column.xAisle);
    x1 = Math.max(x1, column.xOuter, column.xAisle);
    z0 = Math.min(z0, column.z0);
    z1 = Math.max(z1, column.z0 + column.count * column.pitch);
  }
  if (!columns.length) { x0 = -6; x1 = 6; z0 = 0; z1 = 8; }
  return {
    empty: clean.length === 0,
    pair: pair === true,
    columns,
    world: {x0: x0 - 1.5, x1: x1 + 1.5, z0: z0 - 1.35, z1: z1 + 1.7},
  };
}

function placeColumn(slots, block, facing, x0, x1, size) {
  const xOuter = facing > 0 ? x0 : x1;
  const xAisle = facing > 0 ? x1 : x0;
  const placed = slots.map((slot, index) => {
    const kind = slot.occupied ? kindOf(slot.vessel_type) : 'empty';
    const stats = kind === 'empty' ? null : meshStats(kind);
    const length = stats ? Math.max(0.4, stats.maxX - stats.minX) : 1.2;
    const bowX = xAisle - facing * 0.5;
    const sternX = bowX - facing * length;
    return {...slot, kind, bowX, sternX, cz: (index + 0.5) * size.pitch, length};
  });
  return {
    block,
    facing,
    depth: size.depth,
    pitch: size.pitch,
    count: slots.length,
    xOuter,
    xAisle,
    z0: 0,
    slots: placed,
  };
}

function makeCamera(target, yaw, pitch, dist, focal) {
  const cp = Math.cos(pitch), sp = Math.sin(pitch);
  const cy = Math.cos(yaw), sy = Math.sin(yaw);
  const pos = [target[0] + dist * cp * sy, target[1] + dist * sp, target[2] + dist * cp * cy];
  const forward = norm(sub(target, pos));
  let right = cross(forward, [0, 1, 0]);
  right = Math.hypot(right[0], right[1], right[2]) < 1e-5 ? [1, 0, 0] : norm(right);
  const up = cross(right, forward);
  return {pos, forward, right, up, focal};
}

function projectPoint(p, cam) {
  const rel = sub(p, cam.pos);
  const cx = dot(rel, cam.right);
  const cy = dot(rel, cam.up);
  const cz = dot(rel, cam.forward);
  const f = cam.focal / Math.max(0.2, cz);
  return {x: cx * f, y: -cy * f, depth: cz};
}

function frontFacing(pts, cam) {
  const c = centroid(pts);
  const n = faceNormal(pts);
  return dot(n, norm(sub(cam.pos, c))) > 0.05;
}

function palette(paint) {
  const hull = paint.hull;
  const light = luminance(hull);
  const accent = typeof paint.accent === 'string' ? paint.accent : '';
  const stripe = typeof paint.panel === 'string' ? paint.panel : (accent || (light > 0.8 ? '#8ea0b4' : mixHex(hull, '#10141c', 0.28)));
  return {
    hull,
    hood: typeof paint.hood === 'string' ? paint.hood : mixHex(hull, '#ffffff', light > 0.82 ? 0.04 : 0.08),
    topside: light > 0.78 ? mixHex(hull, '#ffffff', 0.45) : mixHex('#fbfcfe', hull, 0.1),
    deck: '#f7f5f2',
    bottom: typeof paint.bottom === 'string' ? paint.bottom : '#d5dde6',
    stripe,
    panel: stripe,
    traction: '#1c2026',
    seat: typeof paint.seat === 'string' ? paint.seat : '#24282e',
    upholstery: '#e7d3b1',
    glass: '#40677d',
    screen: '#9fd0ea',
    metal: '#e1e7ee',
    metalDark: '#5c6772',
    rubber: '#2b3036',
    wood: '#c6a36a',
    console: '#3d4753',
    wall: '#fbfcfe',
    floor: '#d7dee6',
    pad: '#e3e9ef',
    line: '#fbfcfe',
    cradle: '#9aa3ad',
    canvas: mixHex(hull, '#e7ebf0', 0.72),
    net: '#2c333b',
    sheen: '#ffffff',
    shadow: '#6a7586',
    ao: '#1c2430',
    marker: '#ef7a1a',
  };
}

const LIGHT = norm([-0.4, 0.84, -0.34]);

function shade(mat, normal, view, colors) {
  if (mat==='wall') return {color:normal[1]>.5?'#ffffff':normal[2]>.5?'#c0cbd9':'#d1dce7',opacity:1};
  if (mat === 'sheen') return {color: '#ffffff', opacity: 0.55};
  if (mat === 'shadow') return {color: colors.shadow, opacity: 0.32};
  if (mat === 'line') return {color: colors.line, opacity: 1};
  if (mat === 'ao') return {color: colors.ao, opacity: 0.1};
  if (mat === 'floor' || mat === 'pad') return {color: colors[mat] || colors.pad, opacity: 1};
  const base = colors[mat] || colors.hull;
  const ndl = Math.max(0, dot(normal, LIGHT));
  const body = mat === 'hull' || mat === 'hood' || mat === 'stripe' || mat === 'panel' || mat === 'seat' || mat === 'marker';
  const wrap = Math.min(1, (body ? 0.7 : 0.49) + ndl * (body ? 0.3 : 0.51));
  const half = norm(add(LIGHT, view));
  const glossy = mat === 'glass' || mat === 'screen' || mat === 'hull' || mat === 'hood' || mat === 'panel' || mat === 'topside' || mat === 'metal';
  const spec = Math.pow(Math.max(0, dot(normal, half)), glossy ? 36 : 18) * (body ? 0.14 : glossy ? 0.42 : 0.08);
  let color = scaleLight(base, wrap);
  if (spec > 0.08) color = mixHex(color, '#ffffff', Math.min(0.62, spec));
  const opacity = mat === 'glass' || mat === 'screen' ? 0.5 : 1;
  return {color, opacity};
}

function scaleLight(hex, light) {
  const [r, g, b] = hexToRgb(hex);
  const f = light / 0.78;
  if (f >= 1) {
    const t = Math.min(0.72, (f - 1) * 0.32);
    return rgbToHex(r + (255 - r) * t, g + (255 - g) * t, b + (255 - b) * t);
  }
  return rgbToHex(r * f, g * f, b * f);
}

function layerOf(mat) {
  if (mat === 'floor') return 0;
  if (mat === 'ao') return 1;
  if (mat === 'pad') return 2;
  if (mat === 'shadow') return 3;
  if (mat === 'line') return 4;
  if (mat === 'glass' || mat === 'screen' || mat === 'sheen') return 6;
  return 5;
}

function placeFaces(kind, facing, shiftX, cz) {
  const stats = meshStats(kind);
  const midZ = (stats.minZ + stats.maxZ) / 2;
  return (MESHES[kind] || MESHES.unknown).map((face) => ({
    mat: face.mat,
    cast: face.cast !== false,
    pts: face.pts.map((p) => [facing * p[0] + shiftX, p[1], facing * (p[2] - midZ) + cz]),
  }));
}

function convexHull(points) {
  const pts = points
    .map((p) => [p[0], p[2]])
    .sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  if (pts.length < 3) return pts.map((p) => [p[0], 0.02, p[1]]);
  const cross2 = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  const lower = [];
  for (const p of pts) {
    while (lower.length >= 2 && cross2(lower[lower.length - 2], lower[lower.length - 1], p) <= 0) lower.pop();
    lower.push(p);
  }
  const upper = [];
  for (let i = pts.length - 1; i >= 0; i--) {
    const p = pts[i];
    while (upper.length >= 2 && cross2(upper[upper.length - 2], upper[upper.length - 1], p) <= 0) upper.pop();
    upper.push(p);
  }
  lower.pop();
  upper.pop();
  return lower.concat(upper).map((p) => [p[0], 0.02, p[1]]);
}

function shadowOf(faces) {
  const pts = [];
  for (const face of faces) {
    if (!face.cast) continue;
    if (!['hull', 'hood', 'topside', 'bottom', 'stripe', 'seat', 'upholstery', 'canvas', 'deck', 'console', 'wood', 'traction'].includes(face.mat)) continue;
    for (const p of face.pts) {
      const dirY = -LIGHT[1];
      if (dirY >= -1e-4) continue;
      const t = (0.02 - p[1]) / dirY;
      pts.push([p[0] + (-LIGHT[0]) * t, p[1], p[2] + (-LIGHT[2]) * t]);
    }
  }
  return convexHull(pts);
}

function ellipse(cx, cz, rx, rz) {
  const pts = [];
  for (let i = 0; i < 14; i++) {
    const a = (i / 14) * Math.PI * 2;
    pts.push([cx + Math.cos(a) * rx, 0.025, cz + Math.sin(a) * rz]);
  }
  return pts;
}

function wallRun(x, z, sx, sz) {
  const h = 0.74;
  return [
    ...box(x, h / 2, z, sx, h, sz, 'wall'),
    {pts: [[x - sx / 2, 0.03, z - sz / 2 - 0.18], [x + sx / 2, 0.03, z - sz / 2 - 0.18], [x + sx / 2, 0.03, z + sz / 2 + 0.18], [x - sx / 2, 0.03, z + sz / 2 + 0.18]], mat: 'ao', cast: false},
  ];
}

function lineBox(x, z, sx, sz) {
  return box(x, 0.045, z, sx, 0.012, sz, 'line');
}

export function clampPan(x, y, viewW, viewH, stageW, stageH, zoom) {
  const z = clampZoom(zoom);
  const visW = stageW * z;
  const visH = stageH * z;
  const maxX = Math.max(0, (visW-viewW)/2);
  const maxY = Math.max(0, (visH-viewH)/2);
  return {
    x: Math.max(-maxX, Math.min(maxX, x)) || 0,
    y: Math.max(-maxY, Math.min(maxY, y)) || 0,
  };
}

export function clampZoom(zoom) {
  const n = Number(zoom);
  if (!Number.isFinite(n)) return 1;
  return Math.min(2, Math.max(0.6, n));
}

export function panToCenter(px, py, viewW, viewH, stageW, stageH, zoom) {
  const z = clampZoom(zoom);
  const x = -(px - stageW / 2) * z;
  const y = -(py - stageH / 2) * z;
  return clampPan(x || 0, y || 0, viewW, viewH, stageW, stageH, z);
}

function pathFrom(points) {
  let d = '';
  for (let i = 0; i < points.length; i++) {
    const x = Math.round(points[i].x * 10) / 10;
    const y = Math.round(points[i].y * 10) / 10;
    d += (i ? 'L' : 'M') + x + ' ' + y;
  }
  return d + 'Z';
}

export function composeScene(slots, pair, width, height, options = {}) {
  const viewW = Math.max(1, Number(width) || 1);
  const viewH = Math.max(1, Number(height) || 1);
  const heat = options.heat === true;
  const plan = arrangeSlots(slots, pair, viewW<560);
  const target = [
    (plan.world.x0 + plan.world.x1) / 2,
    0,
    (plan.world.z0 + plan.world.z1) / 2,
  ];
  const span = Math.max(plan.world.x1 - plan.world.x0, plan.world.z1 - plan.world.z0, 8);
  const dist = span * 2.15 + 6;
  const cam = makeCamera(target, 0, 0.88, dist, dist * 1.28);
  const ground = [];
  const shadows = [];
  const solids = [];
  const floor = [
    [plan.world.x0, 0, plan.world.z0],
    [plan.world.x1, 0, plan.world.z0],
    [plan.world.x1, 0, plan.world.z1],
    [plan.world.x0, 0, plan.world.z1],
  ];
  ground.push({pts: floor, mat: 'floor', paint: null});
  for (const column of plan.columns) {
    const zStart = column.z0;
    const zEnd = column.z0 + column.count * column.pitch;
    const xMin = Math.min(column.xOuter, column.xAisle);
    const xMax = Math.max(column.xOuter, column.xAisle);
    ground.push(...wallRun((xMin + xMax) / 2, zStart - 0.28, xMax - xMin + 0.4, 0.22).map((face) => ({...face, paint: null})));
    const outer = column.facing > 0 ? xMin : xMax;
    for (const x of [xMin,xMax]) ground.push(...box(x,.58,zStart-.21,.29,1.16,.45,'wall'));
    if(column.outerWall!==false) {
      for(let row=2;row<column.count;row+=2) ground.push(...box(outer,.56,zStart+row*column.pitch,.37,1.12,.34,'wall'));
    }
    if (column.outerWall!==false) ground.push(...wallRun(outer + (column.facing > 0 ? -0.2 : 0.2), (zStart + zEnd) / 2, 0.22, zEnd - zStart + 0.5).map((face) => ({...face, paint: null})));
    for (let i = 0; i <= column.count; i++) {
      ground.push(...lineBox((xMin + xMax) / 2, zStart + i * column.pitch, xMax - xMin, 0.08).map((face) => ({...face, paint: null})));
    }
    ground.push(...lineBox(xMin, (zStart + zEnd) / 2, 0.08, zEnd - zStart).map((face) => ({...face, paint: null})));
    ground.push(...lineBox(xMax, (zStart + zEnd) / 2, 0.08, zEnd - zStart).map((face) => ({...face, paint: null})));
    for (let i = 0; i < column.count; i++) {
      const slot = column.slots[i];
      const zA = zStart + i * column.pitch;
      const zB = zA + column.pitch;
      const padColor = heat && slot.occupied ? HEAT_COLORS[slot.heat] : null;
      ground.push({
        pts: [[xMin, 0.02, zA], [xMax, 0.02, zA], [xMax, 0.02, zB], [xMin, 0.02, zB]],
        mat: 'pad',
        paint: padColor,
      });
      if (!slot.occupied) continue;
      const stats = meshStats(slot.kind);
      const shiftX = slot.bowX - column.facing * stats.maxX;
      const faces = placeFaces(slot.kind, column.facing, shiftX, slot.cz);
      const paint = slot.kind === 'jetski' ? jetPaint(slot.hull_color, slot.paint) : paintOf(slot.hull_color);
      for (const face of faces) solids.push({...face, paint});
      const hullShadow = shadowOf(faces);
      if (hullShadow.length >= 3) shadows.push({pts: hullShadow, mat: 'shadow', paint: null});
      const reach = slot.kind === 'jetski' ? [1.15, 0.48] : slot.kind === 'catamaran' ? [2.4, 1.15] : [2.1, 0.8];
      shadows.push({pts: ellipse((slot.bowX + slot.sternX) / 2, slot.cz, reach[0], reach[1]), mat: 'shadow', paint: null});
    }
  }
  if (!plan.columns.length) {
    ground.push(...wallRun(0, plan.world.z0 + 0.2, 8, 0.22).map((face) => ({...face, paint: null})));
    ground.push(...wallRun(plan.world.x0 + 0.4, 4, 0.22, 6).map((face) => ({...face, paint: null})));
    ground.push(...wallRun(plan.world.x1 - 0.4, 4, 0.22, 6).map((face) => ({...face, paint: null})));
  }

  const samples = [];
  const remember = (pts) => { for (const p of pts) samples.push(p); };
  for (const bucket of [ground, shadows, solids]) {
    for (const face of bucket) remember(face.pts);
  }
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  const rawOf = new Map();
  const rawPoints = (pts) => pts.map((p) => {
    let projected = rawOf.get(p);
    if (!projected) {
      projected = projectPoint(p, cam);
      rawOf.set(p, projected);
    }
    return projected;
  });
  const allRaw = [];
  for (const p of samples) {
    const projected = projectPoint(p, cam);
    rawOf.set(p, projected);
    allRaw.push(projected);
    minX = Math.min(minX, projected.x);
    minY = Math.min(minY, projected.y);
    maxX = Math.max(maxX, projected.x);
    maxY = Math.max(maxY, projected.y);
  }
  const boundsW = Math.max(1, maxX - minX);
  const boundsH = Math.max(1, maxY - minY);
  const margin = 12;
  const fit = Math.min((viewW - margin * 2) / boundsW, (viewH - margin * 2) / boundsH);
  let bayRaw = 0;
  let baySamples = 0;
  for (const column of plan.columns) {
    for (const slot of column.slots) {
      const a = projectPoint([slot.bowX, 0, slot.cz - column.pitch / 2], cam);
      const b = projectPoint([slot.bowX, 0, slot.cz + column.pitch / 2], cam);
      bayRaw += Math.hypot(a.x - b.x, a.y - b.y);
      baySamples += 1;
    }
  }
  const rawBay = baySamples ? bayRaw / baySamples : 0;
  const minBay = plan.empty ? fit : Math.max(fit, rawBay > 0 ? Math.min((viewW - margin*2)/boundsW, 50 / rawBay) : fit);
  const scale = minBay;
  const contentW = boundsW * scale + margin * 2;
  const contentH = boundsH * scale + margin * 2;
  const stageW = Math.max(viewW, contentW);
  const stageH = Math.max(viewH, contentH);
  const ox = (stageW - boundsW * scale) / 2 - minX * scale;
  const oy = (stageH - boundsH * scale) / 2 - minY * scale;
  const mapPoint = (p) => {
    const raw = rawOf.get(p) || projectPoint(p, cam);
    return {x: raw.x * scale + ox, y: raw.y * scale + oy, depth: raw.depth};
  };
  const emit = (face) => {
    if (face.mat !== 'floor' && face.mat !== 'pad' && face.mat !== 'line' && face.mat !== 'shadow' && face.mat !== 'ao' && !frontFacing(face.pts, cam)) return null;
    const pts = face.pts.map(mapPoint);
    const colors = palette(face.paint && typeof face.paint === 'object' ? face.paint : NEUTRAL);
    if (typeof face.paint === 'string' && face.mat === 'pad') colors.pad = face.paint;
    const view = norm(sub(cam.pos, centroid(face.pts)));
    const normal = faceNormal(face.pts);
    const shaded = shade(face.mat, normal, view, colors);
    return {
      d: pathFrom(pts),
      fill: face.mat === 'floor' ? '@floor' : shaded.color,
      opacity: shaded.opacity,
      depth: pts.reduce((sum, p) => sum + p.depth, 0) / pts.length,
      layer: layerOf(face.mat),
    };
  };
  const sortFaces = (list) => list.map(emit).filter(Boolean).sort((a, b) => {
    const delta = b.depth - a.depth;
    if (Math.abs(delta) > 0.08) return delta;
    return a.layer - b.layer || delta;
  });
  const bays = [];
  const columns = [];
  for (const column of plan.columns) {
    const codes = [];
    for (const slot of column.slots) {
      const xMin = Math.min(column.xOuter, column.xAisle);
      const xMax = Math.max(column.xOuter, column.xAisle);
      const zA = slot.cz - column.pitch / 2;
      const zB = slot.cz + column.pitch / 2;
      const corners = [[xMin, 0.05, zA], [xMax, 0.05, zA], [xMax, 0.05, zB], [xMin, 0.05, zB]].map(mapPoint);
      const inAisle = pair && viewW<560;
      const labelWorld = inAisle ? [column.xAisle + column.facing*.1,0.2,slot.cz]
        : [column.xOuter + column.facing*0.16, 0.2, slot.cz - column.pitch*0.36];
      const label = mapPoint(labelWorld);
      const center = mapPoint([(xMin + xMax) / 2, 0.2, slot.cz]);
      const anchor = (label.x >= center.x) !== inAisle ? 'end' : 'start';
      const bayPx = Math.hypot(corners[0].x - corners[3].x, corners[0].y - corners[3].y);
      codes.push(slot.code);
      bays.push({
        code: slot.code,
        block: slot.block,
        kind: slot.kind,
        occupied: slot.occupied,
        name: slot.name,
        vesselType: slot.vessel_type,
        stage: slot.stage,
        stageText: stageLabel(slot.stage),
        warning: slot.warning,
        restricted: slot.restricted,
        heat: slot.heat,
        anchor,
        label: {x: label.x, y: label.y},
        center: {x: (corners[0].x + corners[2].x) / 2, y: (corners[0].y + corners[2].y) / 2},
        outline: corners.map((p) => Math.round(p.x * 10) / 10 + ',' + Math.round(p.y * 10) / 10).join(' '),
        codePx: Math.max(13, Math.min(20, bayPx * 0.2)),
      });
    }
    columns.push(codes);
  }
  return {
    width: stageW,
    height: stageH,
    empty: plan.empty,
    pair: plan.pair,
    ground: sortFaces(ground).sort((a,b)=>a.layer-b.layer),
    shadows: sortFaces(shadows),
    solids: sortFaces(solids),
    bays,
    columns,
    plan,
  };
}
