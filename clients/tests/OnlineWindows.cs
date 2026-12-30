// Compile alongside the production Updates.cs, Release.cs and UpdateHelper.cs.
// Fake only the desktop window and OS process launches. HTTP, verification, ZIP and file I/O are real.
using System;
using System.IO;
using System.Diagnostics;
using System.Threading.Tasks;
using System.Reflection;
using System.Text.Json;
namespace System.Windows.Forms {
    static class MessageBox { public static void Show(string message,string title){throw new Exception(message);} }
}
class Process:IDisposable{
    public int Id=>12345;
    public void Dispose(){}
    public static Process GetCurrentProcess()=>new Process();
    public static Process GetProcessById(int id)=>new Process();
    public bool WaitForExit(int ms)=>true;
    public static void Start(ProcessStartInfo info){
        if(!File.Exists(info.FileName))throw new FileNotFoundException();
        if(info.FileName.EndsWith("PaperDeck.Update.exe")){
            if(!File.Exists(Path.Combine(info.WorkingDirectory,"release.zip")))throw new InvalidOperationException();
            Console.WriteLine("Verified live archive and requested update helper");
        }else{
            var version=AssemblyName.GetAssemblyName(info.FileName).Version;
            if(version!=Version.Parse("1.2.29.31"))throw new Exception("Wrong installed assembly: "+version);
            Console.WriteLine("Installed Windows files v"+version+" and requested restart");
            File.WriteAllText(Path.Combine(info.WorkingDirectory,"restart-args"),info.Arguments);
        }
    }
}
sealed partial class PaperDeck {
    sealed class Window {
        public Window CoreWebView2=>this;
        public Task<string> ExecuteScriptAsync(string js)=>Task.FromResult("false");
    }
    readonly Window home=new Window();
    bool syncing=false,updating=false,IsDisposed=false;
    object popup=null;
    bool closed;
    string result="";
    void Close(){closed=true;}
    Task Emit(object o){
        result=o.ToString();
        Console.WriteLine("Live feed, current build "+Publisher.Build+" -> "+result);
        return Task.CompletedTask;
    }
    static async Task Main(string[] args){
        var app=new PaperDeck();
        if(args.Length>0)await Cleanup(args);
        await app.Update(false);
        if(Publisher.Build==30){
            if(!app.result.Contains("1.2.29"))throw new Exception("No upgrade found");
            await app.Update(true);
            if(!app.closed)throw new Exception("No verified archive staged");
        }else if(!app.result.Contains("已是最新版"))throw new Exception("Client did not report latest");
    }
}
