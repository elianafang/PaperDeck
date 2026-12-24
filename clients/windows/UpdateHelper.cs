using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;
class UpdateHelper {
    static void Main(string[] args){
        var dir=new DirectoryInfo(AppDomain.CurrentDomain.BaseDirectory);
        Guid nonce;int pid;
        if(args.Length!=1||!int.TryParse(args[0],out pid)||!dir.Name.StartsWith(".paperdeck-")||
           !Guid.TryParseExact(dir.Name.Substring(".paperdeck-".Length),"N",out nonce))return;
        var root=dir.Parent.FullName;
        var app=Path.Combine(root,"PaperDeck.exe");
        try{
            using(var running=Process.GetProcessById(pid)){
                if(!running.WaitForExit(45000))return;
            }
        }catch(ArgumentException){}
        try{
            var manifest=new Release(File.ReadAllText(Path.Combine(dir.FullName,"release.txt")));
            manifest.Apply(File.ReadAllBytes(Path.Combine(dir.FullName,"release.zip")),root,dir.FullName);
        }catch{
            MessageBox.Show("安装未完成，请检查文件夹写入权限或从官网重新下载。","PaperDeck");return;
        }
        Process.Start(new ProcessStartInfo(app,"--updated "+nonce.ToString("N")){UseShellExecute=false,WorkingDirectory=root});
    }
}
