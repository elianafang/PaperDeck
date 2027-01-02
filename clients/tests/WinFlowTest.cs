// Command/Sync from the production client, running against simulated WebView2 events.
// Uses a throwaway fake credential store. This is not a DPAPI or Windows GUI test.
using System;
using System.Linq;
using System.IO;
using System.Collections.Generic;
using System.Text.Json;
using System.Threading.Tasks;
using System.Security.Cryptography;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Web.WebView2.Core;
namespace System.Windows.Forms { enum DockStyle { Fill } }
namespace Microsoft.Web.WebView2.Core {
    class CoreWebView2WebMessageReceivedEventArgs { public string Source,Message; public string TryGetWebMessageAsString()=>Message; }
    enum CoreWebView2WebErrorStatus { OperationCanceled }
    class Options { public string ProfileName; }
    class MockEnvironment { public Options CreateCoreWebView2ControllerOptions()=>new Options(); }
    class Arg {
        public string Uri; public bool Cancel; public int HttpStatusCode=200,StatusCode=200;
        public bool IsSuccess=true; public CoreWebView2WebErrorStatus WebErrorStatus;
        public Arg Response=>this;public Arg Request=>this;public Arg Headers=>this;
        public bool Contains(string name)=>true;
        public string GetHeader(string name)=>"420";
    }
}
namespace Microsoft.Web.WebView2.WinForms {
    class WebView2 {
        public static string scenario;
        public static int submits, profiles;
        public static string last;
        public bool TabStop;
        public System.Drawing.Size MinimumSize;
        public System.Windows.Forms.DockStyle Dock;
        public void SendToBack(){}
        public void BringToFront(){}
        public void Dispose(){}
        public Task EnsureCoreWebView2Async(object e)=>Task.CompletedTask;
        public Task EnsureCoreWebView2Async(object e,Options o){
            if(o.ProfileName!="pd_fixture")throw new Exception("missing login profile");
            return Task.CompletedTask;
        }
        public WebView2 CoreWebView2=>this;
        public event EventHandler<Arg> NavigationStarting,NavigationCompleted,WebResourceResponseReceived;
        public string Source="https://paperdeck.local/index.html";
        public void Navigate(string url){
            if(MinimumSize.Width<1024||MinimumSize.Height<720)throw new Exception("small dashboard viewport");
            var a=new Arg{Uri=url};
            NavigationStarting?.Invoke(this,a);
            Source=url;
            if(url=="https://my-profile.springernature.com/" && ++profiles>1)throw new Exception("repeated profile");
            if(scenario=="503" || (scenario=="fallback" && url=="https://link.springernature.com/home/" && !success) ||
               (scenario=="post503" && success)){a.HttpStatusCode=503;a.IsSuccess=false;}
            NavigationCompleted?.Invoke(this,a);
            if(scenario=="429")WebResourceResponseReceived?.Invoke(this,new Arg{Uri=url,StatusCode=429});
        }
        bool success;
        public Task<string> ExecuteScriptAsync(string code){
            string val="";
            if(code.StartsWith("window.portableEvent")){last=code;return Task.FromResult("");}
            if(code.Contains("const pack = rows")){
                if(Source=="https://cmt3.research.microsoft.com/")val="{\"sites\":[\"Test2026\",\"Demo2027\"]}";
                else if(Source.StartsWith("https://cmt3."))val=JsonSerializer.Serialize(new{site=Source.Split('/')[3],rows=new[]{new{source="CMT",number="11",title=Source.Split('/')[3]}}});
                else val="{\"rows\":[]}";
            }
            else if(code.Contains("return 'sent'")){
                if(!code.Contains("fixture-only"))throw new Exception("Missing simulated input");
                submits++;success=true;
                Navigate(Source.Contains("taylorfrancis")?"https://rp.tandfonline.com/dashboard/":
                    Source.Contains("frontiersin")?"https://www.frontiersin.org/my-frontiers/overview":
                    Source.Contains("wiley")?"https://authors.wiley.com/dashboard":Source.Contains("springernature")?"https://link.springernature.com/home/":Source.Contains("cmt3.")?"https://cmt3.research.microsoft.com/":Source.Contains("ieee")?"https://publishingportal.ieee.org/app/dashboard":"https://openreview.net/");
                return Task.FromResult("\"sent\"");
            }else if(scenario=="blocked")val="verify";
            else if(scenario=="denied")val="denied";
            else if(scenario=="attack"){Source="https://example.invalid/login";val="credentials";}
            else if(scenario=="session"||success)val="read";
            else if(Source=="https://openreview.net/")val="login";
            else if(Source=="https://link.springernature.com/home/"||Source=="https://my-profile.springernature.com/"){
                Navigate("https://idp.springernature.com/auth/personal/springernature");val="wait";
            }else if(Source=="https://cmt3.research.microsoft.com/"){
                Navigate("https://cmt3.research.microsoft.com/User/Login");val="wait";
            }else if(Source.StartsWith("https://publishingportal.ieee.org/")){
                Navigate("https://services10.ieee.org/idp/SSO.saml2");val="wait";
            }else if(Source=="https://rp.tandfonline.com/dashboard/"){
                Navigate("https://accounts.taylorfrancis.com/identity/#/login");val="wait";
            }else if(Source=="https://www.frontiersin.org/my-frontiers/overview"){
                Navigate("https://www.frontiersin.org/people/login");val="wait";
            }else if(Source=="https://authors.wiley.com/dashboard"){
                Navigate("https://wiley.scienceconnect.io/login");val="wait";
            }else val="credentials";
            return Task.FromResult(JsonSerializer.Serialize(val));
        }
    }
}
class SimJson {
    public string Serialize(object o)=>JsonSerializer.Serialize(o);
    public T Deserialize<T>(string s)=>JsonSerializer.Deserialize<T>(s);
}
sealed partial class PaperDeck {
    const string Local="https://paperdeck.local/index.html";
    readonly WebView2 home=new WebView2();
    readonly MockEnvironment env=new MockEnvironment();
    const int Dpi=144;
    string popup,location;
    bool focused;
    bool FocusPortal(string profile){focused=true;return popup==profile;}
    void Portal(string target,string profile=null){location=target;popup=profile;}
    void Open(string name,string origin=Local){
        Command(null,new CoreWebView2WebMessageReceivedEventArgs{Source=origin,Message=json.Serialize(new{cmd="openProfile",name})});
    }
    List<WebView2> Controls=new List<WebView2>();
    SimJson json=new SimJson();
    bool IsDisposed=false;
    string assets;
    void Configure(WebView2 v){}
    Task Update(bool b)=>Task.CompletedTask;
    static async Task Main(string[] args){
        const string connect="https://paperdeck.local/connect/";
        if(Sites.Contains("Elsevier") || Target(connect+"elsevier/00000000-0000-4000-8000-000000000001")!=null ||
           Target(connect+"elsevier-cn")!="https://webapps.elsevier.cn/st-wechat/manuscript-query" ||
           Target(connect+"elsevier-cn/aB-12_")!="https://webapps.elsevier.cn/st-wechat/manuscript-status?id=aB-12_" ||
           Target(connect+"elsevier-em/demo")!="https://www.editorialmanager.com/demo/" ||
           Target(connect+"elsevier-em/demo?token=private")!=null || Target(connect+"elsevier-cn/id/other")!=null ||
           Allowed(new Uri("https://webapps.elsevier.cn/unrelated"),"webapps.elsevier.cn") ||
           Allowed(new Uri("https://id.elsevier.com.example.com/"),"www.editorialmanager.com") ||
           !Allowed(new Uri("https://id.elsevier.com/"),"www.editorialmanager.com"))
            throw new Exception("Elsevier portal routes");
        Console.WriteLine("PASS Elsevier CN and Editorial Manager native routing and isolation");
        var app=new PaperDeck{assets=args[0]};
        Directory.CreateDirectory(DataRoot);
        foreach(var site in Sites){
            app.Open(site);
            if(app.popup!=site||String.IsNullOrEmpty(app.location)||!Allowed(new Uri(app.location),new Uri(app.location).Host))
                throw new Exception(site+" interactive route");
            app.popup=null;
        }
        string secondary="IEEE~"+new string('b',32);
        app.Open(secondary);
        if(app.popup!=null||!WebView2.last.Contains("missing"))throw new Exception("unsaved profile");
        StoreSecret(secondary,"{}");
        app.syncing=true;app.Open(secondary);app.syncing=false;
        if(app.popup!=null||!WebView2.last.Contains("busy"))throw new Exception("busy response");
        app.Open(secondary,"https://example.invalid/");
        app.Open("IEEE~../");app.Open("https://example.invalid/");
        if(app.popup!=null)throw new Exception("unexpected portal");
        app.Open(secondary);
        if(app.popup!=secondary||app.location!=Target(connect+"ieee"))throw new Exception("wrong profile");
        app.Open(secondary);
        if(!app.focused||!WebView2.last.Contains("opened"))throw new Exception("did not restore popup");
        app.Open("IEEE");
        if(app.popup!=secondary||!WebView2.last.Contains("busy"))throw new Exception("switched profile");
        app.popup=null;File.Delete(FileFor(secondary));
        Console.WriteLine("PASS manual login routes, origin, account isolation and existing popup");
        string owner=CheckEditor("setup","","fixture-pass");
        if(owner==null||CheckEditor("setup","","other")!=null||CheckEditor("unlock","bad","")!=null||
           CheckEditor("change","fixture-pass","replacement")!=owner||
           CheckEditor("unlock","fixture-pass","")!=null||CheckEditor("unlock","replacement","")!=owner)
            throw new Exception("App password check");
        const string ticket="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        var req=new Dictionary<string,string>{{"ticket",ticket},{"mode","unlock"},{"pin","replacement"},{"next",""}};
        StoreSecret("IEEE",app.json.Serialize(new {username="demo",password="fixture-only"}));
        await app.Authorize("IEEE",req);
        if(!WebView2.last.Contains("legacy")||WebView2.last.Contains("fixture-only"))throw new Exception("legacy exposure");
        app.LockEditor();
        StoreSecret("IEEE",app.json.Serialize(new {username="demo",password="fixture-only",editor=owner}));
        await app.Authorize("IEEE",req);
        if(!WebView2.last.Contains("fixture-only"))throw new Exception("editor read");
        try{app.Consume("OpenReview",ticket);throw new Exception("wrong site");}catch(UnauthorizedAccessException){}
        if(app.Consume("IEEE",ticket)!=owner)throw new Exception("missing editor grant");
        try{app.Consume("IEEE",ticket);throw new Exception("duplicate grant");}catch(UnauthorizedAccessException){}
        Console.WriteLine("PASS setup, denial, PIN change, legacy, single-use scoped edit, refresh after lock");
        StoreSecret("OpenReview",app.json.Serialize(new {username="demo",password="fixture-only"}));
        StoreSecret("Springer Nature",app.json.Serialize(new {username="demo",password="fixture-only"}));
        foreach(string name in new[]{"Taylor & Francis","Wiley"}){
            var route=name=="Wiley"?"wiley":"taylor";
            var home=Target("https://paperdeck.local/connect/"+route);
            var expected=name=="Wiley"?"https://authors.wiley.com/dashboard":"https://rp.tandfonline.com/dashboard/";
            var host=new Uri(expected).Host;
            var orcid=new Uri("https://orcid.org/signin");
            var broker=new Uri(name=="Wiley"?"https://scienceconnect.io/proxy/api/oauth/2/orcid/callback":"https://api.taylorfrancis.com/v2/auth/user/auth/orcid");
            if(!InteractiveOrcid(orcid,host)||!InteractiveOrcid(broker,host)||Allowed(orcid,host)||
               InteractiveOrcid(new Uri("https://orcid.org.example.invalid/signin"),host)||
               InteractiveOrcid(orcid,"link.springernature.com")||PasswordPage(name,orcid)||PasswordPage(name,broker))
                throw new Exception("ORCID isolation");
            if(name!="Wiley" && (!Allowed(new Uri("https://new-api.taylorfrancis.com/user-auth/authorize"),host)
                || !Allowed(new Uri("https://api.taylorfrancis.com/v2/auth/user/auth/authorize"),host)
                || Allowed(new Uri("https://api.taylorfrancis.com/unrelated"),host)))throw new Exception("SSO route");
            var login=name=="Wiley"?"https://wiley.scienceconnect.io/login":"https://accounts.taylorfrancis.com/identity/#/login";
            if(home!=expected||!Allowed(new Uri(home),host)||!Allowed(new Uri(login),host)
              ||Allowed(new Uri("https://"+host+".example.invalid/dashboard"),host)||Allowed(new Uri("https://openreview.net/login"),host)
              ||!PasswordPage(name,new Uri(login))||PasswordPage(name,new Uri(home))||IsListHost(host,new Uri(login).Host)||!Sites.Contains(name))
                throw new Exception(name+" portal isolation");
            StoreSecret(name,app.json.Serialize(new {username="demo",password="fixture-only",session="fixture"}));
            Console.WriteLine("PASS "+name+" dashboard and isolated login host");
        }
        const string fr="www.frontiersin.org";
        if(Target("https://paperdeck.local/connect/frontiers")!="https://"+fr+"/my-frontiers/overview" ||
           !Sites.Contains("Frontiers") || !IsAccountPublisher("Frontiers") ||
           !PasswordPage("Frontiers",new Uri("https://"+fr+"/people/login")) ||
           PasswordPage("Frontiers",new Uri("https://"+fr+"/my-frontiers/overview")) ||
           PasswordPage("Frontiers",new Uri("https://"+fr+".example.invalid/people/login")) ||
           Allowed(new Uri("https://orcid.org/signin"),fr) || !InteractiveOrcid(new Uri("https://orcid.org/signin"),fr))
            throw new Exception("Frontiers routes");
        StoreSecret("Frontiers",app.json.Serialize(new {username="demo",password="fixture-only",session="fixture"}));
        StoreSecret("CMT",app.json.Serialize(new {username="demo",password="fixture-only",session="fixture"}));
        if(PasswordPage("CMT",new Uri("https://cmt3.research.microsoft.com.evil.invalid/User/Login")) ||
           PasswordPage("CMT",new Uri("https://cmt3.research.microsoft.com/User/Login#alt")) ||
           Allowed(new Uri("https://cmt3.research.microsoft.com.evil.invalid/"),"cmt3.research.microsoft.com"))throw new Exception("CMT isolation");
        if(Target(connect+"scholarone/bmjopen")!="https://mc.manuscriptcentral.com/bmjopen" ||
           Target(connect+"scholarone/../ieee")!=null || Target(connect+"scholarone/bmj?code=x")!=null ||
           Sites.Contains("ScholarOne") || PasswordPage("ScholarOne",new Uri("https://mc.manuscriptcentral.com/heart")))
            throw new Exception("ScholarOne route/interactive login");
        const string bmj="whereismypaper.bmj.com";
        if(Sites.Contains("BMJ") || Target("https://paperdeck.local/connect/bmj")!="https://"+bmj+"/" ||
           PasswordPage("BMJ",new Uri("https://"+bmj+"/login")) ||
           !InteractiveOrcid(new Uri("https://orcid.org/signin"),bmj) || Allowed(new Uri("https://orcid.org/signin"),bmj))
           throw new Exception("BMJ must be session-only");
        foreach(string name in new[]{"OpenReview","IEEE","Springer Nature","Taylor & Francis","Wiley","CMT","Frontiers","BMJ","ScholarOne"}){
            var modes=new[]{"fresh","session","blocked","denied","429","attack"};
            if(name=="BMJ"||name=="ScholarOne")modes=new[]{"session","blocked","429","attack"};
            if(name=="Springer Nature")modes=modes.Concat(new[]{"503","fallback","post503","fresh"}).ToArray();
            foreach(string mode in modes){
                WebView2.profiles=0;
                WebView2.scenario=mode;WebView2.submits=0;WebView2.last="";
                await app.Sync(name,name=="ScholarOne"?"heart":"");
                string expect=(mode=="503"||mode=="post503")?"unavailable":mode=="429"?"limit":mode=="blocked"?"verify":mode=="denied"?"denied":mode=="attack"?"manual":"ok";
                if(!WebView2.last.Contains("\"reason\":\""+expect+"\"")||
                    (mode=="429"&&!WebView2.last.Contains("420000"))||WebView2.submits!=(mode=="fresh"||mode=="fallback"||mode=="post503"?1:0)||
                    WebView2.profiles!=(mode=="fallback"||mode=="503"?1:0))
                     throw new Exception(name+" "+mode+" "+WebView2.last);
                if(name=="CMT"&&expect=="ok"&&(!WebView2.last.Contains("Test2026")||!WebView2.last.Contains("Demo2027")))throw new Exception("Missing CMT papers");
                Console.WriteLine("Simulated WebView2 events PASS "+name+" "+mode);
            }
        }
    }
}
