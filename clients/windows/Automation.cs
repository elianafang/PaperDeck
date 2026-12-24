using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

sealed partial class PaperDeck {
    static readonly string[] Sites={"OpenReview","IEEE","Elsevier"};
    static readonly string DataRoot=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"PaperDeck");
    bool syncing,updating;
    static string FileFor(string name)=>Path.Combine(DataRoot,name+".protected");
    static string Pending(string name)=>Path.Combine(DataRoot,name+".pending");
    static byte[] Scope(string name)=>Encoding.UTF8.GetBytes("PaperDeck-v1-"+name);
    static string ReadSecret(string name){
        byte[] plain=ProtectedData.Unprotect(File.ReadAllBytes(FileFor(name)),Scope(name),DataProtectionScope.CurrentUser);
        try{return Encoding.UTF8.GetString(plain);}finally{Array.Clear(plain,0,plain.Length);}
    }
    static void StoreSecret(string name,string value){
        Directory.CreateDirectory(DataRoot);
        var file=FileFor(name);
        var tmp=file+"."+Guid.NewGuid().ToString("N");
        byte[] plain=Encoding.UTF8.GetBytes(value);
        try{
            File.WriteAllBytes(tmp,ProtectedData.Protect(plain,Scope(name),DataProtectionScope.CurrentUser));
            if(File.Exists(file))File.Replace(tmp,file,null);
            else File.Move(tmp,file);
        }finally{Array.Clear(plain,0,plain.Length);File.Delete(tmp);}
    }
    async Task Emit(object data){
        if(!IsDisposed && home.CoreWebView2?.Source==Local)
            await home.CoreWebView2.ExecuteScriptAsync("window.portableEvent("+json.Serialize(data)+")");
    }
    async void Command(object sender,CoreWebView2WebMessageReceivedEventArgs e){
        if(e.Source!=Local||home.CoreWebView2.Source!=Local)return;
        string name=null;
        try{
            var raw=e.TryGetWebMessageAsString();
            if(raw==null||raw.Length>8192)return;
            var req=json.Deserialize<Dictionary<string,string>>(raw);
            var cmd=req["cmd"];
            if(cmd=="init"){
                await Emit(new{kind="init",accounts=Sites.ToDictionary(n=>n,n=>File.Exists(FileFor(n)))});return;
            }
            if(cmd=="check"||cmd=="install"){await Update(cmd=="install");return;}
            if(!req.TryGetValue("name",out name)||!Sites.Contains(name))return;
            switch(cmd){
                case "verified":File.Delete(Pending(name));break;
                case "save":
                    if(String.IsNullOrWhiteSpace(req["username"]) ||
                       (name=="Elsevier"?!Guid.TryParseExact(req["username"],"D",out _):String.IsNullOrEmpty(req["password"])))
                        throw new ArgumentException();
                    StoreSecret(name,json.Serialize(new {username=req["username"],password=req["password"]}));
                    File.Delete(Pending(name));await Emit(new{kind="saved",name});break;
                case "forget":
                    File.Delete(FileFor(name));File.Delete(Pending(name));
                    await Emit(new{kind="forgotten",name});break;
                case "sync":await Sync(name);break;
            }
        }catch{if(!IsDisposed)await Emit(new{kind="vaultError",name});}
    }
    static bool PasswordPage(string name,Uri u){
        return u.Scheme=="https"&&u.UserInfo==""&&u.IsDefaultPort&&
            (name=="OpenReview"&&u.Host=="openreview.net"&&u.AbsolutePath=="/login"||
             name=="IEEE"&&u.Host=="services10.ieee.org"&&u.AbsolutePath=="/idp/SSO.saml2");
    }
    static long Retry(string v){
        long seconds;DateTimeOffset until;
        if(long.TryParse(v,out seconds)&&seconds>0&&seconds<=31536000)return seconds*1000;
        if(DateTimeOffset.TryParse(v,out until))return Math.Max(30000L,(long)(until-DateTimeOffset.UtcNow).TotalMilliseconds);
        return 300000L;
    }
    async Task Sync(string name){
        if(syncing||popup!=null){await Emit(new{kind="result",name,reason="offline"});return;}
        syncing=true;
        bool attempted=false;
        long retry=300000;
        string reason="timeout",data=null;
        WebView2 remote=null;
        try{
            var baseUrl=Target("https://paperdeck.local/connect/"+name.ToLowerInvariant()+(name=="Elsevier"?
                "/"+json.Deserialize<Dictionary<string,string>>(ReadSecret(name))["username"]:""));
            var host=new Uri(baseUrl).Host;
            string probe=File.ReadAllText(Path.Combine(assets,"probe.js")).Replace("__PROVIDER__",name);
            string reader=File.ReadAllText(Path.Combine(assets,"reader.js")).Replace("__RUN_ID__",Guid.NewGuid().ToString("N"));
            remote=new WebView2{Dock=DockStyle.Fill,TabStop=false};
            Controls.Add(remote);remote.SendToBack();home.BringToFront();
            await remote.EnsureCoreWebView2Async(env);Configure(remote);
            var c=remote.CoreWebView2;
            bool loaded=false,limited=false,blocked=false,failed=false,recovered=false,opened=false;
            int generation=0;
            c.NavigationStarting+=(s,e)=>{
                Uri url;
                if(!Uri.TryCreate(e.Uri,UriKind.Absolute,out url)||!Allowed(url,host)){blocked=true;e.Cancel=true;}
                loaded=false;generation++;
            };
            c.NavigationCompleted+=(s,e)=>{
                if(e.HttpStatusCode==429)limited=true;
                loaded=e.IsSuccess;
                if(!loaded&&e.WebErrorStatus!=CoreWebView2WebErrorStatus.OperationCanceled)failed=true;
            };
            c.WebResourceResponseReceived+=(s,e)=>{
                Uri url;
                if(e.Response.StatusCode!=429||!Uri.TryCreate(e.Request.Uri,UriKind.Absolute,out url)||!Allowed(url,host))return;
                limited=true;
                if(e.Response.Headers.Contains("Retry-After"))retry=Retry(e.Response.Headers.GetHeader("Retry-After"));
            };
            c.Navigate(baseUrl);
            var timer=System.Diagnostics.Stopwatch.StartNew();
            double submitted=0;
            while(timer.Elapsed.TotalSeconds<95){
                await Task.Delay(900);
                if(IsDisposed||popup!=null){reason="offline";break;}
                if(limited){reason="limit";break;}
                if(blocked){reason="manual";break;}
                if(failed){reason="offline";break;}
                if(!loaded)continue;
                int g=generation;
                var page=new Uri(c.Source);
                if(!Allowed(page,host)){reason="manual";break;}
                string phase=json.Deserialize<string>(await c.ExecuteScriptAsync(probe));
                if(g!=generation||!loaded)continue;
                if(phase=="read"){
                    string payload=json.Deserialize<string>(await c.ExecuteScriptAsync(reader));
                    if(g!=generation||String.IsNullOrEmpty(payload))continue;
                    var obj=json.Deserialize<Dictionary<string,object>>(payload);
                    if(obj.ContainsKey("rows")){data=payload;reason="ok";}
                    else if(obj.ContainsKey("limited")&&true.Equals(obj["limited"])){
                        reason="limit";retry=Retry(Convert.ToString(obj["retry"]));
                    }else reason="error";
                    break;
                }
                if(new[]{"manual","limit","verify","denied"}.Contains(phase)){reason=phase;break;}
                if(phase=="credentials"){
                    if(attempted){
                        if(timer.Elapsed.TotalSeconds-submitted>12){reason="manual";break;}
                        continue;
                    }
                    if(!PasswordPage(name,page)||File.Exists(Pending(name))){reason="manual";break;}
                    var fill=File.ReadAllText(Path.Combine(assets,"fill.js")).Replace("__PROVIDER__",name).Replace("__CREDENTIAL__",ReadSecret(name));
                    if(c.Source!=page.AbsoluteUri||!loaded)continue;
                    File.WriteAllText(Pending(name),"pending");
                    attempted=true;submitted=timer.Elapsed.TotalSeconds;
                    var sent=json.Deserialize<string>(await c.ExecuteScriptAsync(fill));
                    if(g==generation&&sent!="sent"){reason="manual";break;}
                    continue;
                }
                if(name=="OpenReview"&&phase=="login"&&!opened&&!attempted){
                    opened=true;c.Navigate("https://openreview.net/login");
                }else if(!recovered&&(phase=="home"||name=="IEEE"&&attempted&&timer.Elapsed.TotalSeconds-submitted>15)){
                    recovered=true;c.Navigate(baseUrl);
                }
            }
            if(reason=="ok"||reason=="limit")File.Delete(Pending(name));
            if(attempted&&reason=="timeout")reason="manual";
        }catch(CryptographicException){reason="locked";}
        catch{reason="error";}
        finally{
            if(remote!=null){Controls.Remove(remote);remote.Dispose();}
            syncing=false;
        }
        await Emit(new{kind="result",name,reason,data,retry,login=attempted});
    }
}
