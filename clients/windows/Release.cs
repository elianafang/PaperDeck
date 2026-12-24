using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using System.Security.Cryptography;
using System.Collections.Generic;
using System.Text.RegularExpressions;

internal sealed class Release {
    internal readonly int Build,Length;
    internal readonly string Version,Hash;
    internal Release(string envelope){
        var lines=envelope.Trim().Replace("\r","").Split('\n');
        if(lines.Length!=2)throw new InvalidDataException();
        var payload=Convert.FromBase64String(lines[0]);
        using(var rsa=RSA.Create()){
            rsa.ImportParameters(new RSAParameters{Modulus=Convert.FromBase64String(Publisher.Modulus),Exponent=new byte[]{1,0,1}});
            if(!rsa.VerifyData(payload,Convert.FromBase64String(lines[1]),HashAlgorithmName.SHA256,RSASignaturePadding.Pkcs1))
                throw new CryptographicException();
        }
        var parts=Encoding.ASCII.GetString(payload).Split('|');
        if(parts.Length!=6||parts[0]!="PaperDeck"||parts[1]!="windows"||
           !Regex.IsMatch(parts[3],@"\A[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}\z")||
           !Regex.IsMatch(parts[4],@"\A[a-f0-9]{64}\z"))throw new InvalidDataException();
        Build=int.Parse(parts[2]);Version=parts[3];Hash=parts[4];Length=int.Parse(parts[5]);
        if(Build<1||Length<=0||Length>33554432)throw new InvalidDataException();
    }
    internal void Verify(byte[] zip){
        using(var sha=SHA256.Create()){
            if(zip.Length!=Length||Hash!=BitConverter.ToString(sha.ComputeHash(zip)).Replace("-","").ToLowerInvariant())
                throw new CryptographicException();
        }
    }
    static readonly string[] Entries={
        "PaperDeck.exe","PaperDeck.Update.exe","Microsoft.Web.WebView2.Core.dll","Microsoft.Web.WebView2.WinForms.dll",
        "WebView2Loader.dll","LICENSE.txt","NOTICE.txt","assets/reader.js","assets/probe.js","assets/fill.js","assets/update-public.pem",
        "assets/ui/automation.js","assets/ui/automation.css","assets/ui/index.html","assets/ui/deck.css",
        "assets/ui/deck.js","assets/ui/model.js","assets/ui/icon.png","assets/ui/touch.png"
    };
    static void EnsureNormal(string p){
        if((File.GetAttributes(p)&FileAttributes.ReparsePoint)!=0)throw new IOException("Unexpected link");
    }
    internal void Extract(byte[] zip,string root){
        Verify(zip);
        var remaining=new HashSet<string>(Entries,StringComparer.Ordinal);
        long total=0;
        Directory.CreateDirectory(root);EnsureNormal(root);
        foreach(string folder in new[]{"assets","assets/ui"}){var dest=Path.Combine(root,folder);Directory.CreateDirectory(dest);EnsureNormal(dest);}
        using(var archive=new ZipArchive(new MemoryStream(zip),ZipArchiveMode.Read)){
            foreach(var e in archive.Entries){
                if(!remaining.Remove(e.FullName)||e.Length<1||(total+=e.Length)>67108864)throw new InvalidDataException();
                using(var output=new FileStream(Path.Combine(root,e.FullName),FileMode.CreateNew))
                using(var input=e.Open())input.CopyTo(output);
            }
        }
        if(remaining.Count!=0)throw new InvalidDataException();
    }
    internal void Apply(byte[] zip,string target,string staging){
        if(Build<=Publisher.Build)throw new InvalidOperationException();
        EnsureNormal(target);EnsureNormal(staging);
        var next=Path.Combine(staging,"next");
        var old=Path.Combine(staging,"old");
        Extract(zip,next);
        foreach(var name in new[]{"","assets","assets/ui"}){
            var dest=Path.Combine(target,name);EnsureNormal(dest);
            var backup=Path.Combine(old,name);Directory.CreateDirectory(backup);EnsureNormal(backup);
        }
        // Leave unrelated files in the user's portable folder alone.
        var changed=new Stack<string>();
        try{
            foreach(string name in Entries){
                var dest=Path.Combine(target,name);
                if(File.Exists(dest)){EnsureNormal(dest);File.Move(dest,Path.Combine(old,name));}
                changed.Push(name);
                File.Move(Path.Combine(next,name),dest);
            }
        }catch{
            while(changed.Count>0){
                string name=changed.Pop();
                var dest=Path.Combine(target,name);
                if(File.Exists(dest))File.Delete(dest);
                var backup=Path.Combine(old,name);
                if(File.Exists(backup))File.Move(backup,dest);
            }
            throw;
        }
    }
}
