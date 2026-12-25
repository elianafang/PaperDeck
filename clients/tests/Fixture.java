package app.paperdeck.mobile;
import android.webkit.*;
import java.util.concurrent.*;
import java.io.*;
import android.net.Uri;
import android.util.Log;
import java.nio.charset.StandardCharsets;

// Test flavor only. No network permission and no actual platform traffic.
final class Fixture {
    static volatile boolean permissionRequested=false;
    static volatile boolean orSession=false,ieeeSession=false;
    static volatile int attempts=0,checks=0,mode=0;
    static volatile String update="";
    static WebResourceResponse html(String string){
        return new WebResourceResponse("text/html","UTF-8",new ByteArrayInputStream(("<!doctype html><meta charset=utf-8>"+string).getBytes(StandardCharsets.UTF_8)));
    }
    static WebResourceResponse respond(WebResourceRequest request){
        Uri u=request.getUrl();
        if(u.getPath().endsWith("favicon.ico"))return html("");
        if(mode==1)return html("429 Too many requests");
        if(mode==2)return html("Verification code");
        if(mode==3)return html("Invalid credentials");
        if(u.getHost().equals("openreview.net")){
            if(u.getPath().equals("/login"))return html("<form><input id=email-input><input id=password-input type=password><button type=button onclick=\"if(document.getElementById('email-input').value==='demo'&&document.getElementById('password-input').value==='not-a-real-password')location.href='/accepted'\">Login to OpenReview</button></form>");
            if(u.getPath().equals("/accepted")){orSession=true;attempts++;}
            if(!orSession)return html("<nav><a href='/login'>Login</a></nav>");
            return html("<nav><a href='/activity'>activity</a><a href='/tasks'>tasks</a></nav><a href='/group?id=Example.org/Conference/Authors'>Sample Authors</a>"+
                "<script>document.cookie='openreview.user='+encodeURIComponent(JSON.stringify({profile:{id:'~Example1'}}))+';path=/;secure';"+
                "window.fetch=async u=>({ok:true,status:200,json:async()=>({groups:[u.searchParams.get('id')==='demo'?{content:{submission_id:{value:'demo/sub'}}}:{domain:'demo'}],notes:[{number:1,id:'a',forum:'a',content:{title:{value:'Conference fixture'},authors:{value:['Demo']}}}]})})</script>");
        }
        if(u.getHost().equals("services10.ieee.org"))return html("<form method=post action='/idp/SSO.saml2' onsubmit='return false'><input name='pf.username'><input name='pf.pass' type=password><button type=submit onclick=\"if(this.form.elements[0].value==='demo'&&this.form.elements[1].value==='not-a-real-password')location.href='https://ieee.submission.researchexchange.com/submission/dashboard?ok=1'\">Sign In</button></form>");
        if(u.getHost().equals("ieee.submission.researchexchange.com")){
            if("1".equals(u.getQueryParameter("ok"))){ieeeSession=true;attempts++;}
            if(!ieeeSession)return html("<script>location.href='https://services10.ieee.org/idp/SSO.saml2'</script>");
            return html("<h1>My Submissions</h1><div><label for=p>Publication</label><select id=p><option>IEEE</option><option>All Publications</option></select></div>"+
                "<div><label for=s>Submission Status</label><select id=s><option>Under Review</option><option>All Submission Statuses</option></select></div>"+
                "<div><label for=r>Author Role</label><select id=r><option>Submitting Author Only</option><option>All Author Roles</option></select></div>"+
                "<ul><li>IEEE TMM<h2>Journal fixture</h2><div>Manuscript ID: 123</div><div>Submission Status: Submitted</div></li></ul>");
        }
        return html("Forbidden");
    }
    static MainActivity app;
    static String eval(String script)throws Exception{
        ArrayBlockingQueue<String> result=new ArrayBlockingQueue<>(1);
        app.runOnUiThread(()->app.home.evaluateJavascript(script,v->result.offer(v==null?"null":v)));
        return result.poll(10,TimeUnit.SECONDS);
    }
    static void waitFor(String test)throws Exception{
        for(int i=0;i<120;i++){
            if("true".equals(eval("Boolean("+test+")")))return;
            Thread.sleep(300);
        }
        throw new AssertionError(test+" / "+eval("document.querySelector('.auto-card')?.innerText"));
    }
    static void log(String s){Log.i("PD_TEST",s);}
    static void save(int i)throws Exception{
        eval("(()=>{document.querySelectorAll('.source')["+i+"].lastChild.click();document.querySelectorAll('#account-lock input').forEach(f=>f.value='mock-pin');document.querySelector('#account-lock').requestSubmit()})()");
        waitFor("!!document.querySelector('.credential-line')");
        eval("(()=>{const fields=document.querySelectorAll('#view input');fields[0].value='demo';fields[1].value='not-a-real-password';document.querySelector('#view form').requestSubmit();})()");
    }
    static void expect(boolean ok,String test){if(!ok)throw new AssertionError(test);log("PASS "+test);}
    static void run(MainActivity activity){
        app=activity;new Thread(()->{
            try{
                if(app.automation.prefs.contains("OpenReview") && app.automation.prefs.contains("IEEE")){
                    waitFor("document.querySelector('.auto-card') && document.querySelector('.update-link').innerText.includes('1.2.20')");
                    eval("window.__time=Date.now;Date.now=()=>window.__time()+10800000;window.dispatchEvent(new Event('focus'))");
                    waitFor("document.querySelector('.auto-card').innerText.split('自动登录').length===3 && !document.getElementById('refresh-now').disabled");
                    expect(attempts==2,"cold restart keystore reuse and session expiry login on both platforms");
                    expect("true".equals(eval("document.body.innerText.includes('Conference fixture')&&document.body.innerText.includes('Journal fixture')")),"prior records restored");
                    eval("document.querySelector('#more').click();document.querySelector('.switch input').click();document.querySelector('#close').click();window.dispatchEvent(new Event('focus'))");
                    for(int k=0;k<40 && !permissionRequested;k++)Thread.sleep(250);
                    expect(permissionRequested,"opt-in auto installation reached Android permission dialog");
                    log("RESTART OK");return;
                }
                waitFor("document.querySelector('#refresh-now')?.disabled===false");
                expect(checks>0,"automatic update check");
                waitFor("document.querySelector('.update-link')?.innerText.includes('1.2.20')");
                expect(true,"RSA verified update available");
                Updates.Release release=new Updates.Release(app.automation.read("android.txt"),app.automation.read("update-public.pem"));
                byte[] bytes;
                try(InputStream input=app.getAssets().open("test-release.apk");ByteArrayOutputStream out=new ByteArrayOutputStream()){
                    byte[] b=new byte[8192];int n;while((n=input.read(b))!=-1)out.write(b,0,n);bytes=out.toByteArray();
                }
                release.verify(bytes);bytes[7]^=1;
                try{release.verify(bytes);throw new AssertionError("tamper accepted");}catch(SecurityException expected){log("PASS tamper denied");}
                save(0);
                waitFor("document.querySelector('.auto-card').innerText.includes('自动登录')&&document.body.innerText.includes('Conference fixture')");
                expect(attempts==1,"OpenReview automatic login and sync");
                save(1);
                waitFor("document.body.innerText.includes('Journal fixture')");
                expect(attempts==2,"IEEE SSO and three All filters");
                expect(eval("JSON.stringify(localStorage).includes('not-a-real-password')").equals("false")&&!app.automation.prefs.getAll().toString().contains("not-a-real-password"),"no plaintext in preferences or localStorage");
                eval("document.getElementById('refresh-now').click()");
                waitFor("document.querySelector('.auto-card').innerText.split('已刷新').length===3");
                expect(attempts==2,"session reuse");
                eval("window.__time=Date.now;Date.now=()=>window.__time()+1900000;window.dispatchEvent(new Event('focus'))");
                waitFor("document.querySelector('.auto-card').innerText.includes('正在刷新')");
                waitFor("!document.querySelector('#refresh-now').disabled");
                expect(attempts==2,"automatic refresh after virtual clock advance");
                mode=1;eval("document.getElementById('refresh-now').click()");
                waitFor("document.querySelector('.auto-card').innerText.split('访问受限').length===3");
                expect(attempts==2,"429 protection");
                mode=2;eval("Date.now=()=>window.__time()+2300000;document.getElementById('refresh-now').click()");
                waitFor("document.querySelector('.auto-card').innerText.split('安全验证').length===3");
                expect(attempts==2,"challenge stopped login");
                mode=3;save(0);
                waitFor("document.querySelector('.auto-card').innerText.includes('登录失败')");
                expect(attempts==2,"denial stopped login");
                mode=0;orSession=false;save(0);
                waitFor("document.querySelector('.auto-card').innerText.includes('自动登录')");
                expect(attempts==3,"expired session recovered after credential correction");
                save(1);
                waitFor("!document.getElementById('refresh-now').disabled && document.querySelector('.auto-card').innerText.includes('已刷新')");
                expect(attempts==3,"manual correction cleared verification pause");
                log("SUITE OK");
            }catch(Throwable ex){Log.e("PD_TEST","SUITE FAILED",ex);}
        }).start();
    }
}
