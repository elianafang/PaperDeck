"""Run under an isolated user and session bus, with no real profile or website."""
import json
import os
import sys
import tempfile
import traceback
from pathlib import Path

# Point these tests at a staging tree, not at the user's own dashboard.
assert os.environ.get("PD_ISOLATED") == "1"
sys.path.insert(0,os.environ["PD_APP"])
temp = tempfile.TemporaryDirectory()
os.environ["XDG_DATA_HOME"]=temp.name
os.environ["XDG_CACHE_HOME"]=temp.name+"/cache"
os.environ["XDG_CONFIG_HOME"]=temp.name+"/config"

from main import PaperDeck, GLib, Gtk, browser, policy
from vault import Vault
from gi.repository import Gio

msgs=[]
def fixture_page(self,url):
    if self.site == "ScholarOne":
        assert url == policy.HOME["ScholarOne"]+"gut"
        self.web.load_html("""
          <main><h1>Author Dashboard</h1><h2>Submitted Manuscripts</h2>
          <table><tr><th>Status</th><th>ID</th><th>Title</th><th>Reviews Completed</th></tr>
          <tr><td>With Editor</td><td>DEMO-2.R1</td><td>Journal example</td><td>0</td></tr></table></main>""",url)
        return
    if self.site == "Frontiers":
        self.web.load_html("""
          <h2>My Submissions</h2><article data-manuscript-id="303">
          <h3>Mapping Urban Heat</h3><p>Frontiers in Physics</p>
          <p>Submitted on: 12 Jun 2026</p><div>Interactive Review</div></article>
          """, "https://www.frontiersin.org/my-frontiers/submissions")
        return
    assert self.site == "BMJ"
    self.web.load_html("""
      <main><div class="manuscriptDetailsContainer">
      <div><div class="detailLabel">Manuscript ID</div><div class="detailValue">demo-2025-1234</div></div>
      <div><div class="detailLabel">Status</div><div class="detailValue">With Editor</div></div>
      <div><div class="detailLabel">Submission date</div><div class="detailValue">12 Jun 2026</div></div>
      </div></main>""",policy.bmj("demo-2025-1234"))

browser.Browser.navigate=fixture_page
app=PaperDeck()
app.notify=lambda name, reason:msgs.append((name,reason))
app.register(None)
app.activate()
loop=GLib.MainLoop()
until=GLib.get_monotonic_time
def pump(seconds):
    GLib.timeout_add(int(seconds*1000), lambda: loop.quit())
    loop.run()

def check(fn,timeout=10):
    end=until()+timeout*1000000
    while not fn():
        assert until()<end, "wait expired"
        pump(.07)

def js(script):
    result=[]
    browser.evaluate(app.view,'(()=>{try{return JSON.stringify('+script+')}catch(e){return JSON.stringify({error:String(e)})}})()',result.append)
    check(lambda:len(result))
    value=json.loads(result[0])
    assert not isinstance(value,dict) or "error" not in value,value
    return value

def test():
    pump(1)
    check(lambda:app.ready,20)
    print("PASS WebKit dashboard loaded",js("[platform,Deck.sources.length,document.title]"))
    assert js("document.querySelectorAll('#sources .source').length")==10
    assert js("document.body.classList.contains('widget')")
    assert js("localStorage.getItem('paperdeck.local.v1')") is None
    app.desktop.send("settings")
    check(lambda:js("!!document.querySelector('#desktop-mode')"))
    js("($('desktop-mode').click(),true)")
    check(lambda:not app.desktop.desktop)
    assert app.win.get_decorated()
    js("(modal.close(),true)")
    app.desktop.set_mode(True)
    pump(.25)
    assert not app.win.get_decorated()
    assert js("document.querySelectorAll('.linux-controls').length")==0 or js("!modal.open")
    print("PASS native desktop and independent window, settings")
    js("($('author-start').elements.author.value='Demo Tester',$('author-start').requestSubmit(),true)")
    pump(.25)
    def submit(rows):
        obj=json.dumps(json.dumps({"rows":rows}))
        assert js("window.receivePapers("+obj+",'OpenReview')")
        pump(.1)
    paper=dict(source="OpenReview",venue="WWW 2027",number="42",title="An offline example",status="pending",
               authors=["Demo Tester"],averageRating="7.5",reviews=2)
    nextrow=dict(paper,number="41",title="Second example")
    submit([paper])
    assert not msgs
    submit([paper,nextrow])
    assert msgs.pop()==("OpenReview","new")
    paper["reviews"]=3
    submit([paper])
    assert msgs.pop()==("OpenReview","reviews")
    paper["averageRating"]="8"
    submit([paper])
    assert msgs.pop()==("OpenReview","score")
    paper["status"]="accepted"
    submit([paper])
    assert msgs.pop()==("OpenReview","status")
    submit([paper])
    assert not msgs
    print("PASS initial import silent, new paper, reviewers, rating, acceptance, unchanged silent")
    app.desktop.toggle_side()
    pump(.5)
    assert app.desktop.data["total"]==2 and app.desktop.data["accepted"]==1
    assert app.desktop.side.get_visible()
    app.desktop.toggle_overview()
    assert app.desktop.overview.get_visible()
    app.desktop.toggle_overview()
    js("(removeSubmission(records[1].id,true),true)")
    pump(.4)
    assert app.desktop.data["total"]==1
    submit([paper,nextrow])
    assert js("records.length")==1
    assert js("JSON.parse(localStorage.getItem('paperdeck.local.v1')).papers.length")==1
    app.desktop.send("toggle")
    check(lambda:app.desktop.mini)
    app.desktop.action("leave",{})
    assert abs(app.win.get_opacity()-.75)<.02
    app.desktop.hide()
    assert not app.win.get_visible()
    app.activate()
    pump(.25)
    assert app.win.get_visible()
    print("PASS sidebar count, removal, compact and reveal")
    js("($('begin').click(),[...document.querySelectorAll('#sources .source')].find(row=>row.querySelector('b').textContent==='BMJ').querySelector('button').click(),true)")
    check(lambda:app.portals.active is not None and app.portals.active.ready)
    window=app.portals.active
    bridge=[]
    browser.evaluate(window.web,"String(!!window.webkit?.messageHandlers?.paperdeck)",bridge.append)
    check(lambda:bool(bridge))
    assert bridge==["false"],bridge
    window.read.clicked()
    check(lambda:app.portals.active is None)
    check(lambda:js("records.some(r=>r.source==='BMJ'&&r.number==='demo-2025-1234')"))
    print("PASS official-view fixture, no native bridge, WebKit → dashboard")
    js("(connect(Deck.sources.indexOf('ScholarOne')),document.querySelector('#view select').value='gut',document.querySelector('#view button').click(),true)")
    check(lambda:app.portals.active is not None and app.portals.active.ready)
    app.portals.active.read.clicked()
    check(lambda:app.portals.active is None)
    check(lambda:js("records.some(r=>r.source==='ScholarOne'&&r.scholarSite==='gut'&&r.revision==='R1'&&r.reviewsCompleted==='0')"))
    print("PASS ScholarOne journal picker, WebKit and manuscript details")
    app.desktop.toggle_side()
    assert not app.desktop.side.get_visible()
    # Model a restart into a locked desktop keyring with an existing profile.
    t="a"*32
    path=Path(temp.name)/"mock-account.json"
    vault=Vault(path,lambda *_:None)
    vault.authorize("Frontiers",t,"setup",next="example-pin")
    vault.edit("Frontiers",t,"editor@example.invalid","synthetic-only")
    app.vault=Vault(path,lambda *_:None)
    app.event(kind="init",accounts={"Frontiers":True},hasPin=True,multiProfile=True)
    check(lambda:app.portals.active is not None)
    assert not app.portals.active.win.get_visible()
    check(lambda:js("records.some(r=>r.source==='Frontiers'&&r.number==='303')"),16)
    assert app.portals.active is None
    print("PASS session-only startup sync without keyring or visible website")
    app.desktop.send("settings")
    check(lambda:js("!!document.querySelector('[data-login-name]')"))
    assert not js("document.body.innerText.includes('editor@example.invalid')")
    js("(document.querySelector('[data-login-name]').click(),true)")
    js("($('account-lock').querySelector('input').value='example-pin',$('account-lock').requestSubmit(),true)")
    check(lambda:js("!!document.querySelector('.credential-line input')"))
    assert js("document.querySelector('.credential-line input').type==='password'")
    js("(modal.close(),true)")
    pump(.3)
    app.desktop.send("settings")
    check(lambda:js("document.querySelector('[data-login-name]')?.innerText.includes('editor@example.invalid')||false"))
    assert not js("JSON.stringify(localStorage).includes('example.invalid')||JSON.stringify(localStorage).includes('synthetic-only')")
    js("(modal.close(),true)")
    pump(.3)
    print("PASS locked and unlocked settings, masked password, no credentials in localStorage")
    app.desktop.history()
    check(lambda:js("!!document.querySelector('.history-tools')&&modal.open"))
    js("(modal.close(),true)")
    pump(.2)
    print("PASS offline history via native menu")
    print("PASS GTK smoke")

try:
    test()
except Exception:
    traceback.print_exc()
    print("ready",app.ready,"uri",app.view.get_uri())
    sys.exit(1)
finally:
    app.stop()
    pump(.2)
