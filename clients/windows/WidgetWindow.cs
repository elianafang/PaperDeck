using System;
using System.IO;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

sealed partial class PaperDeck {
    const int ToolWindow=0x80, AppWindow=0x40000;
    const int NoSize=1, NoMove=2, NoActivate=0x10, FrameChanged=0x20;
    static readonly IntPtr BottomWindow=new IntPtr(1);
    [DllImport("user32.dll")]
    static extern bool SetWindowPos(IntPtr window,IntPtr after,int x,int y,int w,int h,int flags);
    [DllImport("user32.dll")]
    static extern uint GetDpiForWindow(IntPtr window);

    static string WidgetFile=>Path.Combine(DataRoot,"desktop-widget.json");
    WidgetLayout placement;
    NotifyIcon tray;
    ContextMenuStrip trayMenu;
    ToolStripMenuItem visibilityItem,modeItem,compactItem,opacityItem,automaticItem;
    readonly Timer pointerTimer=new Timer{Interval=16};
    Point pointerStart;
    Rectangle originalFrame,normalFrame;
    bool resizing,dialogOpen,hovering,webReady,layoutChanging;
    int desiredHeight=440,widgetScale=100;

    // Tool windows live off the taskbar. Leave activation enabled for keyboard
    // search and forms; send the widget down when a different app takes focus.
    bool OnDesktop => placement!=null && placement.Desktop;
    int Dpi {
        get{
            if(IsHandleCreated)try{
                int dpi=(int)GetDpiForWindow(Handle);
                if(dpi>0)return dpi;
            }catch(EntryPointNotFoundException){}
            return DeviceDpi>0?DeviceDpi:96;
        }
    }

    // Do not re-parent WebView2 or recreate it when the user switches modes.
    protected override CreateParams CreateParams {
        get{
            var p=base.CreateParams;
            if(OnDesktop)p.ExStyle=(p.ExStyle & ~AppWindow)|ToolWindow;
            return p;
        }
    }
    void SaveWidget(){
        try{
            Directory.CreateDirectory(DataRoot);
            var pending=WidgetFile+".tmp";
            File.WriteAllText(pending,json.Serialize(placement));
            if(File.Exists(WidgetFile))File.Replace(pending,WidgetFile,null);
            else File.Move(pending,WidgetFile);
        }catch(IOException){}catch(UnauthorizedAccessException){}
    }
    void SetupWidget(){
        try{
            if(File.Exists(WidgetFile))placement=json.Deserialize<WidgetLayout>(File.ReadAllText(WidgetFile));
        }catch(Exception){placement=null;}
        if(placement==null)placement=new WidgetLayout();
        placement.Validate();
        if(OnDesktop){
            StartPosition=FormStartPosition.Manual;
            MinimumSize=Size.Empty;
            FormBorderStyle=FormBorderStyle.None;
            Bounds=placement.Fit(WidgetArea(),Dpi,placement.Compact?184:440,100,false);
        }
        pointerTimer.Tick+=TrackPointer;
        Shown+=(s,e)=>{
            BuildTray();
            if(OnDesktop){FitWidget();RoundWidget();ApplyOpacity();}
        };
        Deactivate+=(s,e)=>{
            if(OnDesktop && !IsDisposed && IsHandleCreated)BeginInvoke(new Action(LowerWidget));
        };
        SizeChanged+=(s,e)=>{ if(OnDesktop && !layoutChanging)RoundWidget(); };
        FormClosed+=(s,e)=>{
            pointerTimer.Dispose();
            if(tray!=null){tray.Visible=false;tray.Dispose();}
            if(trayMenu!=null)trayMenu.Dispose();
        };
    }
    void LowerWidget(){
        if(!OnDesktop||!Visible||ContainsFocus||popup!=null||dialogOpen||layoutChanging||IsDisposed)return;
        SetWindowPos(Handle,BottomWindow,0,0,0,0,NoActivate|NoMove|NoSize);
    }
    Rectangle WidgetArea(){
        return (placement.X.HasValue?Screen.FromPoint(new Point(placement.X.Value,placement.Y.Value)):Screen.PrimaryScreen).WorkingArea;
    }
    void FitWidget(){
        if(!OnDesktop || pointerTimer.Enabled || layoutChanging || IsDisposed)return;
        var box=placement.Fit(WidgetArea(),Dpi,desiredHeight,widgetScale,dialogOpen);
        if(Bounds!=box)Bounds=box;
    }
    void RoundWidget(){
        if(!OnDesktop||Width<50||Height<50)return;
        int d=WidgetLayout.Pixels(30,Dpi);
        using(var p=new GraphicsPath()){
            p.AddArc(0,0,d,d,180,90);p.AddArc(Width-d,0,d,d,270,90);
            p.AddArc(Width-d,Height-d,d,d,0,90);p.AddArc(0,Height-d,d,d,90,90);
            p.CloseFigure();Region=new Region(p);
        }
    }
    void ApplyOpacity(){
        double next=1;
        if(OnDesktop && !dialogOpen && !hovering)
            next=(placement.Compact?placement.Opacity:Math.Max(placement.Opacity,92))/100d;
        if(Opacity!=next)Opacity=next;
    }
    void SetDesktop(bool desktop){
        if(OnDesktop==desktop || popup!=null || pointerTimer.Enabled)return;
        layoutChanging=true;
        try{
            bool shown=Visible;
            if(WindowState!=FormWindowState.Normal)WindowState=FormWindowState.Normal;
            if(!OnDesktop)normalFrame=Bounds;
            // Explorer reads taskbar eligibility when the window is shown.
            if(shown)Hide();
            placement.Desktop=desktop;
            hovering=false;
            MinimumSize=Size.Empty;
            Region=null;
            FormBorderStyle=desktop?FormBorderStyle.None:FormBorderStyle.Sizable;
            UpdateStyles();
            if(desktop){
                Bounds=placement.Fit(WidgetArea(),Dpi,desiredHeight,widgetScale,dialogOpen);
                RoundWidget();
            }else{
                var area=Screen.FromRectangle(normalFrame.IsEmpty?Bounds:normalFrame).WorkingArea;
                int w=Math.Min(area.Width,normalFrame.IsEmpty?WidgetLayout.Pixels(750,Dpi):normalFrame.Width);
                int h=Math.Min(area.Height,normalFrame.IsEmpty?WidgetLayout.Pixels(810,Dpi):normalFrame.Height);
                MinimumSize=new Size(395,510);
                int x=normalFrame.IsEmpty?area.Left+(area.Width-w)/2:normalFrame.Left;
                int y=normalFrame.IsEmpty?area.Top+(area.Height-h)/2:normalFrame.Top;
                Bounds=new Rectangle(WidgetLayout.Clamp(x,area.Left,area.Right-w),WidgetLayout.Clamp(y,area.Top,area.Bottom-h),w,h);
            }
            ApplyOpacity();
            SetWindowPos(Handle,IntPtr.Zero,0,0,0,0,NoMove|NoSize|NoActivate|FrameChanged|4);
            if(shown)Show();
        }finally{layoutChanging=false;}
        SaveWidget();WidgetEvent("state");
    }
    void ChangeVisibility(){
        if(Visible && WindowState!=FormWindowState.Minimized){
            if(popup!=null){popup.Activate();return;}
            if(dialogOpen){Activate();return;}
            hovering=false;ApplyOpacity();Hide();
        }else Reveal();
    }
    void Reveal(){
        if(IsDisposed||Disposing)return;
        if(WindowState==FormWindowState.Minimized)WindowState=FormWindowState.Normal;
        FitWidget();
        Show();BringToFront();Activate();
        if(popup!=null)popup.Activate();
    }
    void SetOpacity(int value){
        if(value!=60 && value!=75 && value!=90 && value!=100)return;
        placement.Opacity=value;ApplyOpacity();SaveWidget();WidgetEvent("state");
    }
    void RestoreAutomatic(){
        placement.Automatic();FitWidget();SaveWidget();
    }
    void BuildTray(){
        trayMenu=new ContextMenuStrip();
        ToolStripMenuItem Add(string name,Action action){
            var item=new ToolStripMenuItem(name);
            item.Click+=(s,e)=>action();
            trayMenu.Items.Add(item);return item;
        }
        visibilityItem=Add("",ChangeVisibility);
        compactItem=Add("",()=>{Reveal();WidgetEvent("toggle");});
        modeItem=Add("",()=>{SetDesktop(!OnDesktop);Reveal();});
        automaticItem=Add("恢复自动大小",RestoreAutomatic);
        opacityItem=Add("缩略不透明度",()=>{});
        foreach(int value in new[]{60,75,90,100}){
            var option=new ToolStripMenuItem(value+"%"){Tag=value};
            option.Click+=(s,e)=>SetOpacity(value);
            opacityItem.DropDownItems.Add(option);
        }
        trayMenu.Items.Add(new ToolStripSeparator());
        Add("刷新投稿",()=>WidgetEvent("refresh"));
        Add("设置与备份…",()=>{Reveal();WidgetEvent("settings");});
        trayMenu.Items.Add(new ToolStripSeparator());
        Add("退出 PaperDeck",Close);
        trayMenu.Opening+=(s,e)=>{
            visibilityItem.Text=(Visible&&WindowState!=FormWindowState.Minimized?"隐藏":"显示")+(OnDesktop?"桌面小组件":"主窗口");
            visibilityItem.Enabled=!dialogOpen&&popup==null;
            modeItem.Text=OnDesktop?"切换为普通窗口":"切换为桌面小组件";
            modeItem.Enabled=popup==null && !dialogOpen;
            compactItem.Text=placement.Compact?"展开投稿详情":"缩为总览";
            compactItem.Enabled=webReady && popup==null && !dialogOpen;
            automaticItem.Visible=opacityItem.Visible=OnDesktop;
            foreach(ToolStripMenuItem option in opacityItem.DropDownItems)
                option.Checked=(int)option.Tag==placement.Opacity;
        };
        tray=new NotifyIcon{Icon=Icon,Text="PaperDeck",ContextMenuStrip=trayMenu,Visible=true};
        tray.MouseClick+=(s,e)=>{if(e.Button==MouseButtons.Left)ChangeVisibility();};
    }

    void WidgetEvent(string action){
        if(!webReady || IsDisposed || home.CoreWebView2?.Source!=Local)return;
        home.CoreWebView2.PostWebMessageAsJson(json.Serialize(new{
            kind="widget",action,desktop=OnDesktop,compact=placement.Compact,opacity=placement.Opacity
        }));
    }
    partial void DesktopCommand(Dictionary<string,string> req){
        if(!req.TryGetValue("action",out var action))return;
        if(action=="ready"){
            webReady=true;WidgetEvent("state");return;
        }
        if(!webReady)return;
        switch(action){
            case "layout":
                if(!req.TryGetValue("height",out var h)||!int.TryParse(h,out var height)||
                   !req.TryGetValue("scale",out var s)||!int.TryParse(s,out var scale)||
                   !req.TryGetValue("compact",out var mini)||!req.TryGetValue("dialog",out var modal))return;
                desiredHeight=WidgetLayout.Clamp(height,80,3000);
                widgetScale=WidgetLayout.Clamp(scale,80,150);
                dialogOpen=modal=="1";
                if(placement.Compact!=(mini=="1")){
                    placement.Compact=mini=="1";SaveWidget();
                }
                FitWidget();ApplyOpacity();break;
            case "move":case "resize":
                if(!OnDesktop||dialogOpen||pointerTimer.Enabled||(MouseButtons&MouseButtons.Left)==0)return;
                resizing=action=="resize";
                if(resizing && placement.Compact)return;
                pointerStart=Cursor.Position;originalFrame=Bounds;
                pointerTimer.Start();break;
            case "hover":case "leave":
                hovering=action=="hover";ApplyOpacity();break;
            case "hide":if(OnDesktop)ChangeVisibility();break;
            case "window":case "desktop":SetDesktop(action=="desktop");break;
            case "opacity":
                if(req.TryGetValue("value",out var v)&&int.TryParse(v,out var opacity))SetOpacity(opacity);
                break;
            case "auto":RestoreAutomatic();break;
        }
    }
    void TrackPointer(object sender,EventArgs e){
        var now=Cursor.Position;
        int dx=now.X-pointerStart.X,dy=now.Y-pointerStart.Y;
        if(resizing){
            var work=Screen.FromRectangle(originalFrame).WorkingArea;
            int minW=WidgetLayout.Pixels(380,Dpi),minH=WidgetLayout.Pixels(200,Dpi);
            int w=WidgetLayout.Clamp(originalFrame.Width+dx,minW,work.Right-originalFrame.Left);
            int h=WidgetLayout.Clamp(originalFrame.Height+dy,minH,work.Bottom-originalFrame.Top);
            Size=new Size(w,h);
        }else{
            var work=Screen.FromPoint(now).WorkingArea;
            Location=new Point(WidgetLayout.Clamp(originalFrame.Left+dx,work.Left,work.Right-Width),
                               WidgetLayout.Clamp(originalFrame.Top+dy,work.Top,work.Bottom-Height));
        }
        if((MouseButtons&MouseButtons.Left)!=0)return;
        pointerTimer.Stop();
        placement.X=Left;placement.Y=Top;
        if(resizing && originalFrame.Size!=Size)placement.Remember(Size,Dpi);
        FitWidget();SaveWidget();
        hovering=Bounds.Contains(now);
        ApplyOpacity();
    }
    protected override void WndProc(ref Message m){
        base.WndProc(ref m);
        // Display configuration, work area, or per-monitor DPI changed.
        if((m.Msg==0x7e||m.Msg==0x1a||m.Msg==0x2e0)&&OnDesktop&&IsHandleCreated&&!IsDisposed)
            BeginInvoke(new Action(()=>{if(!IsDisposed){FitWidget();RoundWidget();}}));
    }
}
