from playwright.sync_api import sync_playwright
from pathlib import Path
from PIL import Image
with sync_playwright() as w:
 b=w.chromium.launch(channel='chrome',headless=True)
 p=b.new_page(viewport={'width':1380,'height':920})
 errors=[]
 p.on('pageerror',lambda e:errors.append(str(e)))
 p.goto(Path('report.html').resolve().as_uri())
 print(p.locator('tfoot').first.inner_text(),p.locator('#summary tbody tr').count(),p.locator('article').count())
 print('links',p.locator('#summary a').evaluate_all('els=>els.filter(e=>!document.getElementById(e.hash.slice(1))).length'))
 p.locator('#summary tbody tr').nth(17).locator('td a').first.click()
 p.wait_for_timeout(800)
 print(p.url.split('#')[-1])
 p.locator('#page-18').screenshot(path='checked.png',animations='disabled')
 im=Image.open('checked.png');im.thumbnail((1000,1150));im.save('proof.png')
 print('script errors',errors)
 b.close()
