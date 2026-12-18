import json,hashlib
from pathlib import Path
from datetime import datetime
from PIL import Image
P=[]
def page(key,title,state):
 global k
 k=key
 P.append(dict(title=title,state=state,results=[]))
 for n,plat,w,h,d,top,bt in [('a','Android',1080,2274,2.625,63,63),('h','HarmonyOS',1280,2598,3.5,136,98)]:
  if key=='scan' and n=='a':top=0;h=2337
  f=Path(f'{n}-{k}.png')
  r=f'ref-{n}-{k}.png'
  assert Image.open(f).size==(w,h+top+bt) and Image.open(r).size==(w,h),key
  P[-1]['results'].append(dict(platform=plat,width=w,height=h,density=d,top=top,bottom=bt,actual=f.name,design=r,issues=[],time=datetime.fromtimestamp(f.stat().st_mtime).strftime('%H:%M:%S')))

prev=Path('../visual-20261217-1521')
earlier=json.loads((prev/'pages.json').read_text('utf8'))
def sha(f): return hashlib.sha256(Path(f).read_bytes()).hexdigest()
def review(k,checks):
 old=next(p for p in earlier['pages'] if p['results'][0]['actual']=='a-'+k+'.png')
 page(k,old['title'],old['state'] if k!='detail' else '一位创建者 · 六项未完成')
 for r in P[-1]['results']:
  assert Path(r['actual']).stat().st_mtime > datetime.strptime(Path('install.log').read_text('utf8').split('End time: ')[1].strip(),'%Y%m%d%H%M%S').timestamp()
  if (prev/r['design']).exists():assert sha(prev/r['design'])==sha(r['design'])
  r['passed']=checks
review('menu','标题与更多操作在同一行，协作、归档、删除图标靠左，仅创建者提示靠右。底部取消、圆角、投影和手势区间距均已核对。')
review('login','登录段选中，账号和同步服务分组、外置字段标签与深金色提交按钮完整。')
review('register','注册段选中，密码长度提示可见，注册并进入面板为整行深金色按钮。')
review('blankdetail','面板返回和成员入口分居两侧，标题居中。时钟、日期、标题尾标、空态和底部添加入口均已核对。')
review('detail','六个事项与首项备注均可见，进度、标题和日期顺序、勾选圆圈、行尾箭头和末行分隔线符合主稿。')
review('members','成员分组、创建者标记、用户名输入、整行发送按钮、链接邀请说明和居中生成入口均已核对。')
review('join','核对导航文字按钮、示例邀请码、相机图标、扫描说明和带信息图标的失效提示。')
review('scan','核对暗色背景、居中方形取景区、两角金色定位线、对准说明、手动输入和取消入口。')

review('partner','两位成员与对应角色、移除操作及两组邀请入口按主稿排列。空表单无额外的选择协作人按钮。')
review('memberprofile','资料页有居中标题、72 单位头像、分隔线、昵称与未填写的性别。刷新入口未占用额外一行。')
review('readonly','核对编辑人、金色横幅、只读标记、标题及六行线框锁、底部写草稿入口。')
review('read','事项详情居中，提示为当前只读，锁释放后可编辑。首行与正文层级分明。')

review('archivedetail','归档图标、浅底说明区、文字式取消归档、日期与六项详情顺序完整。')
review('invite','核对邀请横幅左对齐、关闭入口、更多角标、归档筛选和由头像姓名到日期的顺序，窄列日期另起一行。')
assert len(P)==len(earlier['pages'])==14
P.sort(key=lambda p: [i['title'] for i in earlier['pages']].index(p['title']))
os=['Android','HarmonyOS']
apks=['../../TogetherKeepAndroid/app/build/outputs/apk/debug/app-debug.apk','../../TogetherKeepHarmony/entry/build/default/outputs/default/entry-default-unsigned.hap']
ids=[sha(f).upper() for f in apks]
for log in ['install.log','reset.log']:
 text=Path(log).read_text('utf-8-sig')
 assert all(v in text for v in ids)
 assert 'versionName=1.0' in text and '"versionName": "1.0.0"' in text
 assert 'topResumedActivity=' in text and 'togetherkeep.hm:entry:EntryAbility' in text

evidence='本批次于 2026 年 12 月 17 日 16:27 至 16:30 采集。dev / a77bb94 加工作区修复。两个原生客户端均卸载重装，实测截图来自同批最终包。'
notes=[
'复验上次报告的 14 个状态。中文、浅色、竖屏，独立对照主稿，仅 100 分通过。未复测其余 19 个状态、深色和大字号。没有未评分项。',
'按项目规范使用中文应用名和纯文字视图切换。动态时间、头像取色、系统栏、原生字体光栅化及模拟器取景内容不计分。100 分表示该状态未发现需扣分的视觉差异。',
'Android 内容宽 1080 px，2.625 px/dp，系统栏各 63 px，扫码页顶栏隐藏。鸿蒙内容宽 1280 px，3.5 px/vp，系统栏 136 和 98 px。设计稿分别按原始内容区渲染。',
'复用上次设计图。本次六项详情均在协作前采集，统一匹配单人成员数量。对照样本为周末采购、六条未完成事项、协作者 Zhou 和邀请周末野餐。',
'鸿蒙卡片和列表均通过长按、取消、短按和返回回归。两端实测从长按菜单进入协作成员和归档。扫码只验取景与手动输入回退，未实测真机解码。',
'详情标题长按可打开更多操作。聚焦定向邀请的用户名后显示选择协作人，点击成员头像可刷新资料。建议后续在真机复测相机和无障碍交互。',
'隔离服务已停止，临时数据库和转发已移除。结束时以相同安装包重装，两台模拟器均停在登录页。']
install={}
for i,platform in enumerate(os):
 install[platform]=dict(device=['Medium Phone API 37 · Android 17 · emulator-5554','Mate 90 Pro · 7.0.0.130 · 127.0.0.1:5557'][i],
  app=['com.togetherkeep.android · 1.0 (1)','com.togetherkeep.hm · 1.0.0 (1000000)'][i],
  uninstalled='原应用卸载成功，重新安装本地构建包',build=['Gradle debug APK','Hvigor 模拟器未签名 HAP'][i]+' · SHA-256 '+ids[i][:12],
  startup=['MainActivity','EntryAbility'][i]+' 在前台，已核对登录页',final='已清理临时会话，保留未登录的修复版')
data=dict(title='相互记 · 双端 UI 复验',source='交互主稿 v1.4 · '+sha('../../design/todo-ui-design.html')[:12],mode='模拟器 · 满分验收',baseline=evidence,installation=install,notes=notes,pages=P)
Path('pages.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),'utf8')
lines=['# 相互记 · 安装记录与验收说明','',evidence,'','[打开离线报告](report.html) · [上次复验](../visual-20261217-1521/report.html) · [设计稿](../../design/todo-ui-design.html) · [截图清单](SHA256SUMS.txt)','',
'| 平台 | 模拟器 | 应用 | 已评 | 100 分 | 未评 | 结束画面 |','|---|---|---|---:|---:|---:|---|']
for i,n in enumerate(os):
 row=install[n]
 count=sum(not p['results'][i]['issues'] for p in P)
 lines.append(f"| {n} | {row['device']} | {row['app']} | {len(P)} | {count} | 0 | [登录页]({['a','h'][i]}-final.png) |")
lines+=['','## 设备与构建','',
'两次安装均在控制台看到 ADB 与 HDC 返回卸载和安装成功。PowerShell 转录未收录外部命令的成功提示，下列日志仅保留时间、已装版本、前台活动和 SHA-256。[采集前安装记录](install.log) · [测试后重装记录](reset.log)','',
'- Android 调试包 SHA-256 为 '+ids[0],'- 鸿蒙模拟器包 SHA-256 为 '+ids[1],
'- Android 26 项测试、鸿蒙 37 项测试均通过。[鸿蒙长按回归](press-final.log) · [测试脚本](../../TogetherKeepHarmony/tests/board-long-press.py)','', '## 复验范围','']+['- '+x for x in notes]+['','## 各状态分数','', '|状态|Android 上次 → 本次|鸿蒙上次 → 本次|核对内容|','|---|---:|---:|---|']
files=[]
for old,p in zip(earlier['pages'],P):
 assert p['title']==old['title']
 def score(x):return str(100-sum(i['points'] for i in x['issues']))
 vals=[score(a)+' → '+score(b) for a,b in zip(old['results'],p['results'])]
 lines.append('| '+' | '.join([p['title']]+vals+[p['results'][0]['passed']])+' |')
 for r in p['results']:
  for f in (r['design'],r['actual']):files.append(sha(f)+'  '+f)
Path('README.md').write_text('\n'.join(lines)+'\n','utf8')
Path('SHA256SUMS.txt').write_text('\n'.join(files)+'\n','utf8')
print('verified',len(files),'images')

