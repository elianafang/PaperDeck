package app.paperdeck.mobile;

import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.util.Base64;
import java.io.*;
import java.net.*;
import java.security.*;
import java.security.spec.X509EncodedKeySpec;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import javax.net.ssl.HttpsURLConnection;

public final class Updates {
    private static final String HOST="https://paperdeck-mac.vercel.app/releases/";
    private final Automation auto;
    private final MainActivity app;
    private boolean busy,waitingPermission;
    Updates(Automation parent){auto=parent;app=parent.activity;}
    static final class Release {
        final int build,length;
        final String version,hash;
        Release(String envelope,String pem)throws Exception{
            String[] lines=envelope.trim().split("\\r?\\n");
            if(lines.length!=2)throw new IOException();
            byte[] signed=Base64.decode(lines[0],Base64.DEFAULT);
            String key=pem.replace("-----BEGIN PUBLIC KEY-----","").replace("-----END PUBLIC KEY-----","").replaceAll("\\s","");
            PublicKey pub=KeyFactory.getInstance("RSA").generatePublic(new X509EncodedKeySpec(Base64.decode(key,0)));
            java.security.Signature signature=java.security.Signature.getInstance("SHA256withRSA");
            signature.initVerify(pub);signature.update(signed);
            if(!signature.verify(Base64.decode(lines[1],0)))throw new SecurityException();
            String[] fields=new String(signed,StandardCharsets.US_ASCII).split("\\|");
            if(fields.length!=6||!fields[0].equals("PaperDeck")||!fields[1].equals("android")||
               !fields[3].matches("[0-9]{1,5}\\.[0-9]{1,5}\\.[0-9]{1,5}")||!fields[4].matches("[a-f0-9]{64}"))throw new SecurityException();
            build=Integer.parseInt(fields[2]);version=fields[3];hash=fields[4];length=Integer.parseInt(fields[5]);
            if(length<1||length>33554432||build<1)throw new SecurityException();
        }
        void verify(byte[] apk)throws Exception{
            if(apk.length!=length)throw new SecurityException();
            StringBuilder hex=new StringBuilder();
            for(byte b:MessageDigest.getInstance("SHA-256").digest(apk))hex.append(String.format(Locale.ROOT,"%02x",b&255));
            if(!hex.toString().equals(hash))throw new SecurityException();
        }
    }
    private byte[] download(String filename,int limit)throws Exception{
        HttpsURLConnection c=(HttpsURLConnection)new URL(HOST+filename).openConnection();
        c.setInstanceFollowRedirects(false);c.setConnectTimeout(12000);c.setReadTimeout(25000);c.setUseCaches(false);
        try{
            if(c.getResponseCode()!=200||c.getContentLength()>limit)throw new IOException();
            try(InputStream in=c.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()){
                int n;byte[] buf=new byte[16384];
                while((n=in.read(buf))!=-1){if(out.size()+n>limit)throw new IOException();out.write(buf,0,n);}
                return out.toByteArray();
            }
        }finally{c.disconnect();}
    }
    void resume(){
        if(waitingPermission){
            waitingPermission=false;
            if(app.getPackageManager().canRequestPackageInstalls())start(true);
            else done("未授权安装，点此重新检查","");
        }
        String message=auto.prefs.getString("install.message","");
        if(!message.isEmpty()){
            auto.prefs.edit().remove("install.message").apply();
            done(message,"");
        }
    }
    private void done(String text,String version){
        app.runOnUiThread(()->{
            busy=false;
            auto.emit(Automation.obj("kind","update","message",text,"version",version));
        });
    }
    void start(boolean install){
        if(busy)return;
        if(install&&(!auto.foreground||auto.job!=null||app.site!=null)){done("请回到列表重试","");return;}
        busy=true;
        new Thread(()->{
            try{
                Release r=new Release(new String(download("android.txt",8192),StandardCharsets.US_ASCII),auto.read("update-public.pem"));
                int current=app.getPackageManager().getPackageInfo(app.getPackageName(),0).versionCode;
                if(r.build<=current){done("已是最新版 · 检查","");return;}
                if(!install){done("",r.version);return;}
                if(!app.getPackageManager().canRequestPackageInstalls()){
                    app.runOnUiThread(()->{
                        busy=false;if(!auto.foreground){done("请回到应用重试","");return;}
                        new AlertDialog.Builder(app).setTitle("允许安装 PaperDeck 更新")
                          .setMessage("Android 需要你为此应用确认安装权限。仅安装已验证发布签名的 PaperDeck 更新。")
                          .setNegativeButton("稍后",(d,w)->done("检查更新",""))
                          .setOnCancelListener(d->done("检查更新",""))
                          .setPositiveButton("前往设置",(d,w)->{
                              try{
                                  waitingPermission=true;
                                  app.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:"+app.getPackageName())));
                              }catch(Exception e){waitingPermission=false;done("无法打开系统设置","");}
                          }).show();
                    });return;
                }
                byte[] apk=download("PaperDeck-"+r.version+"-android.apk",r.length);
                r.verify(apk);
                if(!auto.foreground||auto.job!=null||app.site!=null){done("请返回列表重试","");return;}
                install(r,apk);done("等待系统安装","");
            }catch(SecurityException e){done("更新验签失败 · 重试","");}
             catch(Exception e){done("检查或安装失败 · 重试","");}
        },"PaperDeckUpdate").start();
    }
    private void install(Release r,byte[] apk)throws Exception{
        File check=File.createTempFile("release-",".apk",app.getCacheDir());
        try{
            try(FileOutputStream f=new FileOutputStream(check)){f.write(apk);}
            PackageManager pm=app.getPackageManager();
            PackageInfo next=pm.getPackageArchiveInfo(check.getPath(),PackageManager.GET_SIGNATURES);
            PackageInfo current=pm.getPackageInfo(app.getPackageName(),PackageManager.GET_SIGNATURES);
            if(next==null||!app.getPackageName().equals(next.packageName)||next.versionCode!=r.build||
               !r.version.equals(next.versionName)||next.versionCode<=current.versionCode||
               next.signatures==null||next.signatures.length==0||!java.util.Arrays.equals(next.signatures,current.signatures))throw new SecurityException();
        }finally{check.delete();}
        PackageInstaller manager=app.getPackageManager().getPackageInstaller();
        PackageInstaller.SessionParams p=new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        p.setAppPackageName(app.getPackageName());p.setSize(apk.length);
        if(Build.VERSION.SDK_INT>=31)p.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED);
        int id=manager.createSession(p);
        try(PackageInstaller.Session s=manager.openSession(id)){
            try(OutputStream f=s.openWrite("base.apk",0,apk.length)){f.write(apk);s.fsync(f);}
            Intent callback=new Intent(app,Result.class).setAction("app.paperdeck.mobile.UPDATE_RESULT");
            int flags=0;
            if(Build.VERSION.SDK_INT>=31)flags|=PendingIntent.FLAG_MUTABLE;
            s.commit(PendingIntent.getBroadcast(app,id,callback,flags).getIntentSender());
        }catch(Exception e){manager.abandonSession(id);throw e;}
    }
    public static final class Result extends BroadcastReceiver {
        @Override public void onReceive(Context c,Intent i){
            int result=i.getIntExtra(PackageInstaller.EXTRA_STATUS,PackageInstaller.STATUS_FAILURE);
            if(result==PackageInstaller.STATUS_PENDING_USER_ACTION){
                Intent approval=i.getParcelableExtra(Intent.EXTRA_INTENT);
                try{if(approval!=null){c.startActivity(approval.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));return;}}
                catch(Exception ignored){}
            }
            c.getSharedPreferences("sync",Context.MODE_PRIVATE).edit().putString("install.message",
                result==PackageInstaller.STATUS_SUCCESS?"已完成更新":"安装未完成 · 重试").apply();
        }
    }
}
