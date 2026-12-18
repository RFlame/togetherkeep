import json,sys,re,hashlib,datetime
from pathlib import Path
from PIL import Image
from functools import lru_cache
P={'a':'Android','h':'HarmonyOS','i':'iOS'}
dct={'a':(1080,2400,2.625,63,63),'h':(1280,2832,3.5,136,98),'i':(1206,2622,3,186,102)}
names="""login 登录｜空表单
register 注册｜空表单
empty 首次使用｜全部 · 暂无清单
account 账户菜单｜无清单
profile 个人资料｜默认头像 · 性别未填写
logout 退出登录｜确认框
more 更多菜单｜无邀请
noinvite 协作邀请｜空收件箱
join 加入协作｜手输空表单
scan 扫码取景｜相机可用
camera 扫码回退｜相机不可用
invalid 加入协作｜邀请码无效
emptyarchive 归档筛选｜无归档
create 新建清单｜默认个人 · 空标题
recent 最近协作人｜无历史协作人
blankcard 首页卡片｜个人清单 · 暂无事项
blankdetail 清单详情｜个人清单 · 暂无事项
add 添加事项｜空白 · 无人持锁
board 首页卡片｜个人清单 · 0/6
personal 个人筛选｜瀑布流 · 0/6
list 首页列表｜单列 · 0/6
menu 长按清单｜个人 · 未归档
swipe 左滑清单｜单列 · 展开删除
delete 删除整张清单｜创建者确认
detail 事项详情列表｜个人 · 六项
title 编辑标题｜持锁 · 原标题
edit 编辑事项｜持锁 · 两行正文
itemswipe 左滑事项｜首项有备注
itemdelete 删除事项｜首项确认
members 清单成员｜仅创建者 · 首次共享前
sharedboard 首页卡片｜双人成员 · 0/6
sharedfilter 单独共享筛选｜仅有一张双人共享清单
shared 事项详情列表｜双人共享 · 六项
partner 清单成员｜创建者和 Zhou
memberprofile 成员资料｜Zhou · 未填写性别
picker 最近协作人｜一名候选 · 零人已选
selected 最近协作人｜一名候选 · 一人已选
readonly 他人编辑中｜双人共享 · 只读
read 只读事项正文｜首项与备注
draft 新增草稿｜他人持锁 · 未输入
archive 归档筛选｜已归档 · 0/6
archivemenu 长按清单｜双人共享 · 已归档
archivedetail 归档详情｜无锁 · 0/6
historyboard 卡片操作记录｜勾选后撤销
history 详情操作记录｜折叠两条记录
expanded 详情操作记录｜展开两条记录
invite 首页邀请横幅｜待处理一份 · 周末野餐
inbox 协作邀请｜收到单张清单邀请
long 长标题面板｜个人和共享各一张
longdetail 长标题详情｜长标题及长事项
checked 完成项后置｜第一项完成 · 1/6
pending 清单成员｜一份待接受 · 一份已拒绝
darkfilter 深色 · 单独共享｜双人清单 · 1/6
darkchecked 深色 · 详情｜完成项后置 · 1/6
darkedit 深色 · 编辑事项｜持锁 · 带袋
darkpartner 深色 · 清单成员｜创建者和 Zhou
darkprofile 深色 · 个人资料｜默认头像
darkjoin 深色 · 加入协作｜手输空表单
darkscan 深色 · 取景｜相机可用
darkcamera 深色 · 扫码回退｜相机不可用"""
def dims(n,k):
 w,h,d,t,b=dct[n]
 if n=='i' and k in ['edit','add','create','title','draft','invalid','darkedit']:b=1005
 if n=='a' and k.endswith('scan'):t=0
 return w,h,d,t,b
@lru_cache(None)
def nodes(n,k):return json.loads(Path('work/'+n+'-'+k+'.json').read_text('utf8'))
def bound(n,k,arr):
 w,h,d,t,b=dims(n,k)
 L,T,R,B=arr
 box=[round(max(0,L),2),round(max(0,T),2),min(round(R,2),int(w/d*100)/100),min(round(B,2),int((h-t-b)/d*100)/100)]
 assert box[0]<box[2] and box[1]<box[3],(k,n,box,arr)
 return box
def ref(n,k,term):
 if isinstance(term,list):
  return bound(n,k,term)
 if isinstance(term,tuple):
  bs=[ref(n,k,v) for v in term]
  return [fn(x) for fn,x in zip([min,min,max,max],zip(*bs))]
 tag,_,rank=term.partition('#')
 items=[v[3:] for v in nodes(n,k) if ((v[1] or '').strip()==tag or tag.startswith('=') and v[2]==tag[1:]) and v[5]>v[3]]
 assert items,(n,k,tag)
 L,T,R,B=items[int(rank or 0)]
 return bound(n,k,[L-2,T-2,R+2,B+2])
def rating(n,key):
 w,h,d,t,b=dims(n,key)
 k=key.removeprefix('dark')
 if k=='scan' and n!='a':return dict(platform=P[n],skip='未获相机权限，另列回退画面' if n=='h' else '模拟器无可用相机，另列回退画面')
 if k=='camera' and n=='a':return dict(platform=P[n],skip='采用虚拟相机，未采集不可用状态')
 shot='shots/'+n+'-'+key+'.png';design='ref/'+n+'-'+key+'.png'
 assert Image.open(shot).size==(w,h),(key,n)
 assert Image.open(design).size==(w,h-t-b),(key,n,Image.open(design).size)
 primary='h' if k=='camera' else 'a'
 issues=[]
 a=n=='a';i=n=='i';hm=n=='h'
 def one(x,y,z):return x if a else z if i else y
 def mark(cost,title,explain,area,actual,group='布局'):
  x,y,r,s=actual
  f=w/360/d
  issues.append(dict(group=group,title=title,points=cost,detail=explain,designBox=ref(n,key,area),matrixBox=ref(primary,key,area),actualBox=bound(n,key,[x*f,y*f-t/d,r*f,s*f-t/d])))
 ok=''
 if k in ('login','register'):
  ok='核对中文应用名、登录注册选中态、账户与同步服务分组、字段标注及提交按钮。'+('密码长度提示与注册按钮正确。' if k=='register' else '空表单无错误提示。')
  if i:
   mark(5,'账号字段标签合入占位符','主稿分行标注用户名、密码和服务地址。实测前两项只在输入框内提示，服务地址无独立标签，三项改成白色分组。',('field','field#2'),[14,229,346,451])
   mark(5,'提交按钮失去强调','主稿是整行深金色按钮、白字居中。实测白底浅灰字靠左，和输入组接近。','primary',[14,476,346,532],'样式')
   mark(2,'标题和切换区下移','主稿标题上留约 24 个逻辑单位，实测首行前有明显空白，分段控件外另有白色圆角底。',('title-row','segment'),[12,57,347,205])
 if k=='profile':
  mark(5,'性别选项呈现不同',one('主稿三段平分。实测为靠左四项，含额外的「其他」，默认显示「未设置」。','主稿三段平分，实测为靠左的四个独立按钮，新增「其他」，男、女顺序相反。','主稿展开三个分段选项。实测是单行下拉，初始显示「未设置」。'),'segment',one([12,336,240,380],[12,323,244,381],[15,380,345,433]))
  mark(2 if not i else 5,'昵称区的标签与边框',one('主稿标签独立、浅色圆角框。实测标签嵌在描边上，另有字符数说明。','主稿输入框为浅色描边小圆角，实测为无描边灰底胶囊。','主稿单列标明昵称，实测沿用「个人资料」组名，值直接与性别同行组展示。'),'field',one([11,220,349,301],[11,223,348,298],[14,305,346,383]))
  if not i:mark(2,'头像操作文案',one('主稿为「更换头像」。实测为「选择头像」，空头像时还显示灰色移除入口。','主稿为「更换头像」。实测为「选择头像」，使用强调底色。',''),'profile-actions',one([111,175,250,210],[127,167,235,218],[]),'文案')
  else:mark(5,'头像区另加整块容器','主稿头像居中、下接小按钮。实测整块圆角容器占据首屏上部，头像与按钮整体下移。','profile-head',[13,134,351,283])
 if k=='memberprofile':
  ok='返回、居中标题、单人头像、分隔线以及昵称和未填写性别两行均完整。'
  if i:mark(5,'成员信息变成左右对齐的表单','主稿在分隔线下逐行紧排昵称与性别，实测为卡片内两列，值右对齐，未填写显示成未设置。','group',[16,253,345,350])
 if k in ('account','more','logout'):
  if k!='logout':
   mark(5,'底部操作面板变为顶栏菜单','主稿为底部面板，有标题、遮罩和独立取消行。实测在'+('左' if k=='account' else '右')+'上角打开紧凑浮层，未显示面板标题和取消行。','menu',one([12,62,159,248],[14,87,209,289],[6,55,232,246]) if k=='account' else one([245,61,348,123],[197,85,347,148],[125,54,354,114]))
   if k=='account' and not i:mark(2,'退出操作缺少危险色','主稿在服务地址下使用红色退出入口。实测与普通菜单项同色。','=退出登录',one([18,198,150,237],[22,237,196,281],[]),'样式')
  else:
   mark(5,'退出确认布局不同','主稿为底部确认面板，上下排列退出和取消。实测为居中弹窗，两个操作左右并列。','menu',one([54,332,306,468],[12,326,349,473],[35,345,325,464]))
   if not hm:mark(5,'缺少重新登录说明','主稿说明重新登录后可继续查看清单。实测问题下方直接放置操作按钮。','menu-message',one([72,386,283,415],[],[52,384,308,405]),'文案')
 if k in ('noinvite','inbox'):
  mark(10,'收件箱没有邀请码入口','主稿在收到的邀请下提供「用邀请码加入」，实测该区域留白。','ghost',one([15,115,344,161],[15,150,344,201],[15,249,344,298]) if k=='inbox' else one([14,86,344,132],[14,115,344,163],[14,202,344,249]),'入口')
  mark(5,'收件箱标题层级','主稿为居中标题，列表上方另有「收到的邀请」。实测'+('为灰底大标题及右侧完成按钮，无分组标题。' if i else '标题紧接返回按钮，缺分组标题。'),('nav','group-title'),one([12,22,174,65],[14,39,175,88],[12,57,345,149]))
  if k=='inbox':mark(10,'邀请行未呈现确认入口','主稿标「仅此清单 · 待接受」并显示详情箭头。实测直接展示拒绝与接受，未见先核对范围的入口。','scope-head',one([14,66,346,114],[17,96,341,151],[14,151,347,248]),'入口')
 if k in ('join','invalid'):
  offset=one(42,68,0) if k=='invalid' else 0
  mark(5,'加入操作未体现预览步骤','主稿按钮为「查看邀请」，输入区提示核对范围。实测按钮写「确认加入」'+('。' if i else '，正文也直接提示提交。'),'right',one([279,24+offset,344,61+offset],[275,39+offset,346,81+offset],[254,57,347,98]),'文案')
  mark(2 if not i else 5,'邀请码输入区说明',one('主稿提示「输入收到的邀请码」。实测限定为创建者分享。','主稿提示「输入收到的邀请码」。实测限定为创建者分享。','主稿在扫码入口下保留核对说明和失效提示。实测为两行原生表单，下方未显示两段说明。'),('hint','callout') if i else 'field',one([13,94+offset,207,115+offset],[13,119+offset,204,140+offset],[12,236,345,341]),'文案')
  if k=='invalid':mark(5,'无效码提示脱离表单','主稿提示放在导航下方，采用金色信息条。实测'+('提示位于键盘上方。' if i else '红色提示在导航上方，整个表单向下移动。'),'banner',one([11,22,347,64],[13,39,346,101],[4,443,354,483]))
 if k=='scan':
  mark(2,'取景提示限定为创建者','主稿为「将收到的邀请二维码对准相机」，实测为「将创建者出示的邀请二维码对准相机」。','small',[85,434,274,455],'文案')
 if k=='camera':
  mark(5,'相机不可用时仍停留在扫描页','主稿回到加入页，在输入框上方展示相机不可用提示。'+('实测显示无法扫码提示，需点底部手动输入才可返回。' if i else '实测权限拒绝后保留黑色取景框及提示，另需点手动输入。'),('banner','field'),[15,345,344,744] if i else [18,241,344,531])
 if k=='create':
  mark(10,'缺少共享范围与更改入口','主稿在标题下标出「个人」「仅自己可见」和「更改范围」。实测只列出邀请协作及最近协作人。','group#1',one([12,122,337,220],[12,138,342,248],[13,226,346,359]),'入口')
  mark(5,'保存操作未写明归属','主稿在底部显示「保存为个人清单」，实测右上角仅为「创建」。','commit',one([291,23,346,62],[289,39,346,84],[281,56,345,99]))
  mark(2,'新建标题沿用 Todo','主稿标题为「新建清单」，实测为「新建 Todo」。','nav',one([126,25,233,60],[126,41,235,78],[126,56,235,94]),'文案')
 if k in ('recent','picker','selected'):
  mark(5,'缺少永久分类说明','主稿告知接受后仅共享一张且分类永久保留。实测未见此说明，另增搜索框。','notice',one([13,66,347,122],[13,89,347,139],[15,103,346,150]),'文案')
  mark(10,'缺少改为仅自己','主稿候选区后提供「改为仅自己」。实测没有直接切换入口。','ghost',one([14,176,345,220],[14,196,345,240],[14,204,345,252]),'入口')
  mark(5,'人数确认操作移至导航','主稿在底部固定整行按钮。实测仅在右上角显示完成和人数。','commit',one([270,23,345,63],[249,39,346,84],[244,57,346,95]))
  if k=='selected' and hm:mark(2,'选中色不同','主稿复选框为金色方框，实测为蓝色圆形。','member',[306,149,341,185],'样式')

 board=k in 'empty emptyarchive blankcard board personal list swipe sharedboard sharedfilter archive historyboard invite long filter'.split()
 if board:
  shift=one(42,55,54) if k=='invite' else 0
  mark(10,'未见建立关系入口','主稿在顶栏和正文提供建立关系。实测右上为'+('新建加号' if i else '新建 Todo')+'和更多，页面未提供建立关系。','ic',one([216,23,349,63],[206,39,349,82],[248,56,350,98]),'入口')
  mark(5,'首页标题及头像缺失','主稿顶栏居中显示「相互记」，左侧用账号首字头像。实测标题处为空白，左侧为通用人物图标。',('avatar','center'),one([12,24,211,62],[13,40,208,83],[4,56,232,97]),'内容')
  top=one(70,89,114)+shift
  mark(5,'范围筛选缺少分类','主稿五项筛选区分关系和单独共享。实测只有全部、个人、协作和归档。','segment filter',[12,top,one(185,198,175),top+47],'状态')
  if k=='empty':
   mark(5,'首次新建的主次层级','主稿有清单图标、引导语和宽幅「新建个人清单」。'+one('实测为左侧两行小字「暂无 Todo」「创建第一张清单」。','实测虚线框内为「暂无 Todo」和小号新建按钮。','实测图标下为「暂无 Todo」「新建 Todo」，无整行强调按钮。'),'empty',one([10,136,126,207],[15,147,346,293],[121,224,243,347]))
  else:
   mark(5,'视图切换布局','主稿在筛选下另排瀑布流和列表。'+('实测与筛选同排且只有图标，缺少文字。' if i else '实测与筛选同排，瀑布流写成「卡片」。'),'segment layout',[245,top,350,top+48])
   mark(5,'固定新建操作移至顶部','主稿底部为「＋ 新建清单 · 默认个人」。实测底部留白，顶栏提供新建但未注明归属。','detail-foot',one([12,730,348,777],[13,710,347,766],[12,691,348,745]))
   if k!='emptyarchive':
    row=one(121,146,168)+shift
    if k=='long':descr='主稿按个人、单独共享分组，各自列出范围和加号。实测两张清单并排，无法从组头核对共享范围。'
    elif k=='archive':descr='主稿在归档清单上方保留单独共享组头，实测筛选后直接显示卡片。'
    else:descr='主稿在清单上方标注分组、可见范围并提供组内加号。实测直接显示清单。'
    mark(5,'缺少归属分组和范围说明',descr,'spread',[13,row-8,344,row+23])
    if k in ('sharedboard','sharedfilter','historyboard','archive','invite','filter','long'):
     x=184 if k=='long' else 14
     mark(5,'共享卡片缺少实际成员名单','主稿除头像外另列「我、Zhou」。实测只有创建者行和叠放头像，未列成员姓名。','who',[x,row+28,x+158,row+one(67,85,65)],'内容')
    if k in ('historyboard','invite'):
     mark(2,'卡片记录未用「我」代称','首页主稿为「我 取消勾选」。实测是测试账号名加动作，缺少本人的标识。','peek',[45,row+one(84,109,79),173,row+one(114,137,103)],'文案')
    if k=='invite':
     mark(5,'邀请横幅位置和摘要','主稿在视图切换下方显示待确认的份数。实测在筛选上方显示邀请人与清单名称。','banner invite-hint',one([12,62,348,107],[12,87,348,138],[12,111,348,157]))
     if i:mark(2,'邀请角标外沿被裁切','主稿为完整圆形数字角标。实测右上角被工具栏边界切去一部分，数字仍可读。','badge',[328,56,347,79],'样式')
    if k=='swipe':
     mark(5,'左滑后清单名开头被裁切','主稿仍完整显示「周末采购」，实测标题开头移到左边界外。','row-copy',one([9,127,103,172],[8,149,108,211],[0,174,110,227]),'遮挡')
     mark(2,'删除按钮底色和形态','主稿为浅红色块配红字。实测'+one('仅有红字。','为独立圆角按钮。','为金色圆形垃圾桶，下方单列灰字。'),'swipe-row is-revealed',one([276,122,346,175],[278,151,349,210],[289,167,357,233]),'样式')
   elif hm:mark(2,'空状态缺少归档限定','主稿为「暂无归档清单」，实测只显示「暂无 Todo」。','hint',[117,175,241,216],'文案')
 if k in ('menu','archivemenu'):
  if i:mark(5,'长按菜单缺少底部取消行','主稿为底部操作面板，有标题、操作图标、删除提示和取消。实测为顶部气泡，三行按钮，无独立取消行。','menu',[70,62,292,288])
  else:mark(2,'删除提示写成权限说明','主稿在删除右侧提示「永久删除」，实测为「仅创建者」。','=永久删除',one([278,684,345,718],[259,660,343,704],[]),'文案')
 if k in ('itemdelete','delete'):
  it=k=='itemdelete'
  ar=(one([55,314,307,484],[13,326,347,475],[69,598,289,745]) if it else one([38,303,323,498],[11,316,347,480],[35,322,325,485]))
  mark(5,'确认面板布局和操作样式','主稿为底部面板，红色「确认永久删除」和独立取消行。'+('实测气泡只显示「删除事项」，无显式取消。' if i and it else '实测为居中弹窗，取消和删除并排。'),'menu',ar)
  mark(10 if it else 5,'永久删除的影响范围提示不完整','主稿指明对象、操作记录、所有成员、归档和不可恢复。'+('实测只显示「删除此事项？」和事项首行，未说明删除影响。' if it else '实测只提示协作者将失去此 Todo 且不可恢复，未列标题、操作记录和归档范围。'),('menu-title','menu-message'),[ar[0]+13,ar[1]+10,ar[2]-13,ar[3]-58],'文案')
 if k in ('blankdetail','detail','itemswipe','shared','readonly','archivedetail','history','expanded','checked','longdetail'):
  person=k in ('blankdetail','detail','itemswipe','longdetail')
  lt=one(62,84,105)+(one(56,61,24) if k=='archivedetail' else 0)
  mark(5,'时间前缺少归属说明','主稿先显示'+('「个人」' if person else '「单独共享」与「我、Zhou」')+'，实测直接从创建时间开始。','hint' if person else ('hint','who'),[12,lt,183,lt+24],'内容')
  end={'blankdetail':[219,264,237],'detail':[413,491,496],'itemswipe':[413,491,496],'shared':[413,491,496],'readonly':[476,555,557],'archivedetail':[472,553,520],'history':[478,555,544],'expanded':[501,581,565],'checked':[478,556,547],'longdetail':[201,244,269]}[k]['ahi'.index(n)]
  mark(5,'未见「建错地方了？」','主稿在内容下方提供手动重建说明入口，实测该区域留白。','=建错地方了？',[88,end+3,272,end+42],'入口')
  if k!='readonly':mark(5,'详情底部未列整张删除','主稿在重建入口下另列「删除整张清单」。实测未在正文下显示，长按菜单另有删除。','=删除整张清单',[88,end+47,272,end+88],'入口')
  if i:
   mark(5,'导航没有成员人数','主稿右侧为成员图标及人数。实测只有成员图标和更多按钮。','right',[242,57,348,97],'内容')
   mark(2,'添加入口使用金色填充','主稿底部为次级底色按钮，实测整行强调色。','detail-foot',[13,702,346,746],'样式')
   if k=='blankdetail':mark(5,'缺少居中空态','主稿在进度说明下居中显示「暂无事项」，实测只保留左侧进度行。','empty',[108,246,252,298])
   if k=='archivedetail':mark(5,'归档横幅说明缺失','主稿独立横幅解释恢复后重新出现在面板。实测仅显示已归档与取消归档。','banner',[12,108,240,140])
   if k=='readonly':mark(2,'只读标记并入标题','主稿在横幅右端单列「只读」，实测合入编辑人行。','banner',[14,203,346,264])
  if k=='itemswipe':
   mark(10,'左滑时事项首行和备注被裁切','主稿保留圆圈及完整的「采购牛奶」「要无糖」。实测首部移出屏幕，删除前看不全对象。','swipe-row is-revealed',one([8,157,104,213],[9,196,109,252],[0,213,107,264]),'遮挡')
   if not hm:mark(2,'删除按钮颜色','主稿使用浅红底和红字。实测'+('为深金色胶囊和白字。' if i else '为无底色红字。'),'swipe-delete',one([280,162,346,209],[],[282,211,355,262]),'样式')
  if key=='darkchecked' and not hm:mark(2,'深色事项行额外铺底','主稿事项与页面同底。实测'+('整段列表为较浅棕底。' if i else '每一项有更亮的圆角底。'),'items',[12,one(156,0,213),348,one(409,0,544)],'样式')
 if k in ('add','edit','draft','title'):
  if k=='add':
   mark(5,'新增状态显示为本地草稿','无人持锁时主稿为「新增事项」。实测空白新建即显示「本地草稿」。','tag',one([260,62,346,90],[71,86,165,114],[269,112,345,143]),'状态')
  else:
   y=268 if i and k=='title' else one(75,99,121)
   mark(2,'上下文状态未使用标签样式','主稿以浅金色标签区分状态。实测'+('用间隔点接在标题后。' if hm else '右侧仅保留文字，无标签底色。'),'context',[12,y-19,347,y+19],'样式')
  if hm:mark(5,'额外显示保留草稿操作','主稿此处为留白，实测另有「保留草稿并返回」按钮。',[12,132 if k=='title' else 365,158,179 if k=='title' else 410],[13,165 if k=='title' else 388,160,219 if k=='title' else 448])
  if k=='title':
   if i:mark(5,'标题编辑区下移且缺少字段名','主稿标题框紧随导航和上下文。实测上方大面积留白，输入区接近屏幕中央且无「Todo 标题」独立标签。','field',[12,104,346,337])
   else:mark(2,'标题字段样式不同','主稿「Todo 标题」单列在框上方，实测'+('为浮动标签和方角描边。' if a else '仅有灰底圆角输入框，未见字段名。'),'field',one([12,96,348,159],[12,113,348,161],[]),'样式')
  if k=='draft' and not hm:mark(5,'空草稿已有额外说明','主稿此时直接进入空白输入区。'+('实测尚未输入便显示「草稿已保留」。' if i else '实测先显示其他成员正在编辑的提示横幅。'),[16,86,335,126],one([12,94,348,143],[],[13,137,345,168]),'状态')
 if k=='read':
  ok='已核对事项详情标题、编辑人、只读标签、解锁说明和标题与备注两级字号。'
  if i:
   mark(5,'只读事项两行未分层','主稿首行加粗放大，备注为次一级。实测两行字号和字重接近。','read-text',[12,179,199,231])
   mark(2,'只读标识并入锁信息','主稿右侧为独立只读标签。实测合入编辑人标题，第二行写保存或取消后解锁。','banner',[13,116,347,176])
 if k in ('members','partner','pending'):
  solo=k=='members'
  mark(2,'成员页标题仍用协作成员','主稿为「清单成员」，实测为「协作成员」。','nav',one([126,24,240,59],[123,40,239,79],[121,56,242,97]),'文案')
  mark(5,'缺少共享范围提示',('主稿明确首次发邀请或生成码后永久归类。' if solo else '主稿说明只共享这一张，不影响关系和其他清单。')+'实测导航下直接显示成员组。','notice',one([13,62,344,95],[14,85,345,119],[15,105,345,142]),'内容')
  y=one(302,347,416) if solo else (one(504,541,670) if k=='pending' else one(338,385,467))
  mark(5 if i else 2,'链接邀请未说明核对范围','主稿提示核对后选择「仅加入这张清单」。'+('实测只有生成入口，未见有效期和使用说明。' if i else '实测引导点击「确认加入」，未说明核对范围。'),'hint',[12,y,346,y+75],'文案')
  if i:mark(5,'定向邀请区分组不同','主稿用户名输入后提供独立发送按钮。实测合并为原生表单，并多一行「邀请协作人」。','group#1',[11,y-206,348,y-13])
  if k=='pending':
   if not a:mark(5,'状态组排在定向邀请之前','主稿为定向邀请、待接受、已拒绝。实测先列两组状态，再列定向邀请。',('group#1','group#3'),one([],[13,219,347,533],[12,280,348,655]))
   else:mark(2,'撤回操作未用危险色','主稿为红色「撤回」，实测为金色「撤回邀请」。','linkbtn danger#1',[276,365,347,408],'样式')
 assert issues or ok,(key,n)
 return dict(platform=P[n],width=w,height=h-t-b,density=d,top=t,bottom=b,design=design,actual=shot,issues=issues,passed=ok if not issues else '')
pages=[]
for line in names.splitlines():
 k,v=line.split(' ',1);name,state=v.split('｜')
 pages.append(dict(title=name,state=state,results=[rating(n,k) for n in P]))


extra="""demo_board 关系首页｜多组并列与组内新建｜实测首页只有个人、协作和归档分类，没有关系分组。
demo_setup 建立关系｜共用名称及指定账号｜实测首页未见建立关系入口，无法取得创建表单。
demo_pending 待建立关系｜预建清单与已发邀请｜本轮版本无可进入的待建立关系。
demo_history R01 加入前的历史｜离开者与现成员的记录｜已测单张共享记录，未取得加入关系前的历史样本。
demo_mutual R02 成员组合与互邀｜同名已有关系 · 邀请暂停｜当前邀请仅针对单张清单，未能触发关系互邀。
demo_names R03 名称与辨认｜选择范围 · 区分同名关系｜新建页未见更改范围，无法打开该选择器。
demo_relation_rename R03 修改关系名称｜核对共用名称｜未见关系管理入口，无法进入共用名称编辑。
demo_relation R04 加人与移除｜管理员审批邀请提议｜实测只有清单成员页，未取得管理关系和提议的页面。
demo_relation_rejected R04 邀请提议｜提议过期｜没有可供观察到期的关系提议。
demo_members R05 按张共享｜仅本人留下 · 待接受与已拒绝并存｜待接受及已拒绝的实测样本仍有两位成员，未观察到移除后仅剩本人的状态。
demo_invite R06 确认与生效｜提议人、批准人及加入范围｜当前收件箱未提供关系邀请样本。
demo_invite_return-invite R06 重新加入邀请｜重入后删除限制提示｜没有可退出后再次加入的关系样本。
preview R06 单张邀请｜仅加入这张清单｜实测收件箱直接提供拒绝与接受，未取得单独的核对页面。
demo_detail R07 编辑和删除｜三人关系清单与他人事项｜已测个人及双人单张协作，未取得关系角色和同权限清单。
demo_wrong R08 选错范围｜重建空清单并单独处理原件｜详情未看到「建错地方了？」入口。
demo_returning R09 离开与重入｜普通成员重入后的删除限制｜缺少退出后重入的成员角色。
demo_end R09 解散关系｜核对成员及含归档清单｜实测未进入关系管理，无法取得解散确认页。
demo_migration R10 过渡｜旧单与旧邀请码｜本次全新安装使用独立空库，没有跨版本迁移样本。
demo_compose R11 防误共享｜核对关系与所有成员｜新建清单页不能选择关系。
demo_compose_grow R11 保存前增员｜变化提示与再确认｜未见保存至关系的操作，无法取得变更确认页。
demo_compose_wide R11 大名单｜20 人核对｜当前构建无法选择 20 人关系。
demo_compose_unavailable R11 原关系不可用｜保留标题并重选范围｜未见选择关系流程，无法取得失权后的重选页。
demo_handover R12 管理员接任｜退出并指定接任者｜当前清单创建者与关系管理员角色不同，未取得对应页面。
demo_upgrade_early R13 新旧版本｜切换前提前安装｜本轮未提供统一切换环境。
demo_upgrade R13 新旧版本｜旧版本必须更新｜本轮未触发旧版拦截。
demo_upgrade_updated R13 新旧版本｜更新后离线核对权限｜本轮无统一切换后的离线安装样本。
demo_cancel R14 取消建立｜预建清单与待接受邀请｜无待建立关系，未能取得永久删除前的核对页。
demo_draft R15 离线草稿｜断网后尚未提交｜已测他人持锁时的新增草稿，未取得同状态的断网截图。
demo_draft_draftloss R15 新增事项失权｜复制文字或放弃草稿｜未取得原清单失权后仅保留新增内容的画面。
demo_editor_draftloss R15 编辑失权｜关闭原文并返回首页｜未取得确认失去访问权限后清除原文的画面。
busy 登录｜连接中｜连接过程短暂，未取得稳定的同状态截图。
failure 登录｜连接失败后重试｜测试服务正常连接，未采集相同错误提示。
session 登录｜登录已失效｜未触发会话失效，退出登录确认另评。
discard 编辑事项｜修改后放弃确认｜未取得已有输入时的放弃确认画面。
savefail 编辑事项｜保存失败和草稿重试｜未取得服务保存失败的同状态截图。
conflict 编辑事项｜正文冲突 · 最新版与本地草稿｜已测编辑锁及只读，未复现失锁后两版冲突。
archivefail 归档｜请求失败保留原位｜归档和恢复样本正常，未取得归档失败截图。
- 邀请码｜生成后的二维码、分享和复制｜三端生成后均在控件树看到分享、复制入口。为保护邀请码未保留有效码画面，不按控件文案评分。
- 扫码｜识别回填、重扫与无关二维码｜未使用真实二维码对拍，取景和手动输入回退另评。
- 个人资料｜更换头像与加载失败｜实测默认头像，未采集选取图片和加载失败的可比画面。
- 定向邀请｜无效受邀人或邀请本人｜无同状态的错误页实测和匹配主稿。
- 操作记录｜展开加载中和失败重试｜已测正常折叠与展开，未捕获加载中和失败提示。
- 账号校验｜重名注册、密码错误与长度边界｜注册及登录空表单已测，未取得校验分支的同状态画面。"""
for line in extra.splitlines():
 key,desc=line.split(' ',1)
 title,state,reason=desc.split('｜')
 page=dict(title=title,state=state,results=[dict(platform=p,skip=reason) for p in P.values()])
 if key!='-':
  page['design']='ref/a-'+key+'.png'
  assert Path(page['design']).is_file()
 pages.append(page)
inst={
'Android':dict(device='Medium_Phone_API_37.0 · Android 17 / API 37 · 1080 × 2400',uninstalled='adb 指定 emulator-5554，原 1.0 卸载成功',app='com.togetherkeep.android · 1.0 (1) · Debug APK',build='Gradle :app:assembleDebug 成功，复用构建缓存',startup='adb install 成功，冷启动 MainActivity，前台与登录表单均已核对',final='浅色，同包卸载重装，登录页已复核，模拟器已关闭'),
'HarmonyOS':dict(device='Mate 90 Pro · HarmonyOS 7.0.0.130 · 1280 × 2832',uninstalled='hdc 指定本机模拟器 5557，原 1.0.0 卸载成功',app='com.togetherkeep.hm · 1.0.0 (1000000) · 模拟器 HAP',build='项目构建脚本调用 hvigor assembleHap 成功',startup='hdc 安装及启动 Ability 成功，已核对登录表单',final='浅色，同包卸载重装，登录页已复核，模拟器已关闭'),
'iOS':dict(device='iPhone 17 Pro · TogetherKeep 独立 QA · iOS 26.3 · 1206 × 2622',uninstalled='远程 Mac 专用模拟器，simctl 已卸载原构建 1',app='com.togetherkeep.ios · 1.0 (1) · Debug Simulator',build='Xcode 26.3 build-for-testing 成功，临时 XCUITest 仅用于取证',startup='simctl 安装并启动，核对包标识、前台和登录表单，取证用例执行成功',final='浅色，同一可执行文件重新卸载安装，登录页已复核，模拟器已关闭')}
data=dict(title='相互记 · 三端模拟器验收',source='design/todo-ui-design.html v1.6 · 记录区补充对照 todo-records.html 与 docs/DESIGN.md',mode='卸载重装 · 原生模拟器',baseline='2026-12-18 07:54–08:16（北京时间） · dev @ 2d252d3 及当时的工作区改动。按当前交互稿 v1.6（C47E4DCC…9180EFE1）对照。设计文档标记关系协作待实现，差距反映当前构建与目标稿的距离，不能据此判定为版本回归。',installation=inst,notes=[
f'60 个状态有原生截图，56 个可三端直接对照。各端独立评分 58 个，其余逐格说明。均分只取三端都能评分的画面。每格从 100 分起，关键缺失或遮挡扣 10，明显差异扣 5，局部细节扣 2。',
'竖屏手机，中文内容，浅色主流程及深色重点页。使用隔离服务和虚构账号，按相同角色准备周末采购、六项与两行正文、Zhou 协作、操作记录、长标题及邀请。iOS 以启动参数指定中文和本机测试地址。登录页的中文品牌名按项目中文界面处理，系统栏、动态时间、账号值及原生字体差异不扣分。',
'主稿按每端应用内容区分别渲染，首个已评分端的稿件用于并排展示。放大实测图可叠加该端主稿。Android 按窗口信息取 2.625 倍、上下各 63 px，取景页顶部 0。鸿蒙按布局和画面取 3.5 倍、上 136 下 98 px。iOS 按 3 倍、导航起点 186 px、底部按 34 pt 估算，键盘展开时按实测 y=1617 px 截止。原始截图保留完整视口。',
'同一清单只有个人和单张共享时，将现有「协作」筛选与目标「单独共享」对照。范围与成员缺失计入对应画面。弹层只核对当前弹层，背景在对应页面单评。操作记录按专项稿接受间隔点连接时间。单张协作的实测不替代关系协作。',
'Android 核对虚拟相机取景，鸿蒙选择拒绝相机权限，iOS 模拟器无相机，后两端核对不可用和手输回退。没有进行真实扫码、系统分享或外发。生成码仅核对脱敏控件信息。未评区域中的单列主稿仅供定位，未作为实测。',
'未进入的关系流程、旧版切换、失权和未取得同状态截图的异常分支均不计分。未覆盖平板、其他字号、所有深浅色组合和读屏。截图用于视觉判定，无法证明同步、权限、网络恢复或数据删除的实际结果。',
'三端已恢复浅色并重新安装验证，临时服务、测试库和转发已清理，仅关闭本次启动的模拟器。未改客户端源码或设计基线。建议先核对范围、成员、邀请与删除提示，补齐关系流程后，按相同样本和尺寸另存新证据复测。'
],pages=pages)
Path('pages.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),'utf8')
sys.path.insert(0,'C:/Users/Administrator/.agents/skills/mobile-ui-visual/scripts')
import visual
pack=visual.pack(Path('pages.json'))
comp=[p for p in pack['pages'] if all('score' in v for v in p['results'])]
assert len(comp)==56
for j,n in enumerate(P):
 vals=[p['results'][j] for p in pack['pages'] if 'score' in p['results'][j]]
 assert len(vals)==58
 print(P[n],len(vals),sum(v['ok'] for v in vals),sum(p['results'][j]['score'] for p in comp)/len(comp),sum(v['critical'] for v in vals))
print(len(pages), len(pack['images']),sorted([(len(p['rows']),i+1,p['title']) for i,p in enumerate(pack['pages'])],reverse=True)[:5])
assert all(not r.get('approx') for p in pack['pages'] for r in p['rows'])

