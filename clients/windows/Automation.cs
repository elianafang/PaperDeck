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
    static readonly string[] Sites={"OpenReview","IEEE","Springer Nature","Taylor & Francis","Wiley","CMT","Frontiers"};
    static readonly string DataRoot=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"PaperDeck");
    bool syncing,updating;
    static string FileFor(string name)=>Path.Combine(DataRoot,name+".protected");
    static bool Extra(string key)=>key!=null && System.Text.RegularExpressions.Regex.IsMatch(key,@"\A(OpenReview|IEEE|Springer Nature|Taylor & Francis|Wiley|CMT|Frontiers)~[0-9a-f]{32}\z");
    static string Provider(string key)=>key.Split('~')[0];
    static IEnumerable<string> Logins(){
        return Sites.Concat(Directory.Exists(DataRoot)?Directory.GetFiles(DataRoot,"*.protected")
            .Select(path=>Path.GetFileNameWithoutExtension(path)).Where(Extra):Enumerable.Empty<string>());
    }
    static bool IsAccountPublisher(string key)=>key!=null && (Provider(key)=="CMT" || Provider(key)=="Taylor & Francis" || Provider(key)=="Wiley" || Provider(key)=="Frontiers");
    // Bind the publisher's cookies to the saved identity, not the anonymous browser
    // or another login. A password-only edit keeps the existing session.
    string PublisherSession(string key,string user){
        if(File.Exists(FileFor(key))){
            var prior=json.Deserialize<Dictionary<string,string>>(ReadSecret(key));
            string token;
            if(prior.TryGetValue("session",out token) && !String.IsNullOrEmpty(token) &&
               String.Equals(prior["username"].Trim(),user.Trim(),StringComparison.OrdinalIgnoreCase))return token;
        }
        return Guid.NewGuid().ToString("N");
    }
    async Task InitProfile(WebView2 view,string key){
        string token=null;
        if(IsAccountPublisher(key) && File.Exists(FileFor(key))){
            var record=json.Deserialize<Dictionary<string,string>>(ReadSecret(key));
            if(!record.TryGetValue("session",out token) || String.IsNullOrEmpty(token))throw new InvalidDataException();
        } else if(Extra(key))token=key.Split('~')[1];
        if(token==null){await view.EnsureCoreWebView2Async(env);return;}
        var options=env.CreateCoreWebView2ControllerOptions();
        options.ProfileName="pd_"+token;
        await view.EnsureCoreWebView2Async(env,options);
    }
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
    // The dashboard can refresh without an edit grant. Only a verified editor
    // may read, overwrite or remove a stored account, once and for one source.
    const string Gate="Editor.v1";
    string editorID,editorSite;
    DateTime editorUntil,nextTry;
    int failed;
    bool checking;
    static string Derive(string pin,byte[] salt){
        using(var kdf=new Rfc2898DeriveBytes(pin,salt,600000,HashAlgorithmName.SHA256))
            return Convert.ToBase64String(kdf.GetBytes(32));
    }
    static bool Matches(string a,string b){
        if(a.Length!=b.Length)return false;
        int diff=0;
        for(int i=0;i<a.Length;i++)diff|=a[i]^b[i];
        return diff==0;
    }
    static string CheckEditor(string mode,string pin,string next){
        bool setup=mode=="setup";
        if(setup==File.Exists(FileFor(Gate)))return null;
        string owner;
        if(!setup){
            string[] gate=ReadSecret(Gate).Split(':');
            if(gate.Length!=3||!Matches(gate[1],Derive(pin,Convert.FromBase64String(gate[0]))))return null;
            owner=gate[2];
        }else owner=Guid.NewGuid().ToString("N");
        if(setup||mode=="change"){
            if(next.Trim().Length<4||next.Length>128)return null;
            byte[] salt=new byte[16];
            using(var random=RandomNumberGenerator.Create())random.GetBytes(salt);
            StoreSecret(Gate,Convert.ToBase64String(salt)+":"+Derive(next,salt)+":"+owner);
        }
        return owner;
    }
    string editorOwner;
    void LockEditor(){editorSite=editorID=editorOwner=null;}
    string Consume(string name,string ticket){
        if(String.IsNullOrEmpty(ticket)||editorID!=ticket||editorSite!=name||
           DateTime.UtcNow>=editorUntil||editorOwner==null)throw new UnauthorizedAccessException();
        string owner=editorOwner;LockEditor();return owner;
    }
    async Task Authorize(string name,Dictionary<string,string> request){
        string ticket=request["ticket"],mode=request["mode"];
        if(ticket.Length!=32||!(mode=="setup"||mode=="change"||mode=="unlock"))return;
        if(checking||DateTime.UtcNow<nextTry){
            await Emit(new{kind="pinError",ticket,name,mode,blocked=true,hasPin=File.Exists(FileFor(Gate))});return;
        }
        LockEditor();checking=true;editorID=ticket;
        try{
            var owner=await Task.Run(()=>CheckEditor(mode,request["pin"],request["next"]));
            if(owner==null)throw new UnauthorizedAccessException();
            failed=0;
            if(mode=="change"||ticket!=editorID||IsDisposed||home.CoreWebView2.Source!=Local){
                LockEditor();await Emit(new{kind="pinChanged",ticket,name,hasPin=true});return;
            }
            string username=null,password=null;
            bool legacy=false;
            if(File.Exists(FileFor(name))){
                var entry=json.Deserialize<Dictionary<string,string>>(ReadSecret(name));
                string marker;
                legacy=!entry.TryGetValue("editor",out marker)||marker!=owner;
                if(!legacy){username=entry["username"];password=entry["password"];}
            }
            editorSite=name;editorOwner=owner;editorUntil=DateTime.UtcNow.AddMinutes(5);
            await Emit(new{kind="editor",ticket,name,hasPin=true,username,password,legacy});
        }catch{
            LockEditor();
            if(++failed>=5)nextTry=DateTime.UtcNow.AddSeconds(30);
            await Emit(new{kind="pinError",ticket,name,mode,blocked=failed>=5,hasPin=File.Exists(FileFor(Gate))});
        }finally{checking=false;}
    }
    partial void ElsevierCommand(Dictionary<string,string> req);
    partial void DesktopCommand(Dictionary<string,string> req);
    static string AccountTarget(string site){
        return Target("https://paperdeck.local/connect/"+(site=="Springer Nature"?"springer":site=="Taylor & Francis"?"taylor":site.ToLowerInvariant()));
    }
    async void Command(object sender,CoreWebView2WebMessageReceivedEventArgs e){
        if(e.Source!=Local||home.CoreWebView2.Source!=Local)return;
        string name=null;
        try{
            var raw=e.TryGetWebMessageAsString();
            if(raw==null||raw.Length>8192)return;
            var req=json.Deserialize<Dictionary<string,string>>(raw);
            var cmd=req["cmd"];
            if(cmd=="elsevier"){ElsevierCommand(req);return;}
            if(cmd=="widget"){DesktopCommand(req);return;}
            if(cmd=="init"){
                LockEditor();await Emit(new{kind="init",hasPin=File.Exists(FileFor(Gate)),accounts=Logins().ToDictionary(n=>n,n=>File.Exists(FileFor(n)))});return;
            }
            if(cmd=="lock"){if(editorID==req["ticket"])LockEditor();return;}
            if(cmd=="check"||cmd=="install"){await Update(cmd=="install");return;}
            if(!req.TryGetValue("name",out name))return;
            if(name=="BMJ"||name=="ScholarOne"){
                // ORCID stays in the interactive browser. No password or profile operations.
                string article;
                if(cmd=="sync"&&req.TryGetValue("article",out article))await Sync(name,article);
                return;
            }
            if(!Sites.Contains(name)&&!Extra(name))return;
            if(cmd=="openProfile"){
                if(Extra(name) && !File.Exists(FileFor(name)))await Emit(new{kind="portal",name,status="missing"});
                else if(popup!=null)await Emit(new{kind="portal",name,status=FocusPortal(name)?"opened":"busy"});
                else if(syncing)await Emit(new{kind="portal",name,status="busy"});
                else Portal(AccountTarget(Provider(name)),name);
                return;
            }
            switch(cmd){
                case "authorize":await Authorize(name,req);break;
                case "verified":File.Delete(Pending(name));break;
                case "save":
                    var owner=Consume(name,req["ticket"]);
                    if(String.IsNullOrWhiteSpace(req["username"]) ||
                       String.IsNullOrEmpty(req["password"]))
                        throw new ArgumentException();
                    foreach(string other in Logins().Where(k=>k!=name && Provider(k)==Provider(name) && File.Exists(FileFor(k)))){
                        var existing=json.Deserialize<Dictionary<string,string>>(ReadSecret(other));
                        if(String.Equals(existing["username"].Trim(),req["username"].Trim(),StringComparison.OrdinalIgnoreCase)){
                            await Emit(new{kind="duplicate",name});return;
                        }
                    }
                    var session=IsAccountPublisher(name)?PublisherSession(name,req["username"]):null;
                    StoreSecret(name,json.Serialize(new {username=req["username"],password=req["password"],editor=owner,session}));
                    File.Delete(Pending(name));await Emit(new{kind="saved",name});break;
                case "forget":
                    Consume(name,req["ticket"]);
                    File.Delete(FileFor(name));File.Delete(Pending(name));
                    await Emit(new{kind="forgotten",name});break;
                case "sync":await Sync(name);break;
            }
        }catch{if(!IsDisposed)await Emit(new{kind="vaultError",name});}
    }
    static bool PasswordPage(string name,Uri u){
        return u.Scheme=="https"&&u.UserInfo==""&&u.IsDefaultPort&&
            (name=="Taylor & Francis"&&u.Host=="accounts.taylorfrancis.com"&&
                (u.AbsolutePath=="/identity/"||u.AbsolutePath=="/identity")&&u.Fragment.Split('?')[0]=="#/login"||
             name=="Frontiers"&&u.Host=="www.frontiersin.org"&&u.AbsolutePath=="/people/login"&&u.Fragment==""||
             name=="Wiley"&&u.Host=="wiley.scienceconnect.io"&&u.AbsolutePath=="/login"&&(u.Fragment==""||u.Fragment=="#")||
             name=="OpenReview"&&u.Host=="openreview.net"&&u.AbsolutePath=="/login"||
             name=="Springer Nature"&&u.Host=="idp.springernature.com"&&
                 new[]{"/auth/personal","/auth/personal/springernature","/auth/personal/springernature/login","/auth/personal/springernature/password"}.Contains(u.AbsolutePath)||
             name=="CMT"&&u.Host=="cmt3.research.microsoft.com"&&u.AbsolutePath=="/User/Login"&&u.Fragment==""||
             name=="IEEE"&&u.Host=="services10.ieee.org"&&u.AbsolutePath=="/idp/SSO.saml2");
    }
    static long Retry(string v){
        long seconds;DateTimeOffset until;
        if(long.TryParse(v,out seconds)&&seconds>0&&seconds<=31536000)return seconds*1000;
        if(DateTimeOffset.TryParse(v,out until))return Math.Max(30000L,(long)(until-DateTimeOffset.UtcNow).TotalMilliseconds);
        return 300000L;
    }
    // Keep the traversal and the collected papers in memory, outside the website.
    // Commit only after each expected Author Console has returned a complete list.
    sealed class CmtBatch {
        public sealed class Page {
            public string[] sites {get;set;}
            public string site {get;set;}
            public object[] rows {get;set;}
        }
        readonly Queue<string> remaining=new Queue<string>();
        readonly List<object> rows=new List<object>();
        string expected;
        public string Accept(Page page){
            if(page.sites!=null){
                if(expected!=null||page.sites.Length==0||page.sites.Length>100)throw new InvalidDataException();
                foreach(string site in page.sites.Distinct(StringComparer.OrdinalIgnoreCase)){
                    if(site==null||!System.Text.RegularExpressions.Regex.IsMatch(site,@"\A[A-Za-z0-9][A-Za-z0-9_.-]{0,99}\z"))throw new InvalidDataException();
                    remaining.Enqueue(site);
                }
            }else{
                if(page.rows==null || (expected!=null && !String.Equals(page.site,expected,StringComparison.OrdinalIgnoreCase)))throw new InvalidDataException();
                rows.AddRange(page.rows);
                if(rows.Count>5000)throw new InvalidDataException();
            }
            if(remaining.Count==0)return null;
            expected=remaining.Dequeue();
            return "https://cmt3.research.microsoft.com/"+expected+"/";
        }
        public object Result(){return new{rows};}
    }
    async Task Sync(string profile,string article=""){
        string name=Provider(profile);
        if(syncing||popup!=null){await Emit(new{kind="result",name=profile,reason="offline"});return;}
        syncing=true;
        bool attempted=false,identified=false;
        long retry=300000;
        string reason="timeout",data=null;
        WebView2 remote=null;
        try{
            var baseUrl=AccountTarget(name);
            if(name=="BMJ"){
                if(article==null || article.Length>80 || article.Length>0 &&
                   !System.Text.RegularExpressions.Regex.IsMatch(article,@"\A(?=.*[0-9])[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+)+\z")){reason="manual";return;}
                baseUrl+="manuscript-details"+(article==""?"":"/"+article);
            }
            if(name=="ScholarOne"){
                baseUrl=Target("https://paperdeck.local/connect/scholarone/"+article);
                if(baseUrl==null){reason="manual";return;}
            }
            var host=new Uri(baseUrl).Host;
            var batch=name=="CMT"?new CmtBatch():null;
            string probe=File.ReadAllText(Path.Combine(assets,"probe.js")).Replace("__PROVIDER__",name);
            string reader=File.ReadAllText(Path.Combine(assets,"reader.js")).Replace("__RUN_ID__",Guid.NewGuid().ToString("N"));
            if(name=="ScholarOne")reader=reader.Replace("__SCHOLAR_SITE__",article).Replace("__SCHOLAR_MODE__","sync");
            // A collapsed widget must not turn the publisher dashboard into
            // a phone-sized page while a background refresh is in progress.
            remote=new WebView2{Dock=DockStyle.Fill,TabStop=false,
                MinimumSize=new System.Drawing.Size(WidgetLayout.Pixels(1024,Dpi),WidgetLayout.Pixels(720,Dpi))};
            Controls.Add(remote);remote.SendToBack();home.BringToFront();
            await InitProfile(remote,profile);Configure(remote);
            var c=remote.CoreWebView2;
            bool loaded=false,limited=false,blocked=false,failed=false,recovered=false,opened=false,unavailable=false;
            int generation=0;
            c.NavigationStarting+=(s,e)=>{
                Uri url;
                if(!Uri.TryCreate(e.Uri,UriKind.Absolute,out url)||!Allowed(url,host)){blocked=true;e.Cancel=true;}
                loaded=false;generation++;
            };
            c.NavigationCompleted+=(s,e)=>{
                if(e.HttpStatusCode==429)limited=true;
                if(name=="Springer Nature" && e.HttpStatusCode==503)unavailable=true;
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
            double submitted=0,identifiedAt=0;
            while(timer.Elapsed.TotalSeconds<95){
                await Task.Delay(900);
                if(IsDisposed||popup!=null){reason="offline";break;}
                if(limited){reason="limit";break;}
                if(blocked){reason="manual";break;}
                if(unavailable){
                    if(!attempted&&!identified&&!recovered&&c.Source==baseUrl){
                        recovered=true;unavailable=false;failed=false;
                        c.Navigate("https://my-profile.springernature.com/");
                        continue;
                    }
                    reason="unavailable";break;
                }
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
                    if(batch!=null && !obj.ContainsKey("error")){
                        var next=batch.Accept(json.Deserialize<CmtBatch.Page>(payload));
                        if(next!=null){loaded=false;c.Navigate(next);continue;}
                        payload=json.Serialize(batch.Result());
                    }
                    if(obj.ContainsKey("rows")){data=payload;reason="ok";}
                    else if(obj.ContainsKey("limited")&&true.Equals(obj["limited"])){
                        reason="limit";retry=Retry(Convert.ToString(obj["retry"]));
                    }else reason=batch==null?"error":"incomplete";
                    break;
                }
                if(new[]{"manual","limit","verify","denied"}.Contains(phase)){reason=phase;break;}
                if(phase=="credentials"||phase=="identify"&&(name=="Springer Nature"||name=="Wiley")){
                    bool identifying=phase=="identify";
                    if(identifying&&identified){
                        if(name=="Wiley"&&timer.Elapsed.TotalSeconds-identifiedAt>12){reason="manual";break;}
                        continue;
                    }
                    if(attempted){
                        if(timer.Elapsed.TotalSeconds-submitted>12){reason="manual";break;}
                        continue;
                    }
                    if(!PasswordPage(name,page)||File.Exists(Pending(profile))||!File.Exists(FileFor(profile))){reason="manual";break;}
                    var login=json.Deserialize<Dictionary<string,string>>(ReadSecret(profile));
                    var fields=json.Serialize(new {username=login["username"],password=identifying?"":login["password"]});
                    var fill=File.ReadAllText(Path.Combine(assets,"fill.js")).Replace("__PROVIDER__",name).Replace("__CREDENTIAL__",fields);
                    if(c.Source!=page.AbsoluteUri||!loaded)continue;
                    if(identifying){identified=true;identifiedAt=timer.Elapsed.TotalSeconds;}
                    else {
                        File.WriteAllText(Pending(profile),"pending");
                        attempted=true;submitted=timer.Elapsed.TotalSeconds;
                    }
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
            if(reason=="ok"||reason=="limit"||(attempted&&reason=="unavailable"))File.Delete(Pending(profile));
            if(attempted&&reason=="timeout")reason="manual";
        }catch(CryptographicException){reason="locked";}
        catch{reason="error";}
        finally{
            if(remote!=null){Controls.Remove(remote);remote.Dispose();}
            syncing=false;
        }
        await Emit(new{kind="result",name=profile,reason,data,retry,login=attempted});
    }
}
