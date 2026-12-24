using System;
using System.Net;
using System.IO;
using System.Diagnostics;
using System.Net.Http;
using System.Text;
using System.Threading.Tasks;
using System.Security.Cryptography;

sealed partial class PaperDeck {
    const string Feed="https://paperdeck-mac.vercel.app/releases/";
    static async Task<byte[]> Download(string filename,int limit){
        using(var client=new HttpClient(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false})){
            client.Timeout=TimeSpan.FromSeconds(45);
            client.MaxResponseContentBufferSize=limit;
            using(var response=await client.GetAsync(Feed+filename)){
                if(response.StatusCode!=HttpStatusCode.OK)throw new IOException();
                var bytes=await response.Content.ReadAsByteArrayAsync();
                if(bytes.Length>limit)throw new IOException();
                return bytes;
            }
        }
    }
    async Task Update(bool install){
        if(updating)return;
        updating=true;
        try{
            ServicePointManager.SecurityProtocol|=SecurityProtocolType.Tls12;
            string meta=Encoding.ASCII.GetString(await Download("windows.txt",8192));
            var r=new Release(meta);
            if(r.Build<=Publisher.Build){await Emit(new {kind="update",message="已是最新版 · 检查"});return;}
            if(!install){await Emit(new{kind="update",version=r.Version});return;}
            var zip=await Download("PaperDeck-"+r.Version+"-windows-x64.zip",r.Length);
            r.Verify(zip);
            if(syncing||popup!=null||IsDisposed||await home.CoreWebView2.ExecuteScriptAsync("Boolean(document.querySelector('dialog[open]'))")!="false"){
                await Emit(new{kind="update",message="请回到列表重试"});return;
            }
            var root=AppDomain.CurrentDomain.BaseDirectory;
            var dir=Path.Combine(root,".paperdeck-"+Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var helper=Path.Combine(dir,"PaperDeck.Update.exe");
            File.Copy(Path.Combine(root,"PaperDeck.Update.exe"),helper);
            File.WriteAllBytes(Path.Combine(dir,"release.zip"),zip);
            File.WriteAllText(Path.Combine(dir,"release.txt"),meta);
            Process.Start(new ProcessStartInfo(helper,Process.GetCurrentProcess().Id.ToString()){
                UseShellExecute=false,WorkingDirectory=dir});
            Close();
        }catch(CryptographicException){await Emit(new {kind="update",message="更新验签失败 · 重试"});}
        catch{await Emit(new {kind="update",message="检查或安装失败 · 重试"});}
        finally{updating=false;}
    }
    static async Task Cleanup(string[] args){
        Guid id;
        if(args.Length!=2||args[0]!="--updated"||!Guid.TryParseExact(args[1],"N",out id))return;
        string dir=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,".paperdeck-"+id.ToString("N"));
        await Task.Delay(3000);
        try{
            if(!File.Exists(Path.Combine(dir,"release.txt")))return;
            var r=new Release(File.ReadAllText(Path.Combine(dir,"release.txt")));
            if(r.Build!=Publisher.Build)return;
            r.Verify(File.ReadAllBytes(Path.Combine(dir,"release.zip")));
            if((File.GetAttributes(dir)&FileAttributes.ReparsePoint)==0)Directory.Delete(dir,true);
        }catch{}
    }
}
