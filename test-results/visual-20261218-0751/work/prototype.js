window.frame=function(key,n){
  const dark=key.startsWith('dark'),k=dark?key.slice(4):key;
  setTheme(dark);resetDemo(false);
  if(k.startsWith("demo_")){let [scene,action]=k.slice(5).split('_');jumpScene(scene);
if(action==="rename"){S.nameValue=currentGroup().name;go('rename')}
else if(action==="rejected"){S.view="group";simulate('timeout')}
else if(action==="draftloss")loseAccess(false);
else if(action)simulate(action);return;}
  db.groups=[];db.incoming=[];db.me=S.profile.name="q"+n+"18";
  endpoint="http://127.0.0.1:18851";
  editorError=joinError=scannerError="";S.recentSelection=[];S.swipe=null;S.draftNote=false;S.offlineDraft=false;
  S.memberProfile=null;S.profileDraft={...S.profile};
  let t=listData("周末采购","",{id:"weekend",createdAt:"2026-12-18",createdTime:"08:00",invitations:[]});
  db.todos=[t];S.active=t.id;
  t.items=["采购牛奶\n要无糖","带袋","苹果","面包","茶叶","纸巾"].map((text,i)=>({text,id:''+i,done:false}));
  const one=s=>s.split(" ").includes(k);
  if(one("login register")){S.view="auth";form={register:k==="register",name:"",endpoint:n==="i"?endpoint:"https://service-dprkqbfy.sealosbja.site",error:"",busy:false}}
  if(one("empty profile account logout more noinvite create recent join scan emptyarchive"))db.todos=[];
  if(one("profile recent join scan members read inbox create"))S.view=k;
  if(k==="create")createDraft={title:"",scope:"personal",selected:[]};
  if(k==="noinvite")S.view="inbox";
  if(k==="account"){accountMenu();return}
  if(k==="logout")S.menu={confirm:true,confirmAct:"logout",confirmLabel:"退出登录",title:"退出登录？",message:"重新登录后可以继续查看你的清单。"};
  if(k==="more")S.menu={account:true,title:"更多",items:[{label:"协作邀请",icon:"users",act:"inbox"}]};
  if(one("blankcard blankdetail add"))t.items=[];
  if(one("blankdetail detail shared readonly archivedetail history expanded checked itemswipe itemdelete longdetail"))S.view="detail";
  if(one("add edit title draft")){S.view="editor";S.editing={mode:one("add draft")?"new":k,item:"0"};S.draft=k==="title"?t.title:k==="edit"?t.items[0].text:""}
  if(one("list swipe delete"))S.layout="list";
  if(k==="personal")S.filter="personal";
  if(k==="menu"){openMenu(t);return}
  if(one("swipe itemswipe"))S.swipe=k==="swipe"?"todo:weekend":"item:0";
  if(one("delete itemdelete")){const it=k==="itemdelete";S.menu={confirm:true,title:"永久删除「"+(it?t.items[0].text:t.title)+"」？",message:(it?"这条事项及其操作记录":"整张清单、全部事项及操作记录")+"将对所有成员永久删除，归档中也会消失，无法恢复。",confirmLabel:"确认永久删除",todo:t.id};}
  if(one("shared sharedboard sharedfilter partner memberprofile readonly read draft archive archivedetail archivemenu history expanded checked historyboard invite inbox picker selected")){t.shared=true;t.members=["Zhou"]}
  if(k==="sharedfilter")S.filter="shared";
  if(k==="partner")S.view="members";
  if(k==="memberprofile"){S.view="profile";S.memberProfile="Zhou"}
  if(one("picker selected")){S.view="recent";if(k==="selected")S.recentSelection=["Zhou"]}
  if(one("readonly read draft")){S.lock={todo:t.id,by:"Zhou"};S.readItem="0"}
  if(one("emptyarchive archive archivedetail archivemenu")){t.archived=true;S.filter="archived"}
  if(k==="archivemenu"){openMenu(t);return}
  if(one("invite inbox"))db.incoming=[{id:"picnic",title:"周末野餐",by:"Zhou"}];
  if(one("history expanded checked historyboard invite inbox long longdetail")){t.items[0].logs=[[db.me,"取消勾选","今天 08:08"],["Zhou","勾选","今天 08:08"]];t.items[0].open=k==="expanded"}
  if(k==="checked"){t.items[0].done=true;t.items[0].logs.unshift(["Zhou","勾选","今天 08:09"])}
  if(one("long longdetail")){
    t.shared=true;t.members=["Zhou"];
    const l=listData("周六全家出游前要一起确认的采购和准备事项清单","",{items:[{id:'7',text:'出发前检查背包里的雨伞和水杯是否都已经带齐',done:false}]});
    db.todos.unshift(l);S.active=l.id;
  }
  if(k==="pending"){t.shared=true;t.members=["Zhou"];t.invitations=[{name:'Lin'+n,pending:true},{name:'Yue'+n,pending:false}];S.view="members"}
  if(k==="invalid"||k==="camera"){S.view="join";S.joinCode=k==="invalid"?"AAAAAAAAAAAAAAAA":"";joinError=k==="invalid"?"邀请码无效或已过期":"当前设备没有可用相机，请手动输入邀请码。"}
  if(k==="filter"){t.shared=true;t.members=["Zhou"];S.filter="shared";t.items[0].done=true}
  if(k==="edit"&&dark){S.editing.item="1";S.draft=t.items[1].text}
  if(k==="preview"){S.invite={title:"周末野餐",by:"Zhou"};S.view="preview"}
  if(k==="busy"){S.view="auth";form={register:false,name:db.me,endpoint:endpoint,error:"",busy:true}} if(k==="failure"){S.view="auth";form={register:false,name:db.me,endpoint:endpoint,error:"连接失败，请检查服务地址和网络后重试。",busy:false}}
  if(k==="conflict"){S.view="conflict";S.editing={mode:"edit",item:"0",latest:"采购牛奶，带袋"};S.draft="采购牛奶，买面包";}
  if(k==="discard"){S.view="editor";S.editing={mode:"new"};S.draft="采购牛奶";S.menu={confirm:true,confirmAct:"discard-edit",confirmLabel:"放弃修改",title:"放弃本次修改？",message:"这次输入的内容不会保存。"}}
  if(k==="archivefail"){S.filter="archived";t.archived=true;archiveError=true;}
  if(k==="savefail"){S.view="editor";S.editing={mode:"new"};S.draft="采购牛奶";editorError="保存失败，草稿已保留。请重试。";}
  if(k==="session"){S.view="auth";form={register:false,name:"",endpoint:endpoint,error:"登录已失效，请重新登录。",busy:false}}
  phone.innerHTML=screenMarkup();layoutCards();
};
