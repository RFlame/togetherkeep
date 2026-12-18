from pathlib import Path
import hashlib,json
from datetime import datetime
def sha(f):return hashlib.sha256(Path(f).read_bytes()).hexdigest()
p=json.loads(Path('pages.json').read_text('utf8'))
files=['pages.json','report.html','a-final.png','h-final.png','h-lastmenu.png','h-trylist.png','h-before.png','proof.png']
for row in p['pages']:
 for r in row['results']:
  if 'skip' not in r: files.extend([r['actual'],r['design']])
for f in ['../../TogetherKeepAndroid/app/build/outputs/apk/debug/app-debug.apk','../../TogetherKeepHarmony/entry/build/default/outputs/default/entry-default-unsigned.hap','../../design/todo-ui-design.html','../../service/server.py','../../acceptance/visual/PAGE_SCORE.md','../../docs/DESIGN.md','../../acceptance/cases/ITEM-001.md']:files.append(f)
Path('SHA256SUMS.txt').write_text(''.join(sha(f)+'  '+f+'\n' for f in files),'utf8')
print(len(files))

