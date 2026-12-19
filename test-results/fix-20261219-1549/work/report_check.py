#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""用本机 Chrome（无头、独立临时配置目录）打开离线报告，做一次交互冒烟检查。

用法: python3 report_check.py <report.html> <chrome 配置目录> <截图输出.png>

只启动带 --user-data-dir=<chrome 配置目录> 的这一个 Chrome 进程，结束时只结束它自己。
检查内容：页面脚本是否报错、是否发出外部网络请求、各类元素数量是否与 pages.json 一致、
摘要表链接能否跳到对应页、放大镜能否打开和用 Esc 关闭、有没有横向滚动、嵌入图片有没有破图。
"""
import asyncio
import base64
import json
import os
import subprocess
import sys
import urllib.request

import websockets

CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
PORT = 19333


class CDP(object):
    def __init__(self, ws):
        self.ws = ws
        self.n = 0
        self.events = []
        self.pending = {}

    async def pump(self):
        async for raw in self.ws:
            msg = json.loads(raw)
            if 'id' in msg:
                fut = self.pending.pop(msg['id'], None)
                if fut is not None and not fut.done():
                    fut.set_result(msg)
            else:
                self.events.append(msg)

    async def call(self, method, **params):
        self.n += 1
        fut = asyncio.get_event_loop().create_future()
        self.pending[self.n] = fut
        await self.ws.send(json.dumps({'id': self.n, 'method': method, 'params': params}))
        msg = await asyncio.wait_for(fut, 180)
        if 'error' in msg:
            raise RuntimeError('%s: %s' % (method, msg['error']))
        return msg.get('result', {})

    async def js(self, expr):
        r = await self.call('Runtime.evaluate', expression=expr, returnByValue=True, awaitPromise=True)
        if 'exceptionDetails' in r:
            raise RuntimeError('JS: ' + json.dumps(r['exceptionDetails'], ensure_ascii=False)[:400])
        return r['result'].get('value')


INFO = """(() => {
  const q = s => document.querySelectorAll(s).length;
  const txt = s => { const e = document.querySelector(s); return e ? e.innerText.replace(/\\s+/g, ' ').slice(0, 260) : ''; };
  const imgs = [...document.querySelectorAll('#pages img')];
  return {
    title: document.title,
    coverage: txt('#coverage'),
    foot: txt('#summary tfoot'),
    articles: q('#pages article'),
    summaryValues: q('#summary tbody .value'),
    actualValues: q('#pages .actual .value'),
    designImgs: q('#pages .design img'),
    noScore: q('#pages .actual .noScore'),
    good: q('#summary .flag.good'),
    scroll: [document.body.scrollWidth, innerWidth],
    imgs: imgs.length,
    loaded: imgs.filter(i => i.complete && i.naturalWidth > 0).length,
    broken: imgs.filter(i => i.complete && i.naturalWidth === 0).length,
  };
})()"""


async def main():
    url, profile, out_png = sys.argv[1:4]
    os.makedirs(profile, exist_ok=True)
    proc = subprocess.Popen(
        [CHROME, '--headless=new', '--remote-debugging-port=%d' % PORT, '--user-data-dir=' + profile,
         '--no-first-run', '--no-default-browser-check', '--disable-background-networking', '--disable-gpu',
         '--window-size=1512,1080', 'about:blank'],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        target = None
        for _ in range(80):
            try:
                with urllib.request.urlopen('http://127.0.0.1:%d/json' % PORT, timeout=2) as r:
                    for t in json.load(r):
                        if t.get('type') == 'page':
                            target = t
                            break
                if target:
                    break
            except Exception:
                pass
            await asyncio.sleep(0.5)
        if not target:
            raise RuntimeError('Chrome 没有起来')
        async with websockets.connect(target['webSocketDebuggerUrl'], max_size=None) as ws:
            c = CDP(ws)
            pump = asyncio.ensure_future(c.pump())
            for m in ('Page.enable', 'Runtime.enable', 'Network.enable', 'Log.enable'):
                await c.call(m)
            await c.call('Page.navigate', url=url)
            n = 0
            for _ in range(360):
                n = await c.js("document.querySelectorAll('#pages article').length")
                if n:
                    break
                await asyncio.sleep(0.5)
            await asyncio.sleep(2.0)
            info = await c.js(INFO)
            print('title:', info['title'])
            print('coverage:', info['coverage'])
            print('foot:', info['foot'])
            print('counts:', json.dumps({k: info[k] for k in ('articles', 'summaryValues', 'actualValues', 'designImgs',
                                                             'noScore', 'good', 'scroll')}, ensure_ascii=False))
            print('img elements in DOM:', info['imgs'], '（原生懒加载，页面顶部尚未出帧；解码情况见下面第 30 页的检查）')
            # 摘要表链接 → 对应页
            href = await c.js("(() => { const a = document.querySelector('#summary tbody a[href^=\"#page-\"]'); if (!a) return ''; a.click(); return a.getAttribute('href'); })()")
            await asyncio.sleep(1.5)
            print('summary link:', href, '→ location.hash', await c.js('location.hash'))
            # 放大镜：打开、叠图、Esc 关闭（放大镜是 <dialog id="zoom">，叠图是 #zoomBody.overlay）
            clicked = await c.js("""(() => {
              const e = document.querySelector('#pages .design .magnify');
              if (!e) return false;
              e.scrollIntoView({block: 'center'});
              e.click();
              return true;
            })()""")
            await asyncio.sleep(1.5)
            zoom_imgs = await c.js("document.querySelectorAll('#zoomBody img').length")
            zoom_ready = await c.js("[...document.querySelectorAll('#zoomBody img')].filter(i => i.complete && i.naturalWidth > 0).length")
            opened = await c.js("document.getElementById('zoom').open === true")
            await c.js("document.getElementById('mix').click()")
            await asyncio.sleep(0.6)
            overlay = await c.js("document.querySelectorAll('#zoomBody.overlay').length")
            for kind in ('keyDown', 'keyUp'):
                await c.call('Input.dispatchKeyEvent', type=kind, key='Escape', code='Escape',
                             windowsVirtualKeyCode=27, nativeVirtualKeyCode=27)
            await asyncio.sleep(0.8)
            closed = await c.js("document.getElementById('zoom').open === false")
            print('magnify clicked:', clicked, '| zoom images:', zoom_imgs, '| decoded:', zoom_ready, '| dialog open:', opened,
                  '| overlay mode after 叠图:', overlay, '| closed after Esc:', closed)
            # 滚到第 30 页，等这一页的截图都解码出来，确认没有破图
            await c.js("document.getElementById('page-30').scrollIntoView({block: 'start'})")
            ok = False
            for _ in range(60):
                st = await c.js("""(() => {
                  const im = [...document.querySelectorAll('#page-30 .screen img')];
                  return {n: im.length, ready: im.filter(i => i.complete && i.naturalWidth > 0).length,
                          broken: im.filter(i => i.complete && i.naturalWidth === 0).length};
                })()""")
                if st['n'] and st['ready'] == st['n']:
                    ok = True
                    break
                # 原生懒加载要等浏览器出帧才会触发：无头模式下每轮截一帧，逼它出一帧
                await c.call('Page.captureScreenshot', format='jpeg', quality=20)
                await asyncio.sleep(0.5)
            print('page-30 screen images:', json.dumps(st, ensure_ascii=False), '| all decoded:', ok)
            await c.js('window.scrollTo(0, 0)')
            await asyncio.sleep(0.5)
            shot = await c.call('Page.captureScreenshot', format='png')
            with open(out_png, 'wb') as f:
                f.write(base64.b64decode(shot['data']))
            errs = [e['params'].get('exceptionDetails', {}).get('text', '') for e in c.events if e.get('method') == 'Runtime.exceptionThrown']
            logs = [e['params']['entry'].get('text', '') for e in c.events
                    if e.get('method') == 'Log.entryAdded' and e['params']['entry'].get('level') == 'error']
            ext = [e['params']['request']['url'][:110] for e in c.events
                   if e.get('method') == 'Network.requestWillBeSent' and e['params']['request']['url'].startswith(('http://', 'https://'))]
            print('script errors:', errs[:5], '| console errors:', logs[:5], '| external requests:', ext[:5])
            pump.cancel()
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=15)
        except Exception:
            proc.kill()


if __name__ == '__main__':
    asyncio.get_event_loop().run_until_complete(main())
