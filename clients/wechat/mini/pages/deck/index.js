const S=require('../../store'),D=S.Deck;
const message=title=>wx.showToast({title,icon:'none',duration:2500});
Page({
  data:{version:'1.2.15',filter:0,role:'',compact:false,search:'',panel:'',zones:[...D.zones.values()],zone:0},
  onLoad(){
    this.folds=new Set();
    try{this.db=S.load();this.render()}
    catch{this.setData({broken:true});message('本地数据异常，已暂停写入')}
  },
  render(){
    const last=this.db.imported?new Date(this.db.imported).toLocaleString():'暂无记录';
    this.setData({...S.present(this.db,{...this.data,folds:this.folds}),last,author:this.db.author});
  },
  save(next,reset=false){
    try{S.commit(next)}catch(e){message(e.message);return}
    if(reset){this.folds.clear();this.setData({filter:0,role:'',search:''})}
    this.db=next;this.close();this.render();message('已保存到本机');
  },
  search(e){this.setData({search:e.detail.value});this.render()},
  choose(e){
    const {role,index}=e.currentTarget.dataset;
    if(role)this.setData({role:role===this.data.role?'':role,filter:this.data.filter===3?0:this.data.filter});
    else this.setData({filter:Number(index),role:index==3||index==0?'':this.data.role});
    this.folds.clear();this.render();
  },
  compact(){this.setData({compact:!this.data.compact});this.render()},
  all(){
    this.folds=this.data.allOpen?new Set(this.data.groups.map(g=>g.key)):new Set();
    this.setData({compact:false});this.render();
  },
  fold(e){
    const key=e.currentTarget.dataset.key;
    if(this.data.compact){this.folds=new Set(this.data.groups.map(g=>g.key));this.setData({compact:false})}
    if(this.folds.has(key))this.folds.delete(key);else this.folds.add(key);
    this.render();
  },
  openImport(){this.plan=null;this.inputText='';this.setData({panel:'import',input:''})},
  input(e){this.inputText=e.detail.value},
  paste(){this.read(this.inputText)},
  file(){
    wx.chooseMessageFile({count:1,type:'file',extension:['json'],
      success:res=>{
        const file=res.tempFiles[0];
        if(!file||file.size>850000)return message('请选择 850 KB 以内的 JSON');
        wx.getFileSystemManager().readFile({filePath:file.path,encoding:'utf8',success:r=>this.read(r.data),fail:()=>message('读取文件失败')});
      },fail:r=>{if(!/cancel/i.test(r.errMsg))message('文件选择失败')}});
  },
  read(text){
    if(this.data.broken)return;
    try{this.plan=S.preview(this.db,text)}catch(e){message(e.message);return}
    const {changes,added}=this.plan;
    if(changes.length){
      this.inputText='';
      this.setData({panel:'review',input:'',added,changes,
        protectedCount:changes.filter(c=>c.protect).length,
        picked:changes.filter(c=>c.selected).length});
      return;
    }
    if(!added){this.close();message('没有需要合并的变更');return}
    const plan=this.plan;
    wx.showModal({title:'合并到本机？',content:'新增 '+added+' 条，合并后共 '+(this.db.papers.length+added)+' 条。请确认备份来自自己的账号。',confirmText:'合并',
      success:r=>{if(r.confirm&&this.plan===plan)this.accept()}});
  },
  pick(e){
    const i=e.currentTarget.dataset.index,c=this.plan.changes[i];
    c.selected=!c.selected;
    this.setData({changes:this.plan.changes,picked:this.plan.changes.filter(c=>c.selected).length});
  },
  accept(){
    if(!this.plan)return;
    if(!this.plan.added&&!this.plan.changes.some(c=>c.selected)){this.close();message('已保留本机记录');return}
    const next=S.resolve(this.db,this.plan);
    this.save(next,true);
  },
  settings(){
    this.setData({panel:'prefs',name:this.db.author,zone:[...D.zones.keys()].indexOf(this.db.conferenceZone)});
    this.transfers=D.transferOptions(this.db.papers);
    this.setData({transfers:this.transfers.map(({title,choices,current,selected},i)=>({title,choices,current,selected,i}))});
    this.overrides=new Map();this.listEdits();
  },
  pickTransfer(e){
    const i=e.currentTarget.dataset.index;
    const transfers=this.data.transfers.slice();
    transfers[i]={...transfers[i],selected:Number(e.detail.value)};
    this.setData({transfers});
  },
  listEdits(){
    const rows=S.Deck.describe(this.db.papers,this.data.name);
    this.setData({items:rows.map((p,i)=>({i,title:p.title,venue:p.venue,selected:this.overrides.has(i)?this.overrides.get(i):p.authorRoles.includes('通讯作者')}))});
  },
  name(e){this.setData({name:e.detail.value});this.listEdits()},
  zone(e){this.setData({zone:Number(e.detail.value)})},
  edit(e){
    const i=e.currentTarget.dataset.index;
    this.overrides.set(i,!this.data.items[i].selected);this.listEdits();
  },
  apply(){
    const author=this.data.name.trim();
    const papers=this.db.papers.map((p,i)=>this.overrides.has(i)?{...p,correspondenceOverride:this.overrides.get(i)}:p);
    const edits=this.data.transfers.filter(r=>r.selected!==this.transfers[r.i].selected)
      .map(r=>({ids:this.transfers[r.i].ids,selected:r.selected}));
    try{
      this.save({...this.db,author,papers:D.applyTransfers(papers,edits),conferenceZone:[...D.zones.keys()][this.data.zone]});
    }catch(err){message(err.message)}
  },
  copy(){
    wx.showModal({title:'复制备份？',content:'剪贴板中将含论文标题、作者、备注和评分。请仅粘贴到可信设备。',success:r=>{
      if(r.confirm)wx.setClipboardData({data:JSON.stringify(this.db),fail:()=>message('无法复制，请检查剪贴板权限')});
    }});
  },
  clear(){
    wx.showModal({title:'清空本机记录？',content:'所有已导入数据和本地标记将被清空，无法恢复。',confirmText:'清空',success:r=>{
      if(!r.confirm)return;
      try{wx.removeStorageSync(S.key);this.db=S.load();this.setData({broken:false,role:'',filter:0,search:''});this.close();this.render()}catch{message('未能清空')}
    }});
  },
  feedback(){wx.setClipboardData({data:'https://paperdeck.pilab.work/feedback/',success:()=>message('已复制反馈地址，请在浏览器打开')})},
  close(){this.plan=null;this.inputText='';this.setData({panel:'',changes:[],items:[],transfers:[],name:'',input:''})}
});
