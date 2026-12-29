package app.paperdeck.mobile;

import android.app.*;
import android.os.Build;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.view.ViewGroup;
import android.webkit.*;
import android.widget.*;
import org.json.*;

// An official page has no native bridge. Only the local dashboard drives the query.
final class Elsevier {
    static final int REQUEST=582;
    static final String CHANNEL="elsevier-progress";
    final MainActivity activity;
    private WebView web;
    private String ticket,script;
    private LinearLayout panel;
    private boolean ready,visible;
    Elsevier(MainActivity owner){activity=owner;}
    private static boolean allowed(Uri url){
        return url!=null && "https".equals(url.getScheme()) &&
            ("webapps.elsevier.cn".equals(url.getEncodedAuthority())||"webapps.elsevier.cn:443".equals(url.getEncodedAuthority())) &&
            ("/st-wechat/manuscript-query".equals(url.getEncodedPath()) || "/st-wechat/manuscript-status".equals(url.getEncodedPath()));
    }
    private void deliver(String key,String raw){
        if(!activity.isDestroyed() && (MainActivity.BASE+"index.html").equals(activity.home.getUrl()))
            activity.home.evaluateJavascript("window.elsevierEvent("+JSONObject.quote(key)+","+JSONObject.quote(raw)+")",null);
    }
    private void event(String key,String kind){deliver(key,Automation.obj("kind",kind).toString());}
    void denied(){deliver("","denied");}
    void close(){
        if(web==null)return;
        WebView old=web;
        web=null;ticket=null;visible=ready=false;
        old.stopLoading();old.setWebViewClient(null);
        ((ViewGroup)panel.getParent()).removeView(panel);
        panel.removeAllViews();panel=null;old.destroy();
    }
    boolean cancel(){
        if(web==null)return false;
        String key=ticket;close();event(key,"cancel");return true;
    }
    void pause(){if(!visible)cancel();}
    boolean back(){return visible&&cancel();}
    private void notify(String op,String body){
        NotificationManager manager=activity.getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel(CHANNEL,"Elsevier 投稿进展",NotificationManager.IMPORTANCE_DEFAULT));
        if(op.equals("permission") && Build.VERSION.SDK_INT>=33 &&
            activity.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED){
            activity.requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS},REQUEST);return;
        }
        if(!manager.areNotificationsEnabled()||manager.getNotificationChannel(CHANNEL).getImportance()==NotificationManager.IMPORTANCE_NONE){
            denied();return;
        }
        if(op.equals("notify")){
            PendingIntent open=PendingIntent.getActivity(activity,REQUEST,
                new Intent(activity,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE);
            manager.notify(REQUEST,new Notification.Builder(activity,CHANNEL)
                .setSmallIcon(activity.getApplicationInfo().icon).setContentTitle("PaperDeck · Elsevier")
                .setContentIntent(open).setAutoCancel(true)
                .setContentText(body.equals("new")?"发现新增投稿。":body.equals("multiple")?"多项投稿进展有变化。":
                    body.equals("reviews")?"评审人数有变化，请查看最新进展。":"稿件状态有变化，请查看最新进展。").build());
        }
    }
    void command(JSONObject request){
        String op=request.optString("action"),key=request.optString("ticket"),body=request.optString("payload");
        try{
            if(op.equals("permission")||op.equals("notify")){notify(op,body);return;}
            if(op.equals("terms")||op.equals("privacy")){
                activity.startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse("https://www.elsevier.cn/legal/"+
                    (op.equals("terms")?"elsevier.com-terms-and-conditions-chinese":"privacy-policy-zh-cn"))));return;
            }
            if(!key.matches("[a-f0-9]{32}"))return;
            if(op.equals("open")){
                if(web!=null||activity.site!=null||!activity.automation.foreground){event(key,"cancel");return;}
                if(!body.isEmpty()&&!body.matches("[A-Za-z0-9_-]{1,160}")){event(key,"blocked");return;}
                open(key,body);return;
            }
            if(!key.equals(ticket)||web==null)return;
            if(op.equals("stop")){close();return;}
            if(op.equals("show")){
                if(!activity.automation.foreground||activity.site!=null){cancel();return;}
                panel.bringToFront();visible=true;
                panel.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_AUTO);
                web.setFocusable(true);web.setFocusableInTouchMode(true);web.requestFocus();return;
            }
            if(!op.equals("poll"))return;
            if(!ready||web.getUrl()==null||!allowed(Uri.parse(web.getUrl()))){event(key,"waiting");return;}
            web.evaluateJavascript(script+"("+new JSONObject(body)+")",value->{
                if(!key.equals(ticket))return;
                try{
                    Object data=new JSONArray("["+value+"]").get(0);
                    if(ready&&data instanceof String)deliver(key,(String)data);
                    else event(key,"waiting");
                }catch(Exception ex){event(key,"waiting");}
            });
        }catch(Exception ex){
            if(key.equals(ticket))close();
            if(op.equals("permission")||op.equals("notify"))denied();
            else event(key,"error");
        }
    }
    private void open(String key,String id)throws java.io.IOException{
        script=activity.automation.read("elsevier-step.js");
        ticket=key;
        panel=new LinearLayout(activity);panel.setOrientation(LinearLayout.VERTICAL);
        panel.setFitsSystemWindows(true);panel.setBackgroundColor(0xff131116);
        Button close=new Button(activity);close.setText("取消验证 · webapps.elsevier.cn");
        close.setOnClickListener(v->cancel());panel.addView(close);
        web=activity.browser();
        web.getSettings().setCacheMode(WebSettings.LOAD_NO_CACHE);
        panel.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        web.setFocusable(false);
        panel.addView(web,new LinearLayout.LayoutParams(-1,0,1));
        ((ViewGroup)activity.layout.getParent()).addView(panel,1,new FrameLayout.LayoutParams(-1,-1));
        web.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){
                if(v!=web)return true;
                if(!r.isForMainFrame())return false;
                ready=false;
                if(allowed(r.getUrl()))return false;
                event(key,"blocked");return true;
            }
            @Override public void onPageStarted(WebView v,String url,android.graphics.Bitmap icon){
                if(v==web)ready=false;
            }
            @Override public void onPageFinished(WebView v,String url){
                if(v==web)ready=allowed(Uri.parse(url));
            }
            @Override public void onReceivedHttpError(WebView v,WebResourceRequest r,WebResourceResponse response){
                if(v!=web||!r.isForMainFrame())return;
                if(response.getStatusCode()==429){
                    java.util.Map<String,String> headers=response.getResponseHeaders();
                    deliver(key,Automation.obj("kind","limit","seconds",headers==null?null:headers.get("Retry-After")).toString());
                }else if(response.getStatusCode()!=403)event(key,"error");
            }
            @Override public void onReceivedError(WebView v,WebResourceRequest r,WebResourceError error){
                if(v==web&&r.isForMainFrame())event(key,"error");
            }
        });
        web.loadUrl("https://webapps.elsevier.cn/st-wechat/manuscript-"+(id.isEmpty()?"query":"status?id="+id));
        event(key,"opened");
    }
}
