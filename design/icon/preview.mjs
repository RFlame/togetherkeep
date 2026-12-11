// 生成三端桌面效果预览图：design/assets/icon-preview.png
//
//   node design/icon/preview.mjs
//
// 只用于方案确认，不参与任何客户端构建。

import { Resvg } from '@resvg/resvg-js';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  BACKGROUND,
  CANVAS,
  PALETTES,
  androidScale,
  normalize,
  parseArtwork,
  toGray,
  toMonochromeBody,
  toSvgBody,
} from './lib.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const main = normalize(parseArtwork(readFileSync(join(here, 'artwork.svg'), 'utf8')));
const alt = normalize(parseArtwork(readFileSync(join(here, 'artwork-alt.svg'), 'utf8')));

const WIDTH = 1970;
const MARGIN = 60;
const GUTTER = 200;
const CELL_W = 390;
const CELL_H = 470;
const GAP = 30;
const ICON = 170;

const INK = '#26231d';
const MUTED = '#6e685c';
const WALLPAPER = { light: '#e8e2d4', dark: '#24221e' };
const LABEL = { light: INK, dark: '#f7f2e7' };
// iOS 深色图标按 Apple 要求是透明底，由系统补一层深色底。
const IOS_DARK_BACKGROUND = '#2a2a2d';

const grayPalette = Object.fromEntries(
  Object.entries(PALETTES.light).map(([role, color]) => [role, toGray(color)]),
);

const columnX = (i) => MARGIN + GUTTER + i * (CELL_W + GAP);

const text = (x, y, value, { size = 26, fill = INK, anchor = 'middle', weight = 400 } = {}) =>
  `<text x="${x}" y="${y}" font-family="PingFang SC" font-size="${size}" font-weight="${weight}" fill="${fill}" text-anchor="${anchor}">${value}</text>`;

// 各平台桌面遮罩：iOS 圆角矩形、Android 圆形（可见区是 108dp 画布中间的 72dp）、HarmonyOS 圆角矩形。
const CLIPS = [
  `<clipPath id="clipIos"><rect x="${-ICON / 2}" y="${-ICON / 2}" width="${ICON}" height="${ICON}" rx="${Math.round(ICON * 0.2237)}"/></clipPath>`,
  `<clipPath id="clipAndroid"><circle cx="0" cy="0" r="${ICON / 2}"/></clipPath>`,
  `<clipPath id="clipHarmony"><rect x="${-ICON / 2}" y="${-ICON / 2}" width="${ICON}" height="${ICON}" rx="${Math.round(ICON * 0.2)}"/></clipPath>`,
];

// 主题图标由系统给一层底色，再把单色层按壁纸主题着色。
const THEMED = {
  light: { background: '#dfe5ec', foreground: '#3d4a57' },
  dark: { background: '#2f3843', foreground: '#c9d4de' },
};

function iconBody(platform, shapes, variant, wallpaper) {
  // Android 圆形遮罩只保证 66dp 的圆不被裁，图形要按安全区缩一次。
  const scale = platform === 'android' ? androidScale(shapes) : 1;
  if (variant === 'monochrome') {
    const { background, foreground } = THEMED[wallpaper];
    return `<rect width="${CANVAS}" height="${CANVAS}" fill="${background}"/>`
      + toMonochromeBody(shapes, { color: foreground, scale });
  }
  if (variant === 'tinted') {
    return toSvgBody(shapes, {
      palette: grayPalette, background: toGray(BACKGROUND.light), scale,
    });
  }
  if (platform === 'ios' && variant === 'dark') {
    return toSvgBody(shapes, { palette: PALETTES.dark, background: IOS_DARK_BACKGROUND, scale });
  }
  return toSvgBody(shapes, { palette: PALETTES.light, background: BACKGROUND.light, scale });
}

function iconGroup(platform, shapes, variant, wallpaper, cx, cy) {
  const clip = { ios: 'clipIos', android: 'clipAndroid', harmony: 'clipHarmony' }[platform];
  // Android 自适应图标的画布是 108dp，桌面只看得到中间 72dp。
  const size = platform === 'android' ? (ICON * 108) / 72 : ICON;
  return [
    `<g transform="translate(${cx} ${cy})" clip-path="url(#${clip})">`,
    `<svg x="${-size / 2}" y="${-size / 2}" width="${size}" height="${size}" viewBox="0 0 ${CANVAS} ${CANVAS}">`,
    iconBody(platform, shapes, variant, wallpaper),
    '</svg></g>',
  ].join('');
}

function cell(x, y, { platform, variant, name, caption, shapes = main, wallpaper = variant === 'dark' ? 'dark' : 'light' }) {
  const labelFill = wallpaper === 'dark' ? LABEL.dark : LABEL.light;
  const cx = x + CELL_W / 2;
  const parts = [
    `<rect x="${x}" y="${y}" width="${CELL_W}" height="${CELL_H}" rx="32" fill="${WALLPAPER[wallpaper]}"/>`,
    iconGroup(platform, shapes, variant, wallpaper, cx, y + 190),
    text(cx, y + 350, name, { size: 30, fill: labelFill }),
  ];
  if (caption) {
    parts.push(text(cx, y + 410, caption, { size: 22, fill: wallpaper === 'dark' ? '#bdb6a7' : MUTED }));
  }
  return parts.join('');
}

const PLATFORMS = [
  ['ios', 'iOS'],
  ['android', 'Android'],
  ['harmony', 'HarmonyOS'],
];
const COLUMNS = [
  ['light', '相互记', '浅色 · 中文名'],
  ['light', 'TogetherKeep', '浅色 · 英文名'],
  ['dark', '相互记', '深色 · 中文名'],
  ['dark', 'TogetherKeep', '深色 · 英文名'],
];

const parts = [
  `<defs>${CLIPS.join('')}</defs>`,
  text(MARGIN, 92, '相互记 / TogetherKeep · 应用图标三端桌面效果', { size: 44, anchor: 'start', weight: 600 }),
  text(MARGIN, 140, '主方案：暖金底 + 深墨清单卡（两张叠放，前一张带完成勾）。图标按各平台规范裁切，名称跟随系统语言。', {
    size: 24, fill: MUTED, anchor: 'start',
  }),
];

COLUMNS.forEach(([, , header], i) => {
  parts.push(text(columnX(i) + CELL_W / 2, 205, header, { size: 24, fill: MUTED }));
});

PLATFORMS.forEach(([platform, label], row) => {
  const y = 240 + row * (CELL_H + GAP);
  parts.push(text(MARGIN, y + CELL_H / 2, label, { size: 30, anchor: 'start', weight: 600 }));
  COLUMNS.forEach(([variant, name], column) => {
    parts.push(cell(columnX(column), y, { platform, variant, name }));
  });
});

const altTop = 240 + PLATFORMS.length * (CELL_H + GAP) + 30;
parts.push(text(MARGIN, altTop, '备选图形：单张清单卡 + 勾 + 两个叠放圆点（仅供对比，尚未导出平台资产）', {
  size: 28, anchor: 'start', weight: 600,
}));
PLATFORMS.forEach(([platform, label], column) => {
  parts.push(cell(columnX(column), altTop + 30, {
    platform, variant: 'light', name: '相互记', shapes: alt, caption: `${label} · 备选`,
  }));
});

const variantTop = altTop + 30 + CELL_H + 50;
parts.push(text(MARGIN, variantTop, '系统变体：iOS 着色版、Android 主题图标单色层（颜色由系统按壁纸主题决定）', {
  size: 28, anchor: 'start', weight: 600,
}));
parts.push(cell(columnX(0), variantTop + 30, {
  platform: 'ios', variant: 'tinted', name: '相互记', caption: 'iOS 着色',
}));
parts.push(cell(columnX(1), variantTop + 30, {
  platform: 'android', variant: 'monochrome', name: '相互记', caption: 'Android 主题图标 · 浅色',
}));
parts.push(cell(columnX(2), variantTop + 30, {
  platform: 'android', variant: 'monochrome', wallpaper: 'dark', name: '相互记', caption: 'Android 主题图标 · 深色',
}));

const height = variantTop + 30 + CELL_H + 60;
const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${WIDTH}" height="${height}" viewBox="0 0 ${WIDTH} ${height}">`
  + `<rect width="${WIDTH}" height="${height}" fill="#f3eee3"/>${parts.join('')}</svg>`;

const target = join(here, '..', 'assets', 'icon-preview.png');
mkdirSync(dirname(target), { recursive: true });
writeFileSync(target, new Resvg(svg, {
  font: { loadSystemFonts: true, defaultFontFamily: 'PingFang SC' },
}).render().asPng());

console.log(`design/assets/icon-preview.png (${WIDTH}×${height})`);
