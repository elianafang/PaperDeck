using System;
using System.Linq;
using System.IO;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Reflection;

class Test {
    static void Require(bool b){if(!b)throw new Exception("assertion failed");}
    static void Reject(Action test){
        try{test();}catch(Exception){return;}throw new Exception("must reject invalid release");
    }
    static void Main(string[] args){
        string baseline=args[0],next=args[1],meta=File.ReadAllText(args[2]),folder=args[3];
        var rel=new Release(meta);
        var newBytes=File.ReadAllBytes(next);
        rel.Verify(newBytes);
        Require(rel.Build==29&&rel.Version=="1.2.27");
        var bad=newBytes.ToArray();bad[200]^=1;
        Reject(()=>rel.Verify(bad));
        Reject(()=>new Release("X"+meta.Substring(1)));
        Reject(()=>new Release(File.ReadAllText(Path.Combine(Path.GetDirectoryName(args[2]),"android.txt"))));
        var target=Path.Combine(folder,"installed");var stage=Path.Combine(folder,"stage");
        Directory.CreateDirectory(stage);
        ZipFile.ExtractToDirectory(baseline,target);
        var exe=Path.Combine(target,"PaperDeck.exe");
        var old=File.ReadAllBytes(exe);
        var userData=Path.Combine(target,"unrelated.txt");File.WriteAllText(userData,"fixture");
        Require(AssemblyName.GetAssemblyName(exe).Version.ToString()=="1.0.0.0");
        if(Publisher.Build>=rel.Build){
             Reject(()=>rel.Apply(newBytes,target,stage));
             Require(old.SequenceEqual(File.ReadAllBytes(exe)));
             Console.WriteLine("Windows update: replay and downgrade blocked");return;
        }
        // Force a failure partway through a file swap.
        Directory.CreateDirectory(Path.Combine(stage,"old","Microsoft.Web.WebView2.WinForms.dll"));
        Reject(()=>rel.Apply(newBytes,target,stage));
        Require(old.SequenceEqual(File.ReadAllBytes(exe)));
        var stage2=Path.Combine(folder,"stage2");Directory.CreateDirectory(stage2);
        rel.Apply(newBytes,target,stage2);
        Require(AssemblyName.GetAssemblyName(exe).Version.ToString()=="1.2.27.29");
        Require(File.ReadAllText(userData)=="fixture");
        using(var zip=ZipFile.OpenRead(next)){
            foreach(var entry in zip.Entries){
                using(var stream=entry.Open())using(var ms=new MemoryStream()){
                    stream.CopyTo(ms);
                    Require(File.ReadAllBytes(Path.Combine(target,entry.FullName)).SequenceEqual(ms.ToArray()));
                }
            }
        }
        Console.WriteLine("Windows update: signature, tamper, platform mismatch, rollback and 1.0.0 -> 1.2.27 passed");
    }
}
