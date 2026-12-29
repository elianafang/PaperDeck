using System;
using System.Collections.Generic;
using System.IO;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using Microsoft.Web.WebView2.WinForms;

sealed partial class PaperDeck {
    Form elsForm;
    WebView2 elsView;
    string elsTicket,elsStep;
    bool elsReady;

    static bool ElsevierPage(string address){
        Uri url;
        return Uri.TryCreate(address,UriKind.Absolute,out url) &&
            Allowed(url,"webapps.elsevier.cn") &&
            (url.AbsolutePath=="/st-wechat/manuscript-query" || url.AbsolutePath=="/st-wechat/manuscript-status");
    }
    void ElsEvent(string ticket,object data){
        if(!IsDisposed && !home.IsDisposed && home.CoreWebView2?.Source==Local)
            _=home.CoreWebView2.ExecuteScriptAsync("window.elsevierEvent("+json.Serialize(ticket)+","+json.Serialize(json.Serialize(data))+")");
    }
    void CloseEls(){
        var f=elsForm;
        elsForm=null;elsTicket=null;elsView=null;elsReady=false;
        if(f!=null && !f.IsDisposed)f.Dispose();
    }
    partial void ElsevierCommand(Dictionary<string,string> req){
        _=HandleElsevier(req);
    }
    async System.Threading.Tasks.Task HandleElsevier(Dictionary<string,string> req){
        string key,op,body;
        if(!req.TryGetValue("ticket",out key)||!req.TryGetValue("action",out op)||!req.TryGetValue("payload",out body))return;
        try{
            if(op=="terms"||op=="privacy"){
                var policy=op=="terms"?"elsevier.com-terms-and-conditions-chinese":"privacy-policy-zh-cn";
                System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("https://www.elsevier.cn/legal/"+policy){UseShellExecute=true});
                return;
            }
            if(op=="notify"){
                tray?.ShowBalloonTip(5000,"PaperDeck · Elsevier",
                    body=="new"?"发现新增投稿。":body=="multiple"?"多项投稿进展有变化。":
                    body=="reviews"?"评审人数有变化，请查看最新进展。":"稿件状态有变化，请查看最新进展。",ToolTipIcon.Info);
                return;
            }
            if(!Regex.IsMatch(key??"", @"\A[a-f0-9]{32}\z"))return;
            if(op=="open"){
                var target=Target("https://paperdeck.local/connect/elsevier-cn"+(body.Length>0?"/"+body:""));
                if(elsForm!=null||popup!=null||!ElsevierPage(target)){ElsEvent(key,new{kind="cancel"});return;}
                // Keep the zip layout understood by already-installed updaters.
                using(var reader=new StreamReader(typeof(PaperDeck).Assembly.GetManifestResourceStream("elsevier-step.js")))
                    elsStep=reader.ReadToEnd();
                elsTicket=key;
                var f=elsForm=new Form{Text="PaperDeck · Elsevier 安全验证 · webapps.elsevier.cn",
                    Width=530,Height=710,StartPosition=FormStartPosition.CenterScreen};
                var remote=elsView=new WebView2{Dock=DockStyle.Fill};
                f.Controls.Add(remote);
                f.FormClosed+=(sender,args)=>{
                    if(elsForm!=f)return;
                    elsForm=null;elsView=null;elsTicket=null;elsReady=false;
                    ElsEvent(key,new{kind="cancel"});
                };
                // Initialize the native surface without showing or activating a window.
                var handle=f.Handle;
                remote.CreateControl();
                await remote.EnsureCoreWebView2Async(env);
                if(f!=elsForm)return;
                Configure(remote);
                var c=remote.CoreWebView2;
                c.Settings.AreDefaultScriptDialogsEnabled=false;
                c.NavigationStarting+=(s,e)=>{
                    if(f!=elsForm){e.Cancel=true;return;}
                    elsReady=false;
                    if(!ElsevierPage(e.Uri)){e.Cancel=true;ElsEvent(key,new{kind="blocked"});}
                };
                c.WebResourceResponseReceived+=(s,e)=>{
                    if(f!=elsForm||e.Response.StatusCode!=429||!ElsevierPage(e.Request.Uri))return;
                    var headers=e.Response.Headers;
                    if(headers.Contains("Retry-After"))ElsEvent(key,new{kind="limit",seconds=headers.GetHeader("Retry-After")});
                };
                c.NavigationCompleted+=(s,e)=>{
                    if(f!=elsForm)return;
                    if(e.HttpStatusCode==429){ElsEvent(key,new{kind="limit"});return;}
                    elsReady=ElsevierPage(c.Source)&&(e.IsSuccess||e.HttpStatusCode==403);
                    if(!elsReady)ElsEvent(key,new{kind="error"});
                };
                c.Navigate(target);ElsEvent(key,new{kind="opened"});return;
            }
            if(key!=elsTicket||elsForm==null)return;
            if(op=="stop"){CloseEls();return;}
            if(op=="show"){
                if(!elsForm.Visible)elsForm.Show();
                return;
            }
            if(op!="poll")return;
            var web=elsView.CoreWebView2;
            if(!elsReady||!ElsevierPage(web.Source)){ElsEvent(key,new{kind="waiting"});return;}
            var argsJSON=json.Serialize(json.DeserializeObject(body));
            string result=await web.ExecuteScriptAsync(elsStep+"("+argsJSON+")");
            if(key!=elsTicket)return;
            if(!elsReady||result=="null"){ElsEvent(key,new{kind="waiting"});return;}
            var message=json.Deserialize<string>(result);
            if(home.CoreWebView2.Source==Local)
                await home.CoreWebView2.ExecuteScriptAsync("window.elsevierEvent("+json.Serialize(key)+","+json.Serialize(message)+")");
        }catch{if(key==elsTicket)CloseEls();ElsEvent(key,new{kind="error"});}
    }
}
