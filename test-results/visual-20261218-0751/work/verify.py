import json
from pathlib import Path
from playwright.sync_api import sync_playwright
with sync_playwright() as pw:
 b=pw.chromium.launch(channel='chrome',headless=True,args=['--disable-background-networking','--disable-gpu'])
 p=b.new_page(viewport={'width':1512,'height':1080})
 err=[];external=[]
 p.on('pageerror',lambda e:err.append(str(e)))
 p.on('request',lambda e:external.append(e.url[:110]) if e.url.startswith(('http://','https://')) else None)
 p.set_default_timeout(14000)
 p.goto(Path('report.html').resolve().as_uri(),wait_until='domcontentloaded',timeout=85000)
 p.wait_for_selector('#page-103',state='attached')
 print(p.title(),p.locator('#coverage').inner_text(),p.locator('#summary tfoot').inner_text(),flush=True)
 assert p.locator('#pages article').count()==103
 assert p.locator('#summary tbody .value').count()==174
 assert p.locator('#pages .actual .value').count()==174
 assert p.locator('#pages .design img').count()==97
 assert p.locator('#pages .actual .noScore').count()==135
 assert p.locator('#summary .flag.good').count()==8
 p.screenshot(path='work/head.png')
 p.locator('#summary tbody tr:nth-child(47) td:nth-of-type(3) a').click()
 p.wait_for_timeout(1100)
 assert p.url.endswith('#page-47')
 def goto(k):
  p.locator('#page-'+str(k)).evaluate("e=>e.scrollIntoView({block:'start',behavior:'instant'})")
  p.wait_for_timeout(400)
  p.wait_for_function('s=>[...document.querySelectorAll(s+" .screen img")].every(img=>img.complete&&img.naturalWidth>0)',arg='#page-'+str(k))
 goto(47)
 print(p.locator('#page-47 .ledger tbody tr[data-id]').count(),p.locator('#page-47 .pin').count())
 p.screenshot(path='work/dense.png')
 assert p.locator('#page-47 .ledger tbody tr[data-id]').count()==10
 assert p.locator('#page-47 .pin').count()==38
 p.locator('#page-47 .design .pin[data-id="5"]').click()
 assert p.locator('#page-47 tr[data-id="5"].active').count()==1
 print(p.locator('#page-47 .activeText').inner_text())
 p.locator('#page-47 .actual[data-col="2"] .magnify').click()
 p.locator('#mix').click()
 assert p.locator('#zoomBody.overlay').count()==1
 p.keyboard.press('Escape')
 goto(28)
 p.screenshot(path='work/left.png')
 goto(61)
 assert p.locator('#page-61 .actual .noScore').count()==3
 p.locator('#page-61 .design .magnify').click()
 assert p.locator('#zoomBody img').count()==1
 p.keyboard.press('Escape')
 print('Scroll width / viewport',p.evaluate('()=>[document.body.scrollWidth,innerWidth]'))
 print('Script errors',err[:3],'External requests',external[:3])
 assert not err and not external
 print('All UI checks passed',flush=True)
 b.close()
