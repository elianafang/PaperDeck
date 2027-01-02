using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows.Forms;
using System.Drawing;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using System.Reflection;
[assembly: AssemblyTitle("PaperDeck")]
[assembly: AssemblyProduct("PaperDeck")]
[assembly: AssemblyVersion("1.2.29.32")]
sealed partial class PaperDeck:Form {
    const string Local="https://paperdeck.local/index.html";
    readonly string assets=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"assets");
    readonly WebView2 home=new WebView2 {Dock=DockStyle.Fill};
    CoreWebView2Environment env;
    Form popup;
    readonly JavaScriptSerializer json=new JavaScriptSerializer {MaxJsonLength=8000000};
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern bool SetProcessDpiAwarenessContext(IntPtr value);
    [STAThread] static void Main(string[] args){
        try { SetProcessDpiAwarenessContext(new IntPtr(-4)); } catch(EntryPointNotFoundException) {}
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        // Launching the shortcut again brings back a hidden widget. Keep one
        // writer per signed-in user's local dashboard and WebView2 profile.
        string sid;
        using(var identity=System.Security.Principal.WindowsIdentity.GetCurrent())
            sid=identity.User.Value;
        using(var signal=new System.Threading.EventWaitHandle(false,System.Threading.EventResetMode.AutoReset,
                @"Local\PaperDeck.Reveal."+sid,out var first)){
            if(!first){signal.Set();return;}
            using(var app=new PaperDeck()){
                System.Threading.RegisteredWaitHandle registration=null;
                app.Shown+=async (sender,e)=>{
                    registration=System.Threading.ThreadPool.RegisterWaitForSingleObject(signal,(state,timedOut)=>{
                        try{app.BeginInvoke(new Action(app.Reveal));}
                        catch(InvalidOperationException){} // The user is quitting.
                    },null,System.Threading.Timeout.Infinite,false);
                    await Cleanup(args);
                };
                try{Application.Run(app);}
                finally{registration?.Unregister(null);}
            }
        }
    }
    PaperDeck(){
        Text="PaperDeck";Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        StartPosition=FormStartPosition.CenterScreen;
        ClientSize=new Size(750,810);MinimumSize=new Size(395,510);
        BackColor=Color.FromArgb(8,8,9);
        home.DefaultBackgroundColor=BackColor;
        Controls.Add(home); SetupWidget(); Shown+=Init; FormClosed+=(s,e)=>CloseEls();
    }
    static void Configure(WebView2 v) {
        var c=v.CoreWebView2;
        c.Settings.AreDevToolsEnabled=false;
        c.Settings.IsWebMessageEnabled=false;
        c.Settings.AreHostObjectsAllowed=false;
        c.Settings.IsPasswordAutosaveEnabled=false;
        c.Settings.IsGeneralAutofillEnabled=false;
        c.NewWindowRequested+=(s,e)=>e.Handled=true;
        c.DownloadStarting+=(s,e)=>e.Cancel=true;
        c.PermissionRequested+=(s,e)=>e.State=CoreWebView2PermissionState.Deny;
    }
    async void Init(object sender, EventArgs args){
        try{
            var root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"PaperDeck","WebView");
            env=await CoreWebView2Environment.CreateAsync(null,root);
            await home.EnsureCoreWebView2Async(env);Configure(home);
            var c=home.CoreWebView2;
            c.Settings.IsWebMessageEnabled=true;
            c.Settings.IsZoomControlEnabled=false;
            c.WebMessageReceived+=Command;
            c.SetVirtualHostNameToFolderMapping("paperdeck.local",Path.Combine(assets,"ui"),CoreWebView2HostResourceAccessKind.Deny);
            c.NavigationStarting+=(s,e)=>{
                if(e.Uri==Local){CloseEls();return;}
                e.Cancel=true;
                if(c.Source==Local && popup==null &&
                  (e.Uri=="https://paperdeck.local/connect/questions"||e.Uri=="https://paperdeck.local/connect/feedback")){
                    if(e.Uri.EndsWith("/feedback")){BeginInvoke(new Action(Feedback));return;}
                    string url="https://paperdeck-mac.vercel.app/#questions";
                    try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(url){UseShellExecute=true});}
                    catch{MessageBox.Show("请在浏览器中打开 "+url,"PaperDeck");}
                    return;
                }
                string target=Target(e.Uri);
                if(target!=null && c.Source==Local)BeginInvoke(new Action(()=>Portal(target)));
            };
            c.Navigate(Local);
        }catch(Exception){
            MessageBox.Show("请完整解压文件，并安装 Microsoft Edge WebView2 Runtime 后重试。","PaperDeck");
            Close();
        }
    }
    async void Feedback(){
        if(popup!=null)return;
        const string url="https://paperdeck-mac.vercel.app/feedback/";
        var f=popup=new Form{Text="PaperDeck · 反馈",ClientSize=new Size(465,530),MinimumSize=new Size(360,410),StartPosition=FormStartPosition.CenterParent};
        var view=new WebView2{Dock=DockStyle.Fill,DefaultBackgroundColor=Color.FromArgb(21,19,22)};
        f.Controls.Add(view);
        f.FormClosed+=(s,e)=>popup=null;
        f.Show(this);
        try{
            await view.EnsureCoreWebView2Async(env);
            if(f.IsDisposed)return;
            Configure(view);
            view.CoreWebView2.NavigationStarting+=(s,e)=>{e.Cancel=e.Uri!=url;};
            view.CoreWebView2.Navigate(url);
        }catch{if(!f.IsDisposed){MessageBox.Show(f,"无法打开反馈，请稍后重试。","PaperDeck");f.Close();}}
    }
    bool FocusPortal(string profile){
        if(popup.WindowState==FormWindowState.Minimized)popup.WindowState=FormWindowState.Normal;
        popup.Show();popup.BringToFront();popup.Activate();
        return profile!=null && (popup.Tag as string)==profile;
    }
    static string Target(string command){
        if(command=="https://paperdeck.local/connect/openreview")return "https://openreview.net/";
        if(command=="https://paperdeck.local/connect/ieee")return "https://publishingportal.ieee.org/app/dashboard";
        if(command=="https://paperdeck.local/connect/cmt")return "https://cmt3.research.microsoft.com/";
        if(command=="https://paperdeck.local/connect/springer")return "https://link.springernature.com/home/";
        if(command=="https://paperdeck.local/connect/taylor")return "https://rp.tandfonline.com/dashboard/";
        if(command=="https://paperdeck.local/connect/bmj")return "https://whereismypaper.bmj.com/";
        if(command=="https://paperdeck.local/connect/frontiers")return "https://www.frontiersin.org/my-frontiers/overview";
        if(command=="https://paperdeck.local/connect/wiley")return "https://authors.wiley.com/dashboard";
        const string scholar="https://paperdeck.local/connect/scholarone/";
        if(command.StartsWith(scholar,StringComparison.Ordinal)){
            var journal=command.Substring(scholar.Length);
            if(System.Text.RegularExpressions.Regex.IsMatch(journal,@"\A[a-z0-9][a-z0-9_-]{0,63}\z"))
                return "https://mc.manuscriptcentral.com/"+journal;
            return null;
        }
        const string china="https://paperdeck.local/connect/elsevier-cn";
        const string em="https://paperdeck.local/connect/elsevier-em/";
        if(command==china)return "https://webapps.elsevier.cn/st-wechat/manuscript-query";
        if(command.StartsWith(china+"/",StringComparison.Ordinal)){
            var key=command.Substring(china.Length+1);
            if(System.Text.RegularExpressions.Regex.IsMatch(key,@"\A[A-Za-z0-9_-]{1,160}\z"))
                return "https://webapps.elsevier.cn/st-wechat/manuscript-status?id="+key;
        }
        if(command.StartsWith(em,StringComparison.Ordinal)){
            var code=command.Substring(em.Length);
            if(System.Text.RegularExpressions.Regex.IsMatch(code,@"\A[a-z0-9][a-z0-9_-]{0,63}\z"))
                return "https://www.editorialmanager.com/"+code+"/";
        }
        return null;
    }
    static bool IsListHost(string original,string host) =>
        host==original || original=="link.springernature.com" && host=="my-profile.springernature.com";
    // Only a visible publisher window may handle ORCID. No secrets on these pages.
    static bool InteractiveOrcid(Uri u,string original) {
        if(u.Scheme!="https" || !u.IsDefaultPort || u.UserInfo!="" ||
           (original!="authors.wiley.com" && original!="rp.tandfonline.com" && original!="whereismypaper.bmj.com" && original!="www.frontiersin.org"))return false;
        if(u.Host=="orcid.org")return true;
        if(original=="whereismypaper.bmj.com"||original=="www.frontiersin.org")return false;
        if(original=="rp.tandfonline.com")return u.Host=="api.taylorfrancis.com" &&
            (u.AbsolutePath=="/v2/auth/user/auth/orcid" || u.AbsolutePath=="/v2/auth/user/auth/orcid/callback");
        return (u.Host=="wiley.scienceconnect.io" || u.Host=="scienceconnect.io") &&
            new[]{"/api/oauth/2/orcid/start","/api/oauth/2/orcid/callback","/proxy/api/oauth/2/orcid/start","/proxy/api/oauth/2/orcid/callback"}.Contains(u.AbsolutePath);
    }
    static bool Allowed(Uri u,string original) {
        if(u.Scheme!="https" || !u.IsDefaultPort || u.UserInfo!="")return false;
        if(original=="webapps.elsevier.cn")return u.Host==original && u.AbsolutePath.StartsWith("/st-wechat/",StringComparison.Ordinal);
        if(original=="www.editorialmanager.com")return u.Host==original || u.Host=="id.elsevier.com" || u.Host=="auth.elsevier.com";
        if(IsListHost(original,u.Host))return true;
        if(original=="rp.tandfonline.com")return u.Host=="accounts.taylorfrancis.com" ||
            (u.Host=="new-api.taylorfrancis.com" && (u.AbsolutePath=="/user-auth/authorize" ||
              u.AbsolutePath=="/user-auth/callback" || u.AbsolutePath.StartsWith("/user-auth/callback/",StringComparison.Ordinal))) ||
            (u.Host=="api.taylorfrancis.com" && u.AbsolutePath=="/v2/auth/user/auth/authorize");
        if(original=="authors.wiley.com")return u.Host=="wiley.scienceconnect.io";
        if(original=="link.springernature.com")return u.Host=="idp.springernature.com";
        return original=="publishingportal.ieee.org" && (u.Host=="ieee.org" || u.Host.EndsWith(".ieee.org",StringComparison.Ordinal) ||
            new[]{"usermanagement.chronoshub.tech","auth.submission.researchexchange.com","ieee.submission.researchexchange.com","ieee-rex.scienceconnect.io","scienceconnect.io"}.Contains(u.Host));
    }
    async void Portal(string target,string profile=null){
        if(popup!=null){FocusPortal(profile);return;}
        var host=new Uri(target).Host;
        var f=popup=new Form{Text="PaperDeck · "+host,Tag=profile,Width=1120,Height=800,MinimumSize=new Size(490,410),StartPosition=FormStartPosition.CenterParent};
        var remote=new WebView2 { Dock=DockStyle.Fill };
        var bar=new FlowLayoutPanel {Dock=DockStyle.Top,Height=45,Padding=new Padding(4),WrapContents=false};
        var back=new Button{Text="返回列表",AutoSize=true};
        var read=new Button{Text="读取投稿",AutoSize=true,Enabled=false};
        var domain=new Label{AutoSize=true,Padding=new Padding(6,6,0,0)};
        bar.Controls.AddRange(new Control[]{back,read,domain});
        f.Controls.Add(remote);f.Controls.Add(bar);
        f.FormClosed+=async (s,e)=>{
            popup=null;
            if(profile!=null&&!Disposing&&!IsDisposed)await Emit(new{kind="portal",name=profile,status="closed"});
        };
        try{
            f.Show(this);
            if(profile!=null)await Emit(new{kind="portal",name=profile,status="opened"});
            if(f.IsDisposed)return;
            await InitProfile(remote,profile ?? (host=="cmt3.research.microsoft.com"?"CMT":host=="rp.tandfonline.com"?"Taylor & Francis":host=="mc.manuscriptcentral.com"?"ScholarOne":host=="whereismypaper.bmj.com"?"BMJ":host=="www.frontiersin.org"?"Frontiers":host=="authors.wiley.com"?"Wiley":null));
            if(f.IsDisposed)return;
            Configure(remote);
            var c=remote.CoreWebView2;
            c.NavigationStarting+=(s,e)=>{
                Uri url;
                if(!Uri.TryCreate(e.Uri,UriKind.Absolute,out url)||(!Allowed(url,host)&&!InteractiveOrcid(url,host))){e.Cancel=true;domain.Text="仅允许平台官方网站";return;}
                domain.Text=url.Host+(url.Host=="orcid.org"?" · 请完成 ORCID 登录与授权":profile==null?"":" · 登录后点「读取投稿」");read.Enabled=false;
            };
            bool pageReady=false;
            c.NavigationStarting+=(s,e)=>pageReady=false;
            c.NavigationCompleted+=(s,e)=>{
                pageReady=e.IsSuccess;
                read.Enabled=back.Enabled && pageReady && IsListHost(host,remote.Source.Host);
                if(!pageReady && e.WebErrorStatus!=CoreWebView2WebErrorStatus.OperationCanceled)
                    domain.Text="官网加载失败，请检查网络后点「"+back.Text+"」重试";
            };
            if(host=="webapps.elsevier.cn")back.Text="按稿号查询";
            back.Click+=(s,e)=>c.Navigate(host=="webapps.elsevier.cn"?"https://webapps.elsevier.cn/st-wechat/manuscript-query":target);
            read.Click+=async (s,e)=>{
                if(!IsListHost(host,remote.Source.Host))return;
                read.Enabled=false;back.Enabled=false;read.Text="读取中…";
                try{
                    var script=File.ReadAllText(Path.Combine(assets,"reader.js")).Replace("__RUN_ID__",Guid.NewGuid().ToString("N"));
                    if(host=="mc.manuscriptcentral.com")script=script.Replace("__SCHOLAR_SITE__",new Uri(target).AbsolutePath.Trim('/'));
                    var start=c.Source;
                    var batch=host=="cmt3.research.microsoft.com"?new CmtBatch():null;
                    for(int i=0;i<90&&!f.IsDisposed&&(batch!=null||c.Source==start);i++){
                        if(!pageReady){await Task.Delay(1000);continue;}
                        if(!IsListHost(host,remote.Source.Host))break;
                        var page=c.Source;
                        var result=json.Deserialize<string>(await c.ExecuteScriptAsync(script));
                        if(f.IsDisposed)return;
                        if(!pageReady||page!=c.Source)continue;
                        if(!String.IsNullOrEmpty(result)){
                            var data=json.Deserialize<System.Collections.Generic.Dictionary<string,object>>(result);
                            if(data.ContainsKey("error")){MessageBox.Show(f,Convert.ToString(data["error"]),"PaperDeck");return;}
                            if(batch!=null){
                                string next=batch.Accept(json.Deserialize<CmtBatch.Page>(result));
                                if(next!=null){pageReady=false;c.Navigate(next);continue;}
                                result=json.Serialize(batch.Result());
                            }
                            await home.CoreWebView2.ExecuteScriptAsync("window.receivePapers("+json.Serialize(result)+","+json.Serialize(profile??(host=="openreview.net"?"OpenReview":host=="publishingportal.ieee.org"?"IEEE":host=="cmt3.research.microsoft.com"?"CMT":host=="link.springernature.com"?"Springer Nature":host=="rp.tandfonline.com"?"Taylor & Francis":host=="mc.manuscriptcentral.com"?"ScholarOne":host=="whereismypaper.bmj.com"?"BMJ":host=="www.frontiersin.org"?"Frontiers":host=="authors.wiley.com"?"Wiley":"Elsevier"))+")");
                            f.Close();return;
                        }
                        await Task.Delay(1000);
                    }
                    if(!f.IsDisposed)MessageBox.Show(f,"请检查登录状态，待投稿列表加载完毕后重试。");
                }catch{if(!f.IsDisposed)MessageBox.Show(f,"未读到投稿，请检查官网页面。");}
                finally{if(!f.IsDisposed){read.Text="读取投稿";read.Enabled=IsListHost(host,remote.Source.Host);back.Enabled=true;}}
            };
            c.Navigate(target);
        }catch{if(!f.IsDisposed){f.Close();MessageBox.Show("无法启动登录窗口。");}}
    }
}
