import json,sys
from pathlib import Path
sys.path.insert(0,'C:/Users/Administrator/.agents/skills/mobile-ui-visual/scripts')
import visual
src=json.loads(Path('pages.json').read_text('utf8'))
f=Path('report.html')
s=f.read_text('utf8')
t=s.index('<script id="data" type="application/json">')+len('<script id="data" type="application/json">')
u=s.index('</script>',t)
d=json.loads(s[t:u])
assert 'page.guide' not in s[u:]
for p,r in zip(d['pages'],src['pages'],strict=True):
 if not all('skip' in v for v in p['results']) or 'design' not in r:continue
 assert len(p['rows'])==0
 image=visual.image(Path.cwd(),r['design'],(1080,2274),d['images'])
 p['guide']=dict(design=image,width=1080,height=2274,density=2.625)
assert sum('guide' in p for p in d['pages'])==33
anchor="film.append(fig(ctx,{skip:'无可比的设计画面'},true,[],'设计稿'));"
assert anchor in s
suffix=s[u:].replace(anchor,"if(page.guide){film.append(fig(ctx,page.guide,true,[],'设计稿 · 仅供参考'))}else{"+anchor+"}")
s=s[:t]+json.dumps(d,ensure_ascii=False,separators=(',',':')).replace('<',r'\u003c')+suffix
out=f.with_suffix('.tmp')
out.write_text(s,'utf8')
out.replace(f)
print('Added 33 design-only references. File size',f.stat().st_size)

