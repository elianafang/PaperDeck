package app.paperdeck.mobile;

import android.app.*;
import android.os.*;
import android.view.*;
import android.webkit.*;
import android.widget.*;
import android.net.Uri;
import android.graphics.Color;
import java.io.*;
import java.util.UUID;
import org.json.*;

public final class MainActivity extends Activity {
    static final String BASE="https://paperdeck.local/";
    LinearLayout layout, bar;
    FrameLayout background;
    Automation automation;
    Elsevier elsevier;
    WebView home, site;
    Button read, reload;
    TextView label;
    String start, host;
    int run;
    private int dp(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        layout=new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setBackgroundColor(Color.rgb(8,8,9));
        layout.setFitsSystemWindows(true);
        FrameLayout root=new FrameLayout(this);
        background=new FrameLayout(this);
        root.addView(background);root.addView(layout);
        setContentView(root);
        automation=new Automation(this);
        elsevier=new Elsevier(this);
        home=browser();
        home.addJavascriptInterface(automation.new Bridge(),"PaperDeck");
        home.setWebChromeClient(new WebChromeClient());
        home.setWebViewClient(new WebViewClient(){
            @Override public WebResourceResponse shouldInterceptRequest(WebView view,WebResourceRequest r){
                String url=r.getUrl().toString();
                if(url.startsWith(BASE)){
                    String file=url.substring(BASE.length());
                    if(file.matches("[a-z0-9-]+\\.(html|js|css|png)"))try{
                        String mime=file.endsWith("js")?"application/javascript":file.endsWith("css")?"text/css":file.endsWith("png")?"image/png":"text/html";
                        return new WebResourceResponse(mime,"utf-8",getAssets().open("ui/"+file));
                    }catch(IOException ignored){}
                }
                return new WebResourceResponse("text/plain","utf-8",null);
            }
            @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){
                String link=r.getUrl().toString();
                if(r.isForMainFrame() && link.equals(BASE+"minimize"))moveTaskToBack(true);
                if(r.isForMainFrame() && site==null && link.startsWith(BASE+"connect/")){
                    String cmd=link.substring((BASE+"connect/").length());
                    if(cmd.equals("feedback")){feedback();}
                    else if(cmd.equals("questions")){
                        String url="https://paperdeck-mac.vercel.app/#"+cmd;
                        try{startActivity(new android.content.Intent(android.content.Intent.ACTION_VIEW,Uri.parse(url)));}
                        catch(android.content.ActivityNotFoundException e){Toast.makeText(MainActivity.this,"请在浏览器中打开 "+url,Toast.LENGTH_LONG).show();}
                    }else if(cmd.equals("openreview"))portal("https://openreview.net/");
                    else if(cmd.equals("springer"))portal(Automation.SPRINGER);
                    else if(cmd.equals("taylor"))portal(Automation.TAYLOR);
                    else if(cmd.matches("scholarone/[a-z0-9][a-z0-9_-]{0,63}"))portal(Automation.SCHOLAR+cmd.substring("scholarone/".length()));
                    else if(cmd.equals("bmj"))portal(Automation.BMJ);
                    else if(cmd.equals("frontiers"))portal(Automation.FRONTIERS);
                    else if(cmd.equals("wiley"))portal(Automation.WILEY);
                    else if(cmd.equals("ieee"))portal(Automation.IEEE);
                    else if(cmd.equals("cmt"))portal(Automation.CMT);
                    else if(cmd.equals("elsevier-cn"))portal("https://webapps.elsevier.cn/st-wechat/manuscript-query");
                    else if(cmd.matches("elsevier-cn/[A-Za-z0-9_-]{1,160}"))
                        portal("https://webapps.elsevier.cn/st-wechat/manuscript-status?id="+cmd.substring(12));
                    else if(cmd.matches("elsevier-em/[a-z0-9][a-z0-9_-]{0,63}"))
                        portal("https://www.editorialmanager.com/"+cmd.substring(12)+"/");

                }
                return true;
            }
        });
        layout.addView(home,new LinearLayout.LayoutParams(-1,0,1));home.loadUrl(BASE+"index.html");
        if(Build.VERSION.SDK_INT>=33)getOnBackInvokedDispatcher().registerOnBackInvokedCallback(0,()->onBackPressed());
    }
    WebView browser(){return browser(null);}
    WebView browser(String profile){
        WebView v=new WebView(this);
        String identity=automation.browserIdentity(profile);
        if(identity!=null)androidx.webkit.WebViewCompat.setProfile(v,"pd_"+identity);
        WebSettings s=v.getSettings();
        s.setJavaScriptEnabled(true);s.setDomStorageEnabled(true);
        s.setAllowContentAccess(false);s.setAllowFileAccess(false);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        s.setSupportMultipleWindows(true);
        return v;
    }
    private Button action(String name,View.OnClickListener handler){
        Button b=new Button(this);b.setText(name);b.setOnClickListener(handler);
        bar.addView(b,new LinearLayout.LayoutParams(0,-2,1));return b;
    }
    private boolean listHost(String h){
        return host.equals(h)||host.equals("link.springernature.com")&&"my-profile.springernature.com".equals(h);
    }
    private boolean allowed(Uri u){
        if("publishingportal.ieee.org".equals(host))return Automation.permits("IEEE",u);
        if("rp.tandfonline.com".equals(host))return Automation.permits("Taylor & Francis",u)||Automation.interactiveOrcid("Taylor & Francis",u);
        if("mc.manuscriptcentral.com".equals(host))return Automation.permits("ScholarOne",u);
        if("whereismypaper.bmj.com".equals(host))return Automation.permits("BMJ",u)||Automation.interactiveOrcid("BMJ",u);
        if("www.frontiersin.org".equals(host))return Automation.permits("Frontiers",u)||Automation.interactiveOrcid("Frontiers",u);
        if("authors.wiley.com".equals(host))return Automation.permits("Wiley",u)||Automation.interactiveOrcid("Wiley",u);
        if("link.springernature.com".equals(host))return Automation.permits("Springer Nature",u);
        String h=u.getHost();
        return "https".equals(u.getScheme()) && h!=null && u.getUserInfo()==null && (u.getPort()==-1 || u.getPort()==443)
            && (!host.equals("webapps.elsevier.cn") || (u.getPath()!=null && u.getPath().startsWith("/st-wechat/")))
            && (host.equals(h) || (host.equals("www.editorialmanager.com") && ("id.elsevier.com".equals(h)||"auth.elsevier.com".equals(h))) || (host.startsWith("ieee.") && h.matches("(.+\\.)?(ieee\\.org|researchexchange\\.com|scienceconnect\\.io)")));
    }
    private void feedback(){
        final String url="https://paperdeck-mac.vercel.app/feedback/";
        if(site!=null)return;
        home.setVisibility(View.GONE);
        bar=new LinearLayout(this);layout.addView(bar);
        action("关闭反馈",v->dismiss());
        label=new TextView(this);layout.addView(label);label.setVisibility(View.GONE);
        // A fresh WebView, without the PaperDeck JS bridge.
        site=browser();site.getSettings().setDomStorageEnabled(false);
        site.setBackgroundColor(Color.rgb(21,19,22));
        layout.addView(site,new LinearLayout.LayoutParams(-1,0,1));
        site.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){
                return !url.equals(r.getUrl().toString());
            }
        });
        site.loadUrl(url);
    }
    private String profileKey;
    private Automation.CmtBatch cmt;
    private String nextScript;
    private int nextPolls;
    private void portal(String target){portal(target,null);}
    void cancelPortalStart(){
        profileKey=null;
        if(site!=null)dismiss();
    }
    void portal(String target,String key){
        // Create the isolated browser before hiding the dashboard. Profile setup may fail.
        String identity=key;
        if(identity==null){
            if(target.startsWith(Automation.SCHOLAR))identity="ScholarOne";
            else if(target.equals(Automation.BMJ))identity="BMJ";
            else for(String account:Automation.SITES)
                if(target.equals(Automation.accountTarget(account))){identity=account;break;}
        }
        site=browser(identity);
        profileKey=key;
        if(automation.job!=null)automation.job.finish("offline",null);
        start=target;host=Uri.parse(target).getHost();
        home.setVisibility(View.GONE);bar=new LinearLayout(this);
        layout.addView(bar);action("关闭",v->dismiss());
        boolean china=host.equals("webapps.elsevier.cn");
        reload=action(china?"按稿号查询":"返回列表",v->site.loadUrl(china?"https://webapps.elsevier.cn/st-wechat/manuscript-query":start));
        read=action("读取投稿",v->begin());read.setEnabled(false);
        label=new TextView(this);label.setPadding(dp(10),0,dp(8),dp(6));layout.addView(label);
        layout.addView(site,new LinearLayout.LayoutParams(-1,0,1));
        site.getSettings().setUseWideViewPort(!china);site.getSettings().setLoadWithOverviewMode(!china);
        site.setWebViewClient(new WebViewClient(){
            boolean loadFailed;
            @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){
                if(!r.isForMainFrame())return false;
                if(allowed(r.getUrl()))return false;
                toast("仅允许在官方页面登录");return true;
            }
            @Override public void onPageStarted(WebView v,String url,android.graphics.Bitmap icon){
                if(v!=site)return;
                loadFailed=false;
                run++;
                if(nextScript==null){cmt=null;read.setText("读取投稿");reload.setEnabled(true);}
                read.setEnabled(false);
                label.setText(Uri.parse(url).getHost()+(key==null?"":" · 登录后点「读取投稿」"));
            }
            @Override public void onReceivedError(WebView v,WebResourceRequest request,WebResourceError error){
                if(v==site&&request.isForMainFrame()){
                    loadFailed=true;nextScript=null;cmt=null;
                    read.setText("读取投稿");read.setEnabled(false);reload.setEnabled(true);
                    label.setText("官网加载失败，请检查网络后点「"+reload.getText()+"」重试");
                }
            }
            @Override public void onPageFinished(WebView v,String url){
                if(v!=site || loadFailed || !url.equals(v.getUrl()))return;
                if(nextScript!=null){
                    String script=nextScript;nextScript=null;poll(run,script,nextPolls);
                }else if(reload.isEnabled())read.setEnabled(listHost(Uri.parse(url).getHost()));
            }
        });
        site.loadUrl(target);
    }
    private void toast(String s){Toast.makeText(this,s,Toast.LENGTH_LONG).show();}
    private void stop(String err){
        cmt=null;nextScript=null;toast(err);read.setText("读取投稿");read.setEnabled(true);reload.setEnabled(true);
    }
    private void begin(){
        try(InputStream stream=getAssets().open("reader.js"); ByteArrayOutputStream bytes=new ByteArrayOutputStream()){
            byte[] buf=new byte[8192];int n;
            while((n=stream.read(buf))!=-1)bytes.write(buf,0,n);
            read.setEnabled(false);reload.setEnabled(false);read.setText("读取中…");
            if(Automation.CMT.equals(start)){
                cmt=new Automation.CmtBatch();
                final Automation.CmtBatch task=cmt;
                site.postDelayed(()->{if(site!=null&&task==cmt){run++;stop("读取超时，请进入单场会议后重试。");}},95000);
            }
            String script=bytes.toString("UTF-8").replace("__RUN_ID__",UUID.randomUUID().toString());
            if(start.startsWith(Automation.SCHOLAR))script=script.replace("__SCHOLAR_SITE__",start.substring(Automation.SCHOLAR.length()));
            poll(++run,script,90);
        }catch(IOException e){stop("无法打开读取工具");}
    }
    private void poll(int token,String script,int left){
        if(site==null||token!=run)return;
        Uri page=Uri.parse(site.getUrl());
        if(!allowed(page)||!listHost(page.getHost())||left==0){
            stop("请先登录并等待投稿列表加载完成。");return;
        }
        site.evaluateJavascript(script,value->{
            if(site==null||token!=run)return;
            try{
                Object result=new JSONArray("["+value+"]").get(0);
                if("".equals(result)){site.postDelayed(()->poll(token,script,left-1),1000);return;}
                JSONObject obj=new JSONObject((String)result);
                if(obj.has("error")){stop(obj.getString("error"));return;}
                if(cmt!=null){
                    String next=cmt.accept(obj);
                    if(next!=null){
                        nextScript=script;nextPolls=left-1;site.loadUrl(next);return;
                    }
                    result=cmt.result();
                }
                String data=android.util.Base64.encodeToString(result.toString().getBytes("UTF-8"),android.util.Base64.NO_WRAP);
                String name=host.equals("openreview.net")?"OpenReview":host.equals("publishingportal.ieee.org")?"IEEE":host.equals("cmt3.research.microsoft.com")?"CMT":host.equals("link.springernature.com")?"Springer Nature":host.equals("rp.tandfonline.com")?"Taylor & Francis":host.equals("mc.manuscriptcentral.com")?"ScholarOne":host.equals("whereismypaper.bmj.com")?"BMJ":host.equals("www.frontiersin.org")?"Frontiers":host.equals("authors.wiley.com")?"Wiley":"Elsevier";
                home.evaluateJavascript("window.receivePapers(new TextDecoder().decode(Uint8Array.from(atob('"+data+"'),c=>c.charCodeAt(0))),"+JSONObject.quote(profileKey==null?name:profileKey)+")",null);
                dismiss();
            }catch(Exception e){stop("无法读取投稿，请检查系统 WebView 版本和登录状态。");}
        });
    }
    private void dismiss(){
        run++;cmt=null;nextScript=null;WebView old=site;site=null;
        layout.removeView(old);layout.removeView(bar);layout.removeView(label);
        old.destroy();home.setVisibility(View.VISIBLE);
        if(profileKey!=null){
            automation.emit(Automation.obj("kind","portal","name",profileKey,"status","closed"));
            profileKey=null;
        }
    }
    @Override public void onRequestPermissionsResult(int code,String[] permissions,int[] results){
        super.onRequestPermissionsResult(code,permissions,results);
        if(code==Elsevier.REQUEST&&(results.length==0||results[0]!=android.content.pm.PackageManager.PERMISSION_GRANTED))elsevier.denied();
    }
    @Override public void onBackPressed(){
        if(elsevier.back())return;
        if(site!=null){if(site.canGoBack())site.goBack();else dismiss();}
        else home.evaluateJavascript("if(document.querySelector('dialog[open]'))document.querySelector('dialog[open]').close();else location.href='"+BASE+"minimize';",null);
    }
    @Override protected void onResume(){
        super.onResume();automation.foreground=true;automation.updates.resume();
        home.evaluateJavascript("window.dispatchEvent(new Event('focus'))",null);
    }
    @Override protected void onPause(){elsevier.pause();automation.pause();CookieManager.getInstance().flush();super.onPause();}
    @Override public void onDestroy(){elsevier.close();if(site!=null)dismiss();layout.removeView(home);home.destroy();super.onDestroy();}
}
