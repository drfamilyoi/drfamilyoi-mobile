// node build.js  ->  <file>.drawio and <file>.svg for every flow in flows.js.
// The .drawio files are the editable source; the SVG mirrors the same geometry
// so the PNG pasted in Report 6 matches what opens in draw.io.
const fs = require('fs');
const path = require('path');
const flows = require('./flows');

const LW = 240;          // lane width
const RH = 96;           // row height
const POOL_HEAD = 36;    // pool title bar
const LANE_HEAD = 32;    // lane title bar
const OX = 20, OY = 20;  // pool origin
const SIZE = { task: [184, 60], decision: [150, 76], start: [30, 30], end: [30, 30] };

const PALETTE = [
  { fill: '#dae8fc', stroke: '#6c8ebf' },
  { fill: '#d5e8d4', stroke: '#82b366' },
  { fill: '#ffe6cc', stroke: '#d79b00' },
  { fill: '#e1d5e7', stroke: '#9673a6' },
];
const LANE_COLOR = {
  'Admin': { fill: '#f8cecc', stroke: '#b85450' },
  'Admin (Web)': { fill: '#f8cecc', stroke: '#b85450' },
  'Payment Gateway': { fill: '#f5f5f5', stroke: '#666666' },
  'Pharmacist': { fill: '#e1d5e7', stroke: '#9673a6' },
  'Family Member': { fill: '#fff2cc', stroke: '#d6b656' },
};
const laneColor = (flow, i) => LANE_COLOR[flow.lanes[i]] || PALETTE[i % PALETTE.length];

const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

function layout(flow) {
  const rows = Math.max(...flow.nodes.map(n => n[2])) + 1;
  const bodyTop = OY + POOL_HEAD + LANE_HEAD;
  const width = flow.lanes.length * LW;
  const height = LANE_HEAD + rows * RH + 10;
  const nodes = {};
  for (const [id, lane, row, type, label = ''] of flow.nodes) {
    const [w, h] = SIZE[type];
    const cx = OX + lane * LW + LW / 2;
    const cy = bodyTop + row * RH + RH / 2;
    nodes[id] = { id, lane, row, type, label, w, h, cx, cy, x: cx - w / 2, y: cy - h / 2 };
  }
  return { rows, width, height, bodyTop, nodes };
}

const port = (n, side) => ({
  top: [n.cx, n.y], bottom: [n.cx, n.y + n.h], left: [n.x, n.cy], right: [n.x + n.w, n.cy],
}[side]);
const REL = { top: [0.5, 0], bottom: [0.5, 1], left: [0, 0.5], right: [1, 0.5] };

function route(L, e) {
  const [from, to, label = '', opt = {}] = e;
  const S = L.nodes[from], T = L.nodes[to];
  if (!S || !T) throw new Error(`bad edge ${from}->${to}`);
  let exit, entry, pts;
  if (opt.bus) {
    const laneX = OX + opt.bus.lane * LW;
    const bx = opt.bus.side === 'left' ? laneX + 14 : laneX + LW - 14;
    exit = opt.exit; entry = opt.entry;
    const a = port(S, exit), b = port(T, entry);
    pts = [a, [bx, a[1]], [bx, b[1]], b];
  } else if (S.lane === T.lane && T.row > S.row) {
    exit = 'bottom'; entry = 'top';
    pts = [port(S, exit), port(T, entry)];
  } else if (S.row === T.row) {
    exit = T.lane > S.lane ? 'right' : 'left'; entry = T.lane > S.lane ? 'left' : 'right';
    pts = [port(S, exit), port(T, entry)];
  } else if (T.row > S.row) {
    exit = opt.exit || 'bottom'; entry = 'top';
    const a = port(S, exit), b = port(T, entry);
    if (exit === 'bottom') {
      const gy = S.cy + RH / 2;
      pts = [a, [a[0], gy], [b[0], gy], b];
    } else pts = [a, [b[0], a[1]], b];
  } else {
    // back edge to another lane: leave sideways, enter from below
    exit = opt.exit || (T.lane > S.lane ? 'right' : 'left'); entry = 'bottom';
    const a = port(S, exit), b = port(T, entry);
    pts = [a, [b[0], a[1]], b];
  }
  return { from, to, label, exit, entry, pts, bus: !!opt.bus };
}

function wrap(text, maxChars) {
  const words = text.split(' ');
  const lines = [];
  let cur = '';
  for (const w of words) {
    if (cur && (cur + ' ' + w).length > maxChars) { lines.push(cur); cur = w; }
    else cur = cur ? cur + ' ' + w : w;
  }
  if (cur) lines.push(cur);
  return lines;
}

function drawio(flow, L, edges) {
  const c = [];
  const poolH = POOL_HEAD + L.height;
  c.push(`<mxCell id="pool" value="${esc(flow.figure.replace(/^Figure \d+: /, ''))}" style="swimlane;html=1;startSize=${POOL_HEAD};horizontal=1;fontStyle=1;fontSize=15;fillColor=#f5f5f5;strokeColor=#666666;" vertex="1" parent="1"><mxGeometry x="${OX}" y="${OY}" width="${L.width}" height="${poolH}" as="geometry"/></mxCell>`);
  flow.lanes.forEach((name, i) => {
    const col = laneColor(flow, i);
    c.push(`<mxCell id="lane${i}" value="${esc(name)}" style="swimlane;html=1;startSize=${LANE_HEAD};horizontal=1;fontStyle=1;fontSize=13;fillColor=${col.fill};strokeColor=${col.stroke};swimlaneFillColor=#ffffff;" vertex="1" parent="pool"><mxGeometry x="${i * LW}" y="${POOL_HEAD}" width="${LW}" height="${L.height}" as="geometry"/></mxCell>`);
  });
  for (const n of Object.values(L.nodes)) {
    const col = laneColor(flow, n.lane);
    const style = {
      task: `rounded=1;whiteSpace=wrap;html=1;arcSize=18;fillColor=#ffffff;strokeColor=${col.stroke};fontSize=12;`,
      decision: `rhombus;whiteSpace=wrap;html=1;fillColor=#fff2cc;strokeColor=#d6b656;fontSize=11;`,
      start: `ellipse;html=1;fillColor=#000000;strokeColor=#000000;`,
      end: `ellipse;html=1;shape=endState;fillColor=#000000;strokeColor=#000000;`,
    }[n.type];
    const rx = n.x - (OX + n.lane * LW), ry = n.y - (OY + POOL_HEAD);
    c.push(`<mxCell id="${n.id}" value="${esc(n.label)}" style="${style}" vertex="1" parent="lane${n.lane}"><mxGeometry x="${rx}" y="${ry}" width="${n.w}" height="${n.h}" as="geometry"/></mxCell>`);
  }
  edges.forEach((e, i) => {
    const [ex, ey] = REL[e.exit], [nx, ny] = REL[e.entry];
    const inner = e.pts.slice(1, -1).map(([x, y]) => `<mxPoint x="${x}" y="${y}"/>`).join('');
    c.push(`<mxCell id="e${i}" value="${esc(e.label)}" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;endArrow=block;endFill=1;strokeColor=#333333;fontSize=11;labelBackgroundColor=#ffffff;exitX=${ex};exitY=${ey};exitDx=0;exitDy=0;entryX=${nx};entryY=${ny};entryDx=0;entryDy=0;" edge="1" parent="1" source="${e.from}" target="${e.to}"><mxGeometry x="-0.6" relative="1" as="geometry">${inner ? `<Array as="points">${inner}</Array>` : ''}</mxGeometry></mxCell>`);
  });
  return `<mxfile host="drawio" type="device"><diagram id="${flow.file}" name="${esc(flow.figure.replace(/^Figure \d+: /, ''))}"><mxGraphModel dx="1200" dy="900" grid="1" gridSize="10" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="${L.width + 2 * OX}" pageHeight="${POOL_HEAD + L.height + 2 * OY}" math="0" shadow="0"><root><mxCell id="0"/><mxCell id="1" parent="0"/>${c.join('')}</root></mxGraphModel></diagram></mxfile>\n`;
}

function svg(flow, L, edges) {
  const W = L.width + 2 * OX, H = POOL_HEAD + L.height + 2 * OY;
  const o = [];
  o.push(`<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" font-family="Arial, Helvetica, sans-serif">`);
  o.push(`<defs><marker id="arr" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="#333"/></marker></defs>`);
  o.push(`<rect width="${W}" height="${H}" fill="#ffffff"/>`);
  o.push(`<rect x="${OX}" y="${OY}" width="${L.width}" height="${POOL_HEAD + L.height}" fill="#f5f5f5" stroke="#666"/>`);
  o.push(`<text x="${OX + L.width / 2}" y="${OY + 24}" text-anchor="middle" font-size="15" font-weight="bold" fill="#222">${esc(flow.figure.replace(/^Figure \d+: /, ''))}</text>`);
  flow.lanes.forEach((name, i) => {
    const col = laneColor(flow, i);
    const x = OX + i * LW, y = OY + POOL_HEAD;
    o.push(`<rect x="${x}" y="${y}" width="${LW}" height="${L.height}" fill="#ffffff" stroke="${col.stroke}"/>`);
    o.push(`<rect x="${x}" y="${y}" width="${LW}" height="${LANE_HEAD}" fill="${col.fill}" stroke="${col.stroke}"/>`);
    o.push(`<text x="${x + LW / 2}" y="${y + 21}" text-anchor="middle" font-size="13" font-weight="bold" fill="#222">${esc(name)}</text>`);
  });
  for (const e of edges) {
    const d = e.pts.map(([x, y], i) => `${i ? 'L' : 'M'}${x},${y}`).join(' ');
    o.push(`<path d="${d}" fill="none" stroke="#333" stroke-width="1.3" marker-end="url(#arr)"/>`);
  }
  for (const e of edges) {
    if (!e.label) continue;
    const [a, b] = e.pts;
    let lx, ly, anchor = 'start';
    if (e.bus) { // label beside the vertical trunk
      lx = e.pts[1][0] + 6; ly = (e.pts[1][1] + e.pts[2][1]) / 2 + 4;
    } else if (a[1] === b[1]) { // horizontal first segment
      const dir = b[0] > a[0] ? 1 : -1;
      lx = a[0] + dir * 10; ly = a[1] - 6; anchor = dir > 0 ? 'start' : 'end';
    } else { lx = a[0] + 6; ly = a[1] + 15; }
    const wch = e.label.length * 6.2 + 6;
    const rx = anchor === 'start' ? lx - 3 : lx - wch + 3;
    o.push(`<rect x="${rx}" y="${ly - 11}" width="${wch}" height="14" fill="#ffffff"/>`);
    o.push(`<text x="${lx}" y="${ly}" text-anchor="${anchor}" font-size="11" fill="#333" font-style="italic">${esc(e.label)}</text>`);
  }
  for (const n of Object.values(L.nodes)) {
    const col = laneColor(flow, n.lane);
    if (n.type === 'start') o.push(`<circle cx="${n.cx}" cy="${n.cy}" r="15" fill="#000"/>`);
    else if (n.type === 'end') o.push(`<circle cx="${n.cx}" cy="${n.cy}" r="15" fill="#fff" stroke="#000" stroke-width="1.5"/><circle cx="${n.cx}" cy="${n.cy}" r="10" fill="#000"/>`);
    else {
      if (n.type === 'task') o.push(`<rect x="${n.x}" y="${n.y}" width="${n.w}" height="${n.h}" rx="10" fill="#ffffff" stroke="${col.stroke}" stroke-width="1.5"/>`);
      else o.push(`<polygon points="${n.cx},${n.y} ${n.x + n.w},${n.cy} ${n.cx},${n.y + n.h} ${n.x},${n.cy}" fill="#fff2cc" stroke="#d6b656" stroke-width="1.5"/>`);
      const fs = n.type === 'task' ? 12 : 11;
      const lines = wrap(n.label, n.type === 'task' ? 27 : 16);
      const lh = fs + 3;
      const y0 = n.cy - (lines.length - 1) * lh / 2 + fs / 2 - 2;
      lines.forEach((ln, i) => o.push(`<text x="${n.cx}" y="${y0 + i * lh}" text-anchor="middle" font-size="${fs}" fill="#222">${esc(ln)}</text>`));
    }
  }
  o.push('</svg>\n');
  return { svg: o.join(''), W, H };
}

const dir = __dirname;
const manifest = [];
for (const flow of flows) {
  const L = layout(flow);
  const edges = flow.edges.map(e => route(L, e));
  fs.writeFileSync(path.join(dir, flow.file + '.drawio'), drawio(flow, L, edges));
  const { svg: s, W, H } = svg(flow, L, edges);
  fs.mkdirSync(path.join(dir, 'png'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'png', flow.file + '.svg'), s);
  manifest.push({ file: flow.file, figure: flow.figure, W, H });
}
fs.writeFileSync(path.join(dir, 'png', 'manifest.json'), JSON.stringify(manifest, null, 2));
console.log(manifest.map(m => `${m.file} ${m.W}x${m.H}`).join('\n'));
