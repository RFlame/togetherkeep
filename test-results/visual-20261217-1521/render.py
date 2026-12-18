from playwright.sync_api import sync_playwright
from pathlib import Path
from PIL import Image
import sys
src=Path('../../design/todo-ui-design.html').read_text('utf8')
# expose original prototype closures only in a local test document
hook=r"""window.frame=function(k,who){
 db=JSON.parse(exampleData); const t=db.todos[0];
 Object.assign(S,{view:'board',active:'weekend',menu:null,lock:null,layout:'cards',filter:'all',draft:'',memberProfile:null,editing:null});
 S.profile.name=who; S.profileDraft={...S.profile};
 db.me=who; db.incoming=[]; recent=[];S.recentSelection=[];
 Object.assign(t,{creator:who,shared:false,icon:'checklist',members:[],inviteCode:'',invitations:[],createdAt:'2026-12-17',createdTime:'12:30'});
 t.items=['采购牛奶\n要无糖','带袋','苹果','面包','茶叶','纸巾'].map((text,i)=>({id:''+i,text,done:false}));
 db.todos=[t];
 endpoint='http://127.0.0.1:18742';form.endpoint='https://service-dprkqbfy.sealosbja.site';
 if (['empty','profile','account','join','scan','create','recent','logout','emptyarchive','more','noinvite'].includes(k))db.todos=[];
 if (['login','register'].includes(k)){S.view='auth';form.register=k==='register';}
 if (['create','recent','join','profile','scan','members','inbox','read'].includes(k))S.view=k;
 if(k==='account'){accountMenu();return}
 if(k==='more')S.menu={account:true,title:'更多',items:[{label:"协作邀请",icon:'users',act:'inbox'}]};
 if(k==='logout')S.menu={confirm:true,confirmAct:'logout',confirmLabel:'退出登录',title:'退出登录？',message:'重新登录后可以继续查看你的清单。'};
 if(k==='noinvite')S.view='inbox';
 if(['blankcard','blankdetail','add'].includes(k))t.items=[];
 if(['blankdetail','detail','readonly','archivedetail','shared'].includes(k))S.view='detail';
 if(['edit','add','title'].includes(k)){
 S.view='editor';S.editing={mode:k==='add'?'new':k,item:'0'};S.draft=k==='title'?t.title:k==='edit'?t.items[0].text:'';
 }
 if(k==='list')S.layout='list';
 if(k==='menu'){openMenu(t);return}
 if(k==='delete')S.menu={confirm:true,title:"删除此 Todo？",message:"删除后协作成员会同时失去这张 Todo，不可恢复。",todo:t.id};
 if(['more','readonly','read','shared','partner','archive','archivedetail','invite','inbox','memberprofile','sharedmenu'].includes(k)){t.shared=true;t.members=['Zhou'];}
 if(k==='memberprofile'){S.view='profile';S.memberProfile='Zhou';}
 if(k==='more')db.todos=[t];if(k==='partner')S.view='members';
 if(k==='sharedmenu'){openMenu(t);return}
 if(k==='read'||k==='readonly'){S.lock={todo:t.id,by:'Zhou'};S.readItem='0'}
 if(['archive','archivedetail','emptyarchive','invite','inbox'].includes(k)){S.filter='archived';t.archived=true;}
 if(['invite','inbox'].includes(k))db.incoming=[{id:'picnic',title:'周末野餐',by:'Zhou'}];
 if(['swipe','swdelete','logout'].includes(k)){
 db.todos=[t];t.archived=true;t.shared=true;t.members=['Zhou'];S.filter='archived';S.layout='list';S.swipe=k==='swipe'?'todo:weekend':null;
 db.incoming=[{id:'picnic',title:'周末野餐',by:'Zhou'}];
 if(k==='swdelete')S.menu={confirm:true,title:"删除此 Todo？",message:"删除后协作成员会同时失去这张 Todo，不可恢复。",todo:t.id};
 }
 phone.innerHTML=screenMarkup();layoutCards();
};"""
src=src.replace('  function render() {',hook+'\n  function render() {')
pages=sys.argv[1:] or 'login register empty create recent profile join account scan blankcard blankdetail add members detail board list menu delete edit title readonly read partner memberprofile archive archivedetail invite inbox emptyarchive more noinvite shared logout'.split()
with sync_playwright() as pw:
 b=pw.chromium.launch(channel='chrome',headless=True,args=['--disable-background-networking'])
 for n,w,h,d in [('a',1080,2274,2.625),('h',1280,2598,3.5)]:
  p=b.new_page(viewport={'width':600,'height':1000},device_scale_factor=d,color_scheme='light')
  p.on("pageerror",lambda err: print(str(err)[:120]))
  p.route('**/*',lambda route:route.abort())
  p.set_content(src)
  p.add_style_tag(content=f'#phone{{position:fixed;top:0;left:0;z-index:500;width:{w/d}px;max-width:none;height:{h/d}px;border:none;border-radius:0;box-shadow:none}}#phone .status,#phone .homebar,#phone .keyboard{{display:none}}')
  for k in pages:
   H=2337 if k=='scan' and n=='a' else h
   p.evaluate('([k,who,h])=>{document.querySelector("#phone").style.height=h+"px";window.frame(k,who)}',[k,'q'+n+'17',H/d])
   p.wait_for_timeout(240 if k in ('menu','account','delete','logout','more') else 50)
   f=f'ref-{n}-{k}.png'
   p.screenshot(path=f,clip={'x':0,'y':0,'width':int(w/d)+1,'height':int(H/d)+1},animations='disabled')
   Image.open(f).crop((0,0,w,H)).save(f)
  p.close()
 b.close()
