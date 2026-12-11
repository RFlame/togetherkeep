// 图标几何与导出的公共函数。
//
// 源图形（artwork.svg）只允许三种元素，且都写成单行自闭合标签：
//   <rect x y width height rx fill [fill-opacity]>
//   <circle cx cy r fill>
//   <path d="M x y L x y ..." fill="none" stroke stroke-width stroke-linecap/linejoin>
// 颜色只用三个语义色，导出时按变体换成对应调色板：
//   #765014 = deep（品牌深金）  #26231d = ink（深墨）  #fffdf8 = paper（纸白）
// 同一份几何既渲染成 SVG（iOS / HarmonyOS / 预览图），也渲染成 VectorDrawable（Android）。

export const CANVAS = 1024;
export const ANDROID_VIEWPORT = 108;

const ROLE_BY_COLOR = {
  '#765014': 'deep',
  '#26231d': 'ink',
  '#fffdf8': 'paper',
};

export const PALETTES = {
  light: { deep: '#765014', ink: '#26231d', paper: '#fffdf8' },
  dark: { deep: '#765014', ink: '#f5cc77', paper: '#1e1d1a' },
};

export const BACKGROUND = { light: '#eed397', dark: null };

const num = (v) => parseFloat(v);
const fmt = (v) => String(Math.round(v * 100) / 100);

export function parseArtwork(text) {
  const shapes = [];
  for (const m of text.matchAll(/<(rect|circle|path)\b([^>]*?)\/>/g)) {
    const attrs = {};
    for (const a of m[2].matchAll(/([a-zA-Z-]+)="([^"]*)"/g)) attrs[a[1]] = a[2];
    shapes.push({ kind: m[1], ...attrs });
  }
  if (shapes.length === 0) throw new Error('artwork.svg 里没有解析到图形');
  return shapes;
}

function roleOf(color) {
  const role = ROLE_BY_COLOR[String(color).toLowerCase()];
  if (!role) throw new Error(`artwork.svg 里出现了未登记的颜色：${color}`);
  return role;
}

export function parsePoints(d) {
  const pts = [];
  for (const m of d.matchAll(/([ML])\s*(-?[\d.]+)[\s,]+(-?[\d.]+)/g)) {
    pts.push([parseFloat(m[2]), parseFloat(m[3])]);
  }
  if (pts.length < 2) throw new Error(`path 只支持 M/L 折线：${d}`);
  return pts;
}

export function normalize(shapes) {
  return shapes.map((s) => {
    const opacity = s['fill-opacity'] ? num(s['fill-opacity']) : 1;
    if (s.kind === 'rect') {
      return {
        kind: 'rect',
        x: num(s.x), y: num(s.y), w: num(s.width), h: num(s.height),
        rx: s.rx ? num(s.rx) : 0,
        role: roleOf(s.fill), opacity,
      };
    }
    if (s.kind === 'circle') {
      return { kind: 'circle', cx: num(s.cx), cy: num(s.cy), r: num(s.r), role: roleOf(s.fill), opacity };
    }
    const stroked = Boolean(s.stroke) && s.stroke !== 'none';
    return {
      kind: 'path',
      pts: parsePoints(s.d),
      stroked,
      strokeWidth: stroked ? num(s['stroke-width']) : 0,
      role: roleOf(stroked ? s.stroke : s.fill),
      opacity,
    };
  });
}

// ---------- 几何 ----------

function builder(scale = 1) {
  const f = (v) => fmt(v * scale);
  return {
    M: (x, y) => `M${f(x)} ${f(y)}`,
    L: (x, y) => `L${f(x)} ${f(y)}`,
    H: (x) => `H${f(x)}`,
    V: (y) => `V${f(y)}`,
    A: (r, large, sweep, x, y) => `A${f(r)} ${f(r)} 0 ${large} ${sweep} ${f(x)} ${f(y)}`,
    Z: () => 'Z',
  };
}

export function roundRectPath(b, x, y, w, h, r) {
  if (r <= 0) return `${b.M(x, y)}${b.H(x + w)}${b.V(y + h)}${b.H(x)}${b.Z()}`;
  return [
    b.M(x + r, y), b.H(x + w - r), b.A(r, 0, 1, x + w, y + r),
    b.V(y + h - r), b.A(r, 0, 1, x + w - r, y + h),
    b.H(x + r), b.A(r, 0, 1, x, y + h - r),
    b.V(y + r), b.A(r, 0, 1, x + r, y), b.Z(),
  ].join('');
}

export function circlePath(b, cx, cy, r) {
  return `${b.M(cx - r, cy)}${b.A(r, 0, 1, cx + r, cy)}${b.A(r, 0, 1, cx - r, cy)}${b.Z()}`;
}

export function polylinePath(b, pts) {
  return pts.map((p, i) => (i === 0 ? b.M(p[0], p[1]) : b.L(p[0], p[1]))).join('');
}

function sweepOf(from, mid, center) {
  const ax = from[0] - center[0];
  const ay = from[1] - center[1];
  const bx = mid[0] - center[0];
  const by = mid[1] - center[1];
  return ax * by - ay * bx > 0 ? 1 : 0;
}

// 圆头圆角折线的外轮廓，供单色层做镂空用。
export function strokeOutlinePath(b, pts, width) {
  const h = width / 2;
  const n = pts.length;
  const segs = [];
  for (let i = 0; i < n - 1; i++) {
    const dx = pts[i + 1][0] - pts[i][0];
    const dy = pts[i + 1][1] - pts[i][1];
    const len = Math.hypot(dx, dy);
    segs.push({ ux: dx / len, uy: dy / len, nx: -dy / len, ny: dx / len });
  }
  const at = (i, side, end) => {
    const s = segs[i];
    const p = end ? pts[i + 1] : pts[i];
    return [p[0] + side * s.nx * h, p[1] + side * s.ny * h];
  };
  const join = (j, side) => {
    const a = at(j - 1, side, true);
    const c = at(j, side, false);
    const s1 = segs[j - 1];
    const s2 = segs[j];
    const turn = (s1.ux * s2.uy - s1.uy * s2.ux) * side;
    if (turn > 0) {
      const det = s1.ux * s2.uy - s1.uy * s2.ux;
      const t = ((c[0] - a[0]) * s2.uy - (c[1] - a[1]) * s2.ux) / det;
      return { inner: true, corner: [a[0] + t * s1.ux, a[1] + t * s1.uy] };
    }
    return { inner: false, a, c };
  };
  const capSweep = (seg) => (seg.nx * seg.uy - seg.ny * seg.ux > 0 ? 1 : 0);

  let d = b.M(...at(0, 1, false));
  for (let i = 0; i < n - 1; i++) {
    if (i < n - 2) {
      const j = join(i + 1, 1);
      d += j.inner
        ? b.L(...j.corner)
        : b.L(...j.a) + b.A(h, 0, sweepOf(j.a, j.c, pts[i + 1]), ...j.c);
    } else {
      d += b.L(...at(i, 1, true));
    }
  }
  d += b.A(h, 0, capSweep(segs[n - 2]), ...at(n - 2, -1, true));
  for (let j = n - 2; j >= 1; j--) {
    const J = join(j, -1);
    d += J.inner
      ? b.L(...J.corner)
      : b.L(...J.c) + b.A(h, 0, sweepOf(J.c, J.a, pts[j]), ...J.a);
  }
  d += b.L(...at(0, -1, false));
  d += b.A(h, 0, capSweep(segs[0]), ...at(0, 1, false));
  return d + b.Z();
}

// 两个等半径圆并集的外轮廓。
export function circleUnionPath(b, c1, c2, r) {
  const dx = c2[0] - c1[0];
  const dy = c2[1] - c1[1];
  const d = Math.hypot(dx, dy);
  const h = Math.sqrt(r * r - (d / 2) * (d / 2));
  const mx = (c1[0] + c2[0]) / 2;
  const my = (c1[1] + c2[1]) / 2;
  const p1 = [mx + (-dy / d) * h, my + (dx / d) * h];
  const p2 = [mx - (-dy / d) * h, my - (dx / d) * h];
  const far1 = [c1[0] - (dx / d) * r, c1[1] - (dy / d) * r];
  const far2 = [c2[0] + (dx / d) * r, c2[1] + (dy / d) * r];
  return `${b.M(...p1)}${b.A(r, 1, sweepOf(p1, far1, c1), ...p2)}${b.A(r, 1, sweepOf(p2, far2, c2), ...p1)}${b.Z()}`;
}

// 后卡被前卡盖住后剩下的 L 形可见区域（假设后卡在前卡的右上方）。
// 内侧边界故意往卡片里多伸 8px：单色层里前后卡同色，重叠一点可以消掉抗锯齿接缝，
// 同时把前卡圆角处露出的那一小块后卡也填上。
export function backCardVisiblePath(b, back, front) {
  const { x: bx, y: by, w: bw, h: bh, rx: br } = back;
  const { x: fx, y: fy, w: fw } = front;
  const overlap = 8;
  return [
    b.M(bx + br, by),
    b.H(bx + bw - br), b.A(br, 0, 1, bx + bw, by + br),
    b.V(by + bh - br), b.A(br, 0, 1, bx + bw - br, by + bh),
    b.H(fx + fw - overlap),
    b.V(fy + overlap),
    b.H(bx),
    b.V(by + br), b.A(br, 0, 1, bx + br, by),
    b.Z(),
  ].join('');
}

// ---------- 单色层（Android 主题图标）----------
//
// 规则：最后一张大矩形是前卡，它之前的大矩形是后卡；前卡之后的图形全部在前卡上镂空。

function monochromePathData(shapes, b) {
  const cards = shapes.filter((s) => s.kind === 'rect' && s.h > 100);
  if (cards.length === 0) throw new Error('单色层需要至少一张卡片矩形');
  const front = cards[cards.length - 1];
  const back = cards.length > 1 ? cards[0] : null;
  const holes = shapes.slice(shapes.indexOf(front) + 1);

  const parts = [];
  const circles = holes.filter((h) => h.kind === 'circle');
  const merged = new Set();
  circles.forEach((a, i) => {
    if (merged.has(i)) return;
    const partner = circles.findIndex((c, j) => {
      if (j <= i || merged.has(j)) return false;
      return a.r === c.r && Math.hypot(a.cx - c.cx, a.cy - c.cy) < a.r + c.r;
    });
    if (partner === -1) {
      parts.push(circlePath(b, a.cx, a.cy, a.r));
      merged.add(i);
      return;
    }
    const c = circles[partner];
    parts.push(circleUnionPath(b, [a.cx, a.cy], [c.cx, c.cy], a.r));
    merged.add(i);
    merged.add(partner);
  });
  for (const h of holes) {
    if (h.kind === 'rect') parts.push(roundRectPath(b, h.x, h.y, h.w, h.h, h.rx));
    else if (h.kind === 'path') {
      parts.push(h.stroked ? strokeOutlinePath(b, h.pts, h.strokeWidth) : `${polylinePath(b, h.pts)}${b.Z()}`);
    }
  }

  return {
    back: back ? backCardVisiblePath(b, back, front) : null,
    front: roundRectPath(b, front.x, front.y, front.w, front.h, front.rx) + parts.join(''),
  };
}

// ---------- SVG 输出 ----------

function shapeToSvg(s, palette) {
  const color = palette[s.role];
  const alpha = s.opacity < 1 ? ` fill-opacity="${s.opacity}"` : '';
  if (s.kind === 'rect') {
    const rx = s.rx > 0 ? ` rx="${s.rx}"` : '';
    return `<rect x="${s.x}" y="${s.y}" width="${s.w}" height="${s.h}"${rx} fill="${color}"${alpha}/>`;
  }
  if (s.kind === 'circle') {
    return `<circle cx="${s.cx}" cy="${s.cy}" r="${s.r}" fill="${color}"${alpha}/>`;
  }
  const d = polylinePath(builder(1), s.pts);
  if (s.stroked) {
    return `<path d="${d}" fill="none" stroke="${color}" stroke-width="${s.strokeWidth}" stroke-linecap="round" stroke-linejoin="round"/>`;
  }
  return `<path d="${d}Z" fill="${color}"${alpha}/>`;
}

export function toSvgBody(shapes, { palette, background = null, backgroundRadius = 0, scale = 1 }) {
  const parts = [];
  if (background) {
    const rx = backgroundRadius > 0 ? ` rx="${backgroundRadius}"` : '';
    parts.push(`<rect x="0" y="0" width="${CANVAS}" height="${CANVAS}"${rx} fill="${background}"/>`);
  }
  const body = shapes.map((s) => shapeToSvg(s, palette)).join('');
  const half = CANVAS / 2;
  parts.push(scale === 1
    ? body
    : `<g transform="translate(${half} ${half}) scale(${fmt(scale)}) translate(${-half} ${-half})">${body}</g>`);
  return parts.join('');
}

export function toSvg(shapes, { size = CANVAS, ...options }) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${CANVAS} ${CANVAS}">${toSvgBody(shapes, options)}</svg>`;
}

export function toMonochromeBody(shapes, { color = '#000000', scale = 1 } = {}) {
  const { back, front } = monochromePathData(shapes, builder(1));
  const parts = [];
  if (back) parts.push(`<path d="${back}" fill="${color}"/>`);
  parts.push(`<path d="${front}" fill="${color}" fill-rule="evenodd"/>`);
  const body = parts.join('');
  const half = CANVAS / 2;
  return scale === 1
    ? body
    : `<g transform="translate(${half} ${half}) scale(${fmt(scale)}) translate(${-half} ${-half})">${body}</g>`;
}

export function toMonochromeSvg(shapes, { color = '#000000', size = CANVAS } = {}) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${CANVAS} ${CANVAS}">${toMonochromeBody(shapes, { color })}</svg>`;
}

// ---------- VectorDrawable 输出 ----------

function vectorBody(paths, { viewport, size, scale = 1 }) {
  const body = scale === 1
    ? paths.map((p) => `    ${p}`)
    : [
      `    <group android:pivotX="${viewport / 2}" android:pivotY="${viewport / 2}" android:scaleX="${fmt(scale)}" android:scaleY="${fmt(scale)}">`,
      ...paths.map((p) => `        ${p}`),
      '    </group>',
    ];
  return [
    '<?xml version="1.0" encoding="utf-8"?>',
    '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
    `    android:width="${size}"`,
    `    android:height="${size}"`,
    `    android:viewportWidth="${viewport}"`,
    `    android:viewportHeight="${viewport}">`,
    ...body,
    '</vector>',
    '',
  ].join('\n');
}

export function toVectorDrawable(shapes, { palette, viewport = ANDROID_VIEWPORT, size = `${ANDROID_VIEWPORT}dp`, scale = 1 }) {
  const b = builder(viewport / CANVAS);
  const paths = shapes.map((s) => {
    const color = palette[s.role];
    const alpha = s.opacity < 1 ? ` android:fillAlpha="${s.opacity}"` : '';
    if (s.kind === 'rect') {
      return `<path android:pathData="${roundRectPath(b, s.x, s.y, s.w, s.h, s.rx)}" android:fillColor="${color}"${alpha}/>`;
    }
    if (s.kind === 'circle') {
      return `<path android:pathData="${circlePath(b, s.cx, s.cy, s.r)}" android:fillColor="${color}"${alpha}/>`;
    }
    if (s.stroked) {
      return `<path android:pathData="${polylinePath(b, s.pts)}" android:strokeColor="${color}" android:strokeWidth="${fmt(s.strokeWidth * (viewport / CANVAS))}" android:strokeLineCap="round" android:strokeLineJoin="round"/>`;
    }
    return `<path android:pathData="${polylinePath(b, s.pts)}${b.Z()}" android:fillColor="${color}"${alpha}/>`;
  });
  return vectorBody(paths, { viewport, size, scale });
}

export function toMonochromeVectorDrawable(shapes, { viewport = ANDROID_VIEWPORT, size = `${ANDROID_VIEWPORT}dp`, scale = 1 } = {}) {
  const { back, front } = monochromePathData(shapes, builder(viewport / CANVAS));
  const paths = [];
  if (back) paths.push(`<path android:pathData="${back}" android:fillColor="#FF000000"/>`);
  paths.push(`<path android:pathData="${front}" android:fillColor="#FF000000" android:fillType="evenOdd"/>`);
  return vectorBody(paths, { viewport, size, scale });
}

export function toSolidVectorDrawable(color, { viewport = ANDROID_VIEWPORT, size = `${ANDROID_VIEWPORT}dp` } = {}) {
  const b = builder(viewport / CANVAS);
  const d = `${b.M(0, 0)}${b.H(CANVAS)}${b.V(CANVAS)}${b.H(0)}${b.Z()}`;
  return vectorBody([`<path android:pathData="${d}" android:fillColor="${color}"/>`], { viewport, size });
}

// ---------- Android 安全区 ----------
//
// Android 自适应图标的安全区是画布正中直径 66dp 的圆：圆形遮罩下，
// 超出这个圆的图形会被桌面裁掉。图形离画布中心最远的那一点必须落在圆内。

export const ANDROID_SAFE_RADIUS = (66 / 2) * (CANVAS / ANDROID_VIEWPORT);

export function artworkRadius(shapes) {
  const center = CANVAS / 2;
  const dist = (x, y) => Math.hypot(x - center, y - center);
  let max = 0;
  for (const s of shapes) {
    if (s.kind === 'rect') {
      const corners = [
        [s.x + s.rx, s.y + s.rx], [s.x + s.w - s.rx, s.y + s.rx],
        [s.x + s.rx, s.y + s.h - s.rx], [s.x + s.w - s.rx, s.y + s.h - s.rx],
      ];
      for (const [px, py] of corners) max = Math.max(max, dist(px, py) + s.rx);
    } else if (s.kind === 'circle') {
      max = Math.max(max, dist(s.cx, s.cy) + s.r);
    } else {
      const pad = s.stroked ? s.strokeWidth / 2 : 0;
      for (const [px, py] of s.pts) max = Math.max(max, dist(px, py) + pad);
    }
  }
  return max;
}

export function androidScale(shapes) {
  const radius = artworkRadius(shapes);
  return radius <= ANDROID_SAFE_RADIUS ? 1 : ANDROID_SAFE_RADIUS / radius;
}

export function toGray(hex) {
  const n = parseInt(hex.slice(1), 16);
  const y = Math.round(0.299 * ((n >> 16) & 255) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255));
  return `#${y.toString(16).padStart(2, '0').repeat(3)}`;
}
