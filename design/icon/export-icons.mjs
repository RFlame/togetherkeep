// 从 design/icon/artwork.svg 导出三端图标资产。
//
//   node design/icon/export-icons.mjs [artwork.svg] [输出目录]
//
// 默认读 design/icon/artwork.svg，输出到 design/icon/out/。
// 产物只落在 design/ 下，不会自动写进任何客户端工程。

import { Resvg } from '@resvg/resvg-js';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  ANDROID_VIEWPORT,
  BACKGROUND,
  CANVAS,
  PALETTES,
  androidScale,
  normalize,
  parseArtwork,
  toGray,
  toMonochromeVectorDrawable,
  toSolidVectorDrawable,
  toSvg,
  toVectorDrawable,
} from './lib.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const artworkPath = process.argv[2] ?? join(here, 'artwork.svg');
const outDir = process.argv[3] ?? join(here, 'out');

const shapes = normalize(parseArtwork(readFileSync(artworkPath, 'utf8')));
// Android 圆形遮罩只保证 66dp 的圆不被裁，图形要按安全区缩一次。
const android = androidScale(shapes);
const written = [];

function write(relativePath, contents) {
  const target = join(outDir, relativePath);
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, contents);
  written.push(relativePath);
}

function writePng(relativePath, svg) {
  write(relativePath, new Resvg(svg).render().asPng());
}

// ---------- iOS：单尺寸 1024 + Any / Dark / Tinted ----------
const grayPalette = Object.fromEntries(
  Object.entries(PALETTES.light).map(([role, color]) => [role, toGray(color)]),
);

writePng('ios/AppIcon.appiconset/icon-1024.png', toSvg(shapes, {
  palette: PALETTES.light, background: BACKGROUND.light, size: CANVAS,
}));
// 深色版按 Apple 要求给透明底，由系统补深色背景。
writePng('ios/AppIcon.appiconset/icon-1024-dark.png', toSvg(shapes, {
  palette: PALETTES.dark, background: null, size: CANVAS,
}));
// 着色版按 Apple 要求给不透明灰度图。
writePng('ios/AppIcon.appiconset/icon-1024-tinted.png', toSvg(shapes, {
  palette: grayPalette, background: toGray(BACKGROUND.light), size: CANVAS,
}));
write('ios/AppIcon.appiconset/Contents.json', `${JSON.stringify({
  images: [
    { filename: 'icon-1024.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
    {
      appearances: [{ appearance: 'luminosity', value: 'dark' }],
      filename: 'icon-1024-dark.png', idiom: 'universal', platform: 'ios', size: '1024x1024',
    },
    {
      appearances: [{ appearance: 'luminosity', value: 'tinted' }],
      filename: 'icon-1024-tinted.png', idiom: 'universal', platform: 'ios', size: '1024x1024',
    },
  ],
  info: { author: 'xcode', version: 1 },
}, null, 2)}\n`);

// ---------- Android：自适应图标（前景 / 背景 / 单色三层）----------
write('android/ic_launcher_foreground.xml', toVectorDrawable(shapes, { palette: PALETTES.light, scale: android }));
write('android/ic_launcher_background.xml', toSolidVectorDrawable(BACKGROUND.light));
write('android/ic_launcher_monochrome.xml', toMonochromeVectorDrawable(shapes, { scale: android }));
const adaptiveIcon = `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
`;
// 圆形图标和方形图标共用同一组图层，Android 只看遮罩形状。
write('android/ic_launcher.xml', adaptiveIcon);
write('android/ic_launcher_round.xml', adaptiveIcon);

// ---------- HarmonyOS：分层桌面图标 + 按密度分档的启动窗图标 ----------
writePng('harmony/AppScope/resources/base/media/app_foreground.png', toSvg(shapes, {
  palette: PALETTES.light, background: null, size: CANVAS,
}));
writePng('harmony/AppScope/resources/base/media/app_background.png', toSvg([], {
  palette: PALETTES.light, background: BACKGROUND.light, size: CANVAS,
}));
write('harmony/AppScope/resources/base/media/app_layered_image.json', `${JSON.stringify({
  'layered-image': {
    background: '$media:app_background',
    foreground: '$media:app_foreground',
  },
}, null, 2)}\n`);

// 简易启动页图标按实际像素显示、不随窗口缩放，所以必须按屏幕密度分档。
const START_WINDOW_DENSITIES = [
  ['sdpi', 36], ['mdpi', 48], ['ldpi', 72], ['xldpi', 96], ['xxldpi', 144], ['xxxldpi', 216],
];
for (const [density, size] of START_WINDOW_DENSITIES) {
  writePng(
    `harmony/entry/src/main/resources/${density}/media/icon_startwindow.png`,
    toSvg(shapes, {
      palette: PALETTES.light,
      background: BACKGROUND.light,
      backgroundRadius: Math.round(CANVAS * 0.22),
      size,
    }),
  );
}
// 兜底：密度限定目录万一没被识别，base 里还有一份最大档的。
writePng(
  'harmony/entry/src/main/resources/base/media/icon_startwindow.png',
  toSvg(shapes, {
    palette: PALETTES.light,
    background: BACKGROUND.light,
    backgroundRadius: Math.round(CANVAS * 0.22),
    size: 216,
  }),
);

console.log(`artwork: ${artworkPath}`);
console.log(`viewport: Android ${ANDROID_VIEWPORT}dp，画布 ${CANVAS}px，安全区缩放 ${android}`);
for (const path of written) console.log(`  out/${path}`);
console.log(`共 ${written.length} 个文件`);
