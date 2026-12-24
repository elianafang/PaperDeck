App({
  onLaunch(){
    if(!wx.getUpdateManager)return;
    const updater=wx.getUpdateManager();
    updater.onUpdateReady(()=>wx.showModal({
      title:'新版已就绪',content:'重启 PaperDeck 使用新版本？未保存的编辑会丢失。',
      confirmText:'重启',success:r=>{if(r.confirm)updater.applyUpdate()}
    }));
    updater.onUpdateFailed(()=>wx.showToast({title:'新版下载失败，下次打开重试',icon:'none'}));
  }
});
