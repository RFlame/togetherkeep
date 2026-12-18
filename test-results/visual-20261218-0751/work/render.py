from playwright.sync_api import sync_playwright
from pathlib import Path
from PIL import Image
import sys,json
src=Path('../../design/todo-ui-design.html').read_text('utf8').replace("  function render() {",Path("work/prototype.js").read_text('utf8')+"\n  function render() {")
keys=sys.argv[1:] or 'login register empty account profile logout more noinvite join scan emptyarchive create recent blankcard blankdetail add detail edit title board personal list swipe delete itemswipe itemdelete menu members partner memberprofile shared sharedboard sharedfilter picker selected readonly read draft archive archivedetail archivemenu history expanded historyboard invite inbox long longdetail darkboard darkdetail darkedit darkmembers darkprofile darkjoin darkscan'.split()
with sync_playwright() as pw:
 b=pw.chromium.launch(channel='chrome',headless=True,args=['--disable-background-networking','--disable-gpu'])
 for n,ptype,w,h,d in [('a','android',1080,2274,2.625),('h','harmony',1280,2598,3.5),('i','ios',1206,2334,3)]:
  p=b.new_page(viewport={'width':660,'height':1020},device_scale_factor=d,color_scheme='light')
  p.route('**/*',lambda r:r.abort())
  p.on("pageerror",lambda err: print(str(err)[:160]))
  p.set_content(src)
  p.evaluate('t=>document.querySelector(".workbench").dataset.platform=t',ptype)
  p.add_style_tag(content=f'#phone{{position:fixed;top:0;left:0;z-index:500;width:{w/d}px;max-width:none;height:{h/d}px;border:none;border-radius:0;box-shadow:none}}#phone .status,#phone .homebar,#phone .keyboard{{display:none}}')
  p.wait_for_timeout(700)
  for k in keys:
   H=2337 if k.endswith('scan') and n=='a' else h
   if n=='i' and k in ['edit','add','create','title','draft','invalid','darkedit']: H=1431
   if n!='a' and k.startswith('demo_'):continue
   p.evaluate('([k,n,h])=>{document.querySelector("#phone").style.height=h+"px";window.frame(k,n)}',[k,n,H/d])
   p.wait_for_timeout(350 if k in ('login','menu','account','delete','logout','more','archivemenu','itemdelete') else 40)
   nodes=p.evaluate("""()=>{let outer=document.querySelector('#phone').getBoundingClientRect();return Array.from(document.querySelectorAll('#phone *')).filter(e=>e.innerText?.trim()||e.matches('input,textarea,.viewfinder,.track,svg')).map(e=>{let b=e.getBoundingClientRect();return [e.tagName,e.getAttribute('class'),e.innerText?.slice(0,32),...[b.x-outer.x,b.y-outer.y,b.right-outer.x,b.bottom-outer.y].map(Math.round)]})}""")
   Path(f'work/{n}-{k}.json').write_text(json.dumps(nodes,ensure_ascii=False),'utf8')
   f=f'ref/{n}-{k}.png'
   p.screenshot(path=f,clip={'x':0,'y':0,'width':int(w/d)+1,'height':int(H/d)+1},animations='disabled')
   im=Image.open(f);assert im.width>=w and im.height>=H
   im.crop((0,0,w,H)).save(f)
   print(n,k,flush=True)
  p.close()
 b.close()
