from pathlib import Path
import hashlib,json,csv,sys
from datetime import datetime,timezone,timedelta
sys.path.insert(0,'C:/Users/Administrator/.agents/skills/mobile-ui-visual/scripts')
import visual
def digest(f):
 return hashlib.sha256(f.read_bytes()).hexdigest()
raw=json.loads(Path('pages.json').read_text('utf8'))
d=visual.pack(Path('pages.json'))
s=Path('report.html').read_text('utf8').split('<script id="data" type="application/json">',1)[1].split('</script>',1)[0]
report=json.loads(s)
assert all(d[k]==report[k] for k in ('platforms','title','notes','installation','source','baseline','mode'))
assert all(v==report['images'][k] for k,v in d['images'].items())
table=[]; records=[]; samples=set()
for i,(original,p,embedded) in enumerate(zip(raw['pages'], d['pages'],report['pages'],strict=True),1):
 guide=embedded.pop('guide',None)
 assert p==embedded
 if guide:
  path=Path(original['design'])
  assert guide['design']==visual.image(Path.cwd(),path,(1080,2274),{})
  samples.add(path)
 row=[i,p['title'],p['state']]
 for r,v in zip(original['results'],p['results'],strict=True):
  status='未评分' if 'skip' in v else '通过' if v['ok'] else '未通过'
  row.append(v.get('score',''))
  if 'actual' in r:samples.update([Path(r['actual']),Path(r['design'])])
  issues=[f"#{item['id']} {p['rows'][item['id']-1]['title']}（扣 {item['points']}）" for item in v.get('issues',[])]
  table.append([*row[:3],v['platform'],status,v.get('score',''),v.get('critical',''),len(issues) if 'score' in v else '',v.get('skip') or v.get('passed') or '、'.join(issues),r.get('actual',''),r.get('design',original.get('design','')),f'report.html#page-{i}'])
  for item in v.get('issues',[]):
   issue=p['rows'][item['id']-1]
   records.append([*row[:3],v['platform'],item['id'],issue['group'],issue['title'],item['points'],item['detail'],r['actual'],r['design'],f'report.html#page-{i}'])
assert len(table)==309 and sum(x[4]=='通过' for x in table)==131 and sum(x[4]=='未通过' for x in table)==53
for f,labels,rows in [('coverage.csv','序号 画面 状态 平台 判定 分数 关键差异数 差异数 核对结果或缺口 原始截图 参考稿 对照页',table),('findings.csv','序号 画面 状态 平台 图中编号 分类 差异 扣分 说明 原始截图 参考稿 对照页',records)]:
 with open(f,'w',encoding='utf-8-sig',newline='') as fw:
  writer=csv.writer(fw);writer.writerow(labels.split());writer.writerows(rows)
samples.update(Path('shots').glob('*-final.png'))
samples.update(Path('shots').glob('*-reconfirm.png'))
assert len(samples)==407
assert len(set(Path('shots').glob('*.png')) & samples)==190
with open('evidence.csv','w',encoding='utf-8-sig',newline='') as out:
 w=csv.writer(out); w.writerow(['文件','类型','本机写入时间（东八区）','像素宽','像素高','字节','SHA-256'])
 for f in sorted(samples):
  date=datetime.fromtimestamp(f.stat().st_mtime,timezone(timedelta(hours=8)))
  w.writerow([f.as_posix(),'主稿渲染' if f.parent.name=='ref' else '重装复核' if '-final' in f.name else '原生实测',date.isoformat(timespec='seconds'),*visual.png_size(f.read_bytes()),f.stat().st_size,digest(f)])
print(len(samples),'verified PNGs',len(table),'results',len(records),'deductions')
print('unique by title',len(set(v[6] for v in records)))
print('critical issue groups',sorted(set(v[6] for v in records if v[7]==10)))
print('unique per device',[len(set(v[6] for v in records if v[3]==a)) for a in d['platforms']])
print('sha',digest(Path('report.html')))

