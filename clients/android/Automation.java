package app.paperdeck.mobile;

import android.content.*;
import android.net.Uri;
import android.os.*;
import android.webkit.*;
import android.security.keystore.*;
import android.util.Base64;
import android.view.View;
import android.widget.LinearLayout;
import java.io.*;
import java.security.*;
import java.util.*;
import javax.crypto.*;
import javax.crypto.spec.*;
import org.json.*;

final class Automation {
    static final String[] SITES={"OpenReview","IEEE","Springer Nature","Taylor & Francis","Wiley","CMT","Frontiers"};
    static final String OR="https://openreview.net/";
    static final String IEEE="https://publishingportal.ieee.org/app/dashboard";
    static final String CMT="https://cmt3.research.microsoft.com/";
    static final String TAYLOR="https://rp.tandfonline.com/dashboard/";
    static final String SCHOLAR="https://mc.manuscriptcentral.com/";
    static final String BMJ="https://whereismypaper.bmj.com/";
    static final String FRONTIERS="https://www.frontiersin.org/my-frontiers/overview";
    static final String WILEY="https://authors.wiley.com/dashboard";
    static final String SPRINGER="https://link.springernature.com/home/";
    static boolean extra(String key){return key!=null && key.matches("(OpenReview|IEEE|Springer Nature|Taylor & Francis|Wiley|CMT|Frontiers)~[0-9a-f]{32}");}
    static String provider(String key){return key.split("~",2)[0];}
    static String accountTarget(String site){
        switch(site){
            case "OpenReview":return OR;
            case "IEEE":return IEEE;
            case "CMT":return CMT;
            case "Taylor & Francis":return TAYLOR;
            case "Frontiers":return FRONTIERS;
            case "Wiley":return WILEY;
            case "Springer Nature":return SPRINGER;
            default:throw new IllegalArgumentException();
        }
    }
    static boolean publisher(String key){
        return key!=null && ("CMT".equals(provider(key)) || "Taylor & Francis".equals(provider(key)) || "Frontiers".equals(provider(key)) || "Wiley".equals(provider(key)));
    }
    String browserIdentity(String key){
        if(publisher(key) && profilesAvailable()){
            String token=prefs.getString("web."+key,null);
            if(token!=null)return token;
        }
        return extra(key)?key.split("~",2)[1]:null;
    }
    static boolean profilesAvailable(){
        try{return androidx.webkit.WebViewFeature.isFeatureSupported(androidx.webkit.WebViewFeature.MULTI_PROFILE);}
        catch(LinkageError|RuntimeException e){return false;}
    }
    final MainActivity activity;
    final SharedPreferences prefs;
    final Handler handler=new Handler(Looper.getMainLooper());
    final Updates updates;
    Job job;
    volatile boolean foreground;
    Automation(MainActivity app){
        activity=app;
        prefs=app.getSharedPreferences("sync",Context.MODE_PRIVATE);
        updates=new Updates(this);
    }
    String read(String file) throws IOException{
        try(InputStream in=activity.getAssets().open(file); ByteArrayOutputStream out=new ByteArrayOutputStream()){
            byte[] b=new byte[8192];int n;
            while((n=in.read(b))!=-1)out.write(b,0,n);
            return out.toString("UTF-8");
        }
    }
    static JSONObject obj(Object... pairs){
        JSONObject o=new JSONObject();
        try{for(int i=0;i<pairs.length;i+=2)o.put((String)pairs[i],pairs[i+1]);}
        catch(JSONException ex){throw new IllegalArgumentException();}
        return o;
    }
    void emit(JSONObject event){
        String payload=Base64.encodeToString(event.toString().getBytes(java.nio.charset.StandardCharsets.UTF_8),Base64.NO_WRAP);
        activity.runOnUiThread(()->{
            if(!activity.isDestroyed()&&(MainActivity.BASE+"index.html").equals(activity.home.getUrl()))
                activity.home.evaluateJavascript("window.portableEvent(JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('"+payload+"'),c=>c.charCodeAt(0)))))",null);
        });
    }
    static String encrypt(String name,String value,boolean writing) throws Exception{
        String alias="app.paperdeck.account."+name;
        KeyStore ks=KeyStore.getInstance("AndroidKeyStore");ks.load(null);
        if(writing&&!ks.containsAlias(alias)){
            KeyGenerator gen=KeyGenerator.getInstance("AES","AndroidKeyStore");
            gen.init(new KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
            gen.generateKey();
        }
        Key key=ks.getKey(alias,null);
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        if(writing){
            cipher.init(Cipher.ENCRYPT_MODE,key);
            cipher.updateAAD(name.getBytes("UTF-8"));
            return Base64.encodeToString(cipher.getIV(),2)+"."+Base64.encodeToString(cipher.doFinal(value.getBytes("UTF-8")),2);
        }
        String[] data=value.split("\\.");
        cipher.init(Cipher.DECRYPT_MODE,key,new GCMParameterSpec(128,Base64.decode(data[0],2)));
        cipher.updateAAD(name.getBytes("UTF-8"));
        return new String(cipher.doFinal(Base64.decode(data[1],2)),"UTF-8");
    }
    // Installed exclusively on the local app WebView. Remote WebViews have no Java bridge.
    final class Bridge {
        @JavascriptInterface public void post(String message){
            if(message!=null&&message.length()<=8192)handler.post(()->command(message));
        }
    }
    // The editor is separate from automatic login. No grant is written to disk.
    static final String GATE="Editor.v1";
    String editorID,editorSite,editorOwner;
    long editorUntil,nextTry;
    boolean checking;
    int failed;
    void lockEditor(){editorSite=editorID=editorOwner=null;}
    String consume(String name,String ticket){
        if(ticket.isEmpty()||!ticket.equals(editorID)||!name.equals(editorSite)||
           SystemClock.elapsedRealtime()>=editorUntil||editorOwner==null)throw new SecurityException();
        String owner=editorOwner;lockEditor();return owner;
    }
    static byte[] derive(String pin,byte[] salt)throws Exception{
        PBEKeySpec spec=new PBEKeySpec(pin.toCharArray(),salt,600000,256);
        try{return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();}
        finally{spec.clearPassword();}
    }
    String checkEditor(String mode,String pin,String next)throws Exception{
        boolean setup="setup".equals(mode);
        if(setup==prefs.contains(GATE))throw new SecurityException();
        String owner;
        if(!setup){
            String[] parts=encrypt(GATE,prefs.getString(GATE,""),false).split(":");
            if(parts.length!=3||!MessageDigest.isEqual(Base64.decode(parts[1],2),derive(pin,Base64.decode(parts[0],2))))
                throw new SecurityException();
            owner=parts[2];
        }else owner=UUID.randomUUID().toString();
        if(setup||"change".equals(mode)){
            if(next.trim().length()<4||next.length()>128)throw new SecurityException();
            byte[] salt=new byte[16];new SecureRandom().nextBytes(salt);
            String gate=Base64.encodeToString(salt,2)+":"+Base64.encodeToString(derive(next,salt),2)+":"+owner;
            if(!prefs.edit().putString(GATE,encrypt(GATE,gate,true)).commit())throw new IOException();
        }
        return owner;
    }
    void authorize(String name,JSONObject request)throws Exception{
        String ticket=request.getString("ticket"),mode=request.getString("mode");
        if(!foreground||ticket.length()!=32||!Arrays.asList("unlock","setup","change").contains(mode))return;
        if(checking||SystemClock.elapsedRealtime()<nextTry){
            emit(obj("kind","pinError","name",name,"ticket",ticket,"mode",mode,"hasPin",prefs.contains(GATE),"blocked",true));return;
        }
        lockEditor();checking=true;editorID=ticket;
        new Thread(()->{
            try{
                String owner=checkEditor(mode,request.getString("pin"),request.getString("next"));
                boolean change="change".equals(mode);
                JSONObject response=obj("kind",change?"pinChanged":"editor","ticket",ticket,"name",name,"hasPin",true);
                if(!change&&prefs.contains(name)){
                    JSONObject entry=new JSONObject(encrypt(name,prefs.getString(name,""),false));
                    if(owner.equals(entry.optString("editor")))
                        response.put("username",entry.getString("username")).put("password",entry.getString("password"));
                    else response.put("legacy",true);
                }
                handler.post(()->{
                    checking=false;failed=0;
                    if(!foreground||!ticket.equals(editorID)||change){
                        lockEditor();emit(obj("kind","pinChanged","name",name,"ticket",ticket,"hasPin",true));return;
                    }
                    editorSite=name;editorOwner=owner;editorUntil=SystemClock.elapsedRealtime()+300000;
                    emit(response);
                });
            }catch(Exception ex){
                handler.post(()->{
                    checking=false;lockEditor();
                    if(++failed>=5)nextTry=SystemClock.elapsedRealtime()+30000;
                    emit(obj("kind","pinError","name",name,"ticket",ticket,"mode",mode,"hasPin",prefs.contains(GATE),"blocked",failed>=5));
                });
            }
        },"PaperDeck-Editor").start();
    }
    void command(String raw){
        if(activity.isDestroyed()||!(MainActivity.BASE+"index.html").equals(activity.home.getUrl()))return;
        String name="";
        try{
            JSONObject request=new JSONObject(raw);
            String cmd=request.getString("cmd");
            if("elsevier".equals(cmd)){activity.elsevier.command(request);return;}
            name=request.optString("name");
            if("init".equals(cmd)){
                JSONObject accounts=new JSONObject();
                for(String item:SITES)accounts.put(item,prefs.contains(item));
                for(String item:prefs.getAll().keySet())if(extra(item))accounts.put(item,true);
                lockEditor();emit(obj("kind","init","multiProfile",profilesAvailable(),"hasPin",prefs.contains(GATE),"accounts",accounts));return;
            }
            if("lock".equals(cmd)){if(request.getString("ticket").equals(editorID))lockEditor();return;}
            if("check".equals(cmd)){updates.start(false);return;}
            if("install".equals(cmd)){updates.start(true);return;}
            if(!Arrays.asList(SITES).contains(name)&&!extra(name)&&!(("BMJ".equals(name)||"ScholarOne".equals(name))&&"sync".equals(cmd)))return;
            if("openProfile".equals(cmd)){
                String status;
                if(extra(name)&&!profilesAvailable())status="unsupported";
                else if(extra(name)&&!prefs.contains(name))status="missing";
                else if(job!=null||activity.site!=null)status="busy";
                else try{
                    activity.portal(accountTarget(provider(name)),name);
                    status="opened";
                }catch(RuntimeException e){
                    activity.cancelPortalStart();
                    status="error";
                }
                emit(obj("kind","portal","name",name,"status",status));return;
            }
            if(extra(name)&&"sync".equals(cmd)&&!profilesAvailable()){
                emit(obj("kind","result","name",name,"reason","unsupported"));return;
            }
            if("authorize".equals(cmd)){authorize(name,request);return;}
            if("verified".equals(cmd)){prefs.edit().remove("pending."+name).apply();return;}
            if("save".equals(cmd)){
                String owner=consume(name,request.getString("ticket"));
                String user=request.getString("username"),pass=request.getString("password");
                if(user.trim().isEmpty()||pass.isEmpty())throw new IOException();
                for(String other:prefs.getAll().keySet()){
                    if((extra(other)||Arrays.asList(SITES).contains(other))&&!other.equals(name)&&provider(other).equals(provider(name))){
                        JSONObject saved=new JSONObject(encrypt(other,prefs.getString(other,""),false));
                        if(user.trim().equalsIgnoreCase(saved.getString("username").trim())){
                            emit(obj("kind","duplicate","name",name));return;
                        }
                    }
                }
                String encoded=encrypt(name,obj("username",user,"password",pass,"editor",owner).toString(),true);
                SharedPreferences.Editor change=prefs.edit().putString(name,encoded).remove("pending."+name);
                if(publisher(name)){
                    // Never adopt the manual browser's session as a newly saved account.
                    String token=prefs.getString("web."+name,null);
                    if(token==null || !prefs.contains(name) ||
                       !user.trim().equalsIgnoreCase(new JSONObject(encrypt(name,prefs.getString(name,""),false)).getString("username").trim())){
                        change.putString("web."+name,UUID.randomUUID().toString().replace("-",""));
                    }
                }
                if(!change.commit())throw new IOException();
                emit(obj("kind","saved","name",name));return;
            }
            if("forget".equals(cmd)){
                consume(name,request.getString("ticket"));
                if(!prefs.edit().remove(name).remove("web."+name).remove("pending."+name).commit())throw new IOException();
                emit(obj("kind","forgotten","name",name));return;
            }
            if("sync".equals(cmd)){
                if(job!=null||activity.site!=null||!foreground){emit(obj("kind","result","name",name,"reason","offline"));return;}
                String id=request.optString("article","");
                if("ScholarOne".equals(name) && !id.matches("[a-z0-9][a-z0-9_-]{0,63}")){
                    emit(obj("kind","result","name",name,"reason","manual"));return;
                }
                if("BMJ".equals(name) && (id.length()>80 || !id.isEmpty() && !id.matches("(?=.*[0-9])[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+)+"))){
                    emit(obj("kind","result","name",name,"reason","manual"));return;
                }
                job=new Job(name);job.article=id;job.begin();
            }
        }catch(Exception e){
            if(job!=null&&job.profile.equals(name))job.finish("locked",null);
            else emit(obj("kind","vaultError","name",name));
        }
    }
    void pause(){
        foreground=false;lockEditor();
        if(job!=null)job.finish(job.attempted?"manual":"offline",null);
    }
    static boolean interactiveOrcid(String name,Uri u){
        String h=u.getHost(),p=u.getEncodedPath();
        if(!"https".equals(u.getScheme())||h==null||u.getUserInfo()!=null||(u.getPort()!=-1&&u.getPort()!=443))return false;
        if(!"Taylor & Francis".equals(name)&&!"Wiley".equals(name)&&!"BMJ".equals(name)&&!"Frontiers".equals(name))return false;
        if("orcid.org".equals(h))return true;
        if("BMJ".equals(name)||"Frontiers".equals(name))return false;
        if("Taylor & Francis".equals(name))return "api.taylorfrancis.com".equals(h) &&
            Arrays.asList("/v2/auth/user/auth/orcid","/v2/auth/user/auth/orcid/callback").contains(p);
        return ("scienceconnect.io".equals(h)||"wiley.scienceconnect.io".equals(h)) &&
            Arrays.asList("/api/oauth/2/orcid/start","/api/oauth/2/orcid/callback","/proxy/api/oauth/2/orcid/start","/proxy/api/oauth/2/orcid/callback").contains(p);
    }
    static boolean permits(String name,Uri u){
        String h=u.getHost();
        if(!"https".equals(u.getScheme())||h==null||u.getUserInfo()!=null||(u.getPort()!=-1&&u.getPort()!=443))return false;
        if("Taylor & Francis".equals(name))return Arrays.asList("rp.tandfonline.com","accounts.taylorfrancis.com").contains(h) ||
            ("new-api.taylorfrancis.com".equals(h) && ("/user-auth/authorize".equals(u.getEncodedPath()) ||
                "/user-auth/callback".equals(u.getEncodedPath()) || (u.getEncodedPath()!=null&&u.getEncodedPath().startsWith("/user-auth/callback/")))) ||
            ("api.taylorfrancis.com".equals(h) && "/v2/auth/user/auth/authorize".equals(u.getEncodedPath()));
        if("ScholarOne".equals(name))return "mc.manuscriptcentral.com".equals(h);
        if("BMJ".equals(name))return "whereismypaper.bmj.com".equals(h);
        if("Frontiers".equals(name))return "www.frontiersin.org".equals(h);
        if("Wiley".equals(name))return Arrays.asList("authors.wiley.com","wiley.scienceconnect.io").contains(h);
        if("Springer Nature".equals(name))return Arrays.asList("link.springernature.com","my-profile.springernature.com","idp.springernature.com").contains(h);
        if("CMT".equals(name))return "cmt3.research.microsoft.com".equals(h);
        if("OpenReview".equals(name))return "openreview.net".equals(h);
        return h.equals("ieee.org")||h.endsWith(".ieee.org")||Arrays.asList("usermanagement.chronoshub.tech","ieee.submission.researchexchange.com","auth.submission.researchexchange.com","ieee-rex.scienceconnect.io","scienceconnect.io").contains(h);
    }
    static final class CmtBatch {
        private final ArrayDeque<String> queue=new ArrayDeque<>();
        private final JSONArray collected=new JSONArray();
        private String expected;
        String accept(JSONObject page)throws JSONException {
            if(page.has("sites")){
                JSONArray sites=page.getJSONArray("sites");
                if(expected!=null||sites.length()==0||sites.length()>100)throw new JSONException("Unexpected conference list");
                Set<String> seen=new HashSet<>();
                for(int i=0;i<sites.length();i++){
                    String site=sites.getString(i);
                    if(!site.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,99}"))throw new JSONException("Invalid conference");
                    if(seen.add(site.toLowerCase(Locale.ROOT)))queue.add(site);
                }
            }else{
                if(expected!=null&&!expected.equalsIgnoreCase(page.optString("site")))throw new JSONException("Different conference");
                JSONArray rows=page.getJSONArray("rows");
                if(rows.length()+collected.length()>5000)throw new JSONException("Too many papers");
                for(int i=0;i<rows.length();i++)collected.put(rows.getJSONObject(i));
            }
            expected=queue.poll();
            return expected==null?null:CMT+expected+"/";
        }
        String result()throws JSONException{return new JSONObject().put("rows",collected).toString();}
    }
    final class Job extends WebViewClient {
        final String name,profile;
        WebView browser;
        boolean attempted,identified,loginOpened,recovered,loaded;
        long submittedAt,identifiedAt;
        int generation;
        final String token=UUID.randomUUID().toString();
        final Runnable deadline=()->finish(attempted?"manual":"timeout",null);
        String probe,reader,article="";
        CmtBatch cmt;
        Job(String site){profile=site;name=provider(site);}
        void begin()throws Exception{
            probe=read("probe.js").replace("__PROVIDER__",name);
            reader=read("reader.js").replace("__RUN_ID__",token);
            String start;
            if("CMT".equals(name))cmt=new CmtBatch();
            if("ScholarOne".equals(name)){
                start=SCHOLAR+article;
                reader=reader.replace("__SCHOLAR_SITE__",article).replace("__SCHOLAR_MODE__","sync");
            }
            else if("BMJ".equals(name))start=BMJ+"manuscript-details"+(article.isEmpty()?"":"/"+article);
            else start=accountTarget(name);
            browser=activity.browser(profile);
            browser.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
            browser.setFocusable(false);
            browser.setWebViewClient(this);
            // Keep an ordinary viewport for the official page without covering the app.
            activity.background.addView(browser,new LinearLayout.LayoutParams(-1,-1));
            if(!"OpenReview".equals(name)){
                browser.getSettings().setUseWideViewPort(true);
                browser.getSettings().setLoadWithOverviewMode(true);
            }
            handler.postDelayed(deadline,95000);
            browser.loadUrl(start);
        }
        @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){
            if(!r.isForMainFrame()||permits(name,r.getUrl()))return false;
            handler.post(()->finish("manual",null));return true;
        }
        @Override public void onPageStarted(WebView v,String url,android.graphics.Bitmap icon){
            loaded=false;generation++;
        }
        @Override public void onPageFinished(WebView v,String url){
            if(job!=this||loaded||!url.equals(v.getUrl()))return;
            loaded=true;int g=generation;handler.postDelayed(()->step(g),550);
        }
        @Override public void onReceivedError(WebView v,WebResourceRequest req,WebResourceError error){
            if(req.isForMainFrame())handler.post(()->finish("offline",null));
        }
        @Override public void onReceivedHttpError(WebView v,WebResourceRequest req,WebResourceResponse res){
            if(req.isForMainFrame() && res.getStatusCode()==503 && "Springer Nature".equals(name)){
                if(job!=this)return;
                if(!attempted&&!identified&&!recovered&&SPRINGER.equals(req.getUrl().toString())){
                    recovered=true;
                    v.loadUrl("https://my-profile.springernature.com/");
                }else finish("unavailable",null);
                return;
            }
            if(res.getStatusCode()==429 && permits(name,req.getUrl())){
                String retry=res.getResponseHeaders()==null?null:res.getResponseHeaders().get("Retry-After");
                handler.post(()->limit(retry));
            }
        }
        void limit(String retry){
            if(job!=this)return;
            try{delay=Math.max(30000L,Math.multiplyExact(Long.parseLong(retry.trim()),1000));}
            catch(Exception ignored){
                try{delay=Math.max(30000L,new java.text.SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss zzz",Locale.US).parse(retry).getTime()-System.currentTimeMillis());}catch(Exception invalid){}
            }
            prefs.edit().remove("pending."+profile).apply();finish("limit",null);
        }
        long delay=300000;
        String decode(String raw)throws Exception{return new JSONArray("["+raw+"]").getString(0);}
        void again(int g){handler.postDelayed(()->step(g),1100);}
        void step(int g){
            if(job!=this||g!=generation||!loaded)return;
            if(browser.getUrl()==null||!permits(name,Uri.parse(browser.getUrl()))){finish("manual",null);return;}
            browser.evaluateJavascript(probe,value->{
                if(job!=this||generation!=g)return;
                try{
                    String mode=decode(value);
                    switch(mode){
                        case "read":
                            browser.evaluateJavascript(reader,raw->{
                                if(job!=this||generation!=g)return;
                                try{
                                    String data=decode(raw);
                                    if(data.isEmpty()){again(g);return;}
                                    JSONObject result=new JSONObject(data);
                                    if(result.optBoolean("limited")||result.optString("error").contains("限流")){limit(result.optString("retry"));return;}
                                    if(cmt!=null){
                                        if(result.has("error")){finish("incomplete",null);return;}
                                        String next=cmt.accept(result);
                                        if(next!=null){loaded=false;browser.loadUrl(next);return;}
                                        finish("ok",cmt.result());return;
                                    }
                                    if(result.has("rows")){finish("ok",data);return;}
                                    finish("error",null);
                                }catch(Exception e){finish("error",null);}
                            });return;
                        case "limit":limit(null);return;
                        case "denied":case "verify":case "manual":finish(mode,null);return;
                        case "identify":
                            if((!"Springer Nature".equals(name)&&!"Wiley".equals(name))||attempted){finish("manual",null);return;}
                            if(identified){
                                if("Wiley".equals(name)&&SystemClock.elapsedRealtime()-identifiedAt>12000)finish("manual",null);
                                else again(g);
                                return;
                            }
                            submit(g,true);return;
                        case "credentials":
                            if(attempted){
                                if(SystemClock.elapsedRealtime()-submittedAt>12000)finish("manual",null);
                                else again(g);
                                return;
                            }
                            submit(g,false);return;
                        case "login":
                            if(!loginOpened&&!attempted&&name.equals("OpenReview")){
                                loginOpened=true;browser.loadUrl(OR+"login");return;
                            }break;
                        case "home":
                            if(!recovered&&name.equals("OpenReview")){recovered=true;browser.loadUrl(OR);return;}break;
                    }
                    if(attempted&&!recovered&&name.equals("IEEE")&&SystemClock.elapsedRealtime()-submittedAt>15000){
                        recovered=true;browser.loadUrl(IEEE);return;
                    }
                    again(g);
                }catch(Exception ex){finish("error",null);}
            });
        }
        void submit(int g,boolean identifying){
            String current=browser.getUrl();
            Uri u=Uri.parse(current);
            String origin=u.getHost()+u.getEncodedPath();
            if(!prefs.contains(profile)||!permits(name,u)||!("OpenReview".equals(name)&&origin.equals("openreview.net/login")||
                "Springer Nature".equals(name)&&"idp.springernature.com".equals(u.getHost()) &&
                   Arrays.asList("/auth/personal","/auth/personal/springernature","/auth/personal/springernature/login","/auth/personal/springernature/password").contains(u.getEncodedPath())||
                "Taylor & Francis".equals(name)&&"accounts.taylorfrancis.com".equals(u.getHost())&&
                    Arrays.asList("/identity/","/identity").contains(u.getEncodedPath())&&u.getEncodedFragment()!=null&&
                    "/login".equals(u.getEncodedFragment().split("[?]",2)[0])||
                "Frontiers".equals(name)&&origin.equals("www.frontiersin.org/people/login")&&u.getFragment()==null||
                "Wiley".equals(name)&&origin.equals("wiley.scienceconnect.io/login")&&android.text.TextUtils.isEmpty(u.getFragment())||
                "CMT".equals(name)&&origin.equals("cmt3.research.microsoft.com/User/Login")&&android.text.TextUtils.isEmpty(u.getFragment())||
                "IEEE".equals(name)&&origin.equals("services10.ieee.org/idp/SSO.saml2"))||prefs.getBoolean("pending."+profile,false)){
                finish("manual",null);return;
            }
            try{
                JSONObject record=new JSONObject(encrypt(profile,prefs.getString(profile,""),false));
                String secret=obj("username",record.getString("username"),"password",identifying?"":record.getString("password")).toString();
                String js=read("fill.js").replace("__PROVIDER__",name).replace("__CREDENTIAL__",secret);
                if(identifying){identified=true;identifiedAt=SystemClock.elapsedRealtime();}
                else {
                    if(!prefs.edit().putBoolean("pending."+profile,true).commit())throw new IOException();
                    attempted=true;submittedAt=SystemClock.elapsedRealtime();
                }
                browser.evaluateJavascript(js,result->{
                    if(job!=this||g!=generation)return;
                    if("\"sent\"".equals(result))again(g);else finish("manual",null);
                });
            }catch(Exception e){finish("locked",null);}
        }
        void finish(String reason,String data){
            if(job!=this)return;
            handler.removeCallbacks(deadline);
            job=null;
            if(browser!=null){
                browser.stopLoading();activity.background.removeView(browser);browser.destroy();
                if(!extra(profile))CookieManager.getInstance().flush();
            }
            if("ok".equals(reason)||(attempted&&"unavailable".equals(reason)))prefs.edit().remove("pending."+profile).apply();
            emit(obj("kind","result","name",profile,"reason",reason,"data",data,"login",attempted,"retry",delay));
        }
    }
}
