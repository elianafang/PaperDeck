"""PaperDeck for Linux. Run the installed application or a staged private build."""
import json
import os
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import Gtk, Gdk, GLib, Gio, WebKit2 as WK
import browser
import desktop
import policy
from vault import Vault, write

ROOT = Path(__file__).resolve().parent
ASSETS = ROOT/"assets"
ICON = ASSETS/"ui/icon.png"
LOCAL = (ASSETS/"ui/index.html").as_uri()
BRIDGE = "https://paperdeck.local/connect/"
LINKS = dict(site="https://paperdeck.pilab.work/", questions="https://paperdeck.pilab.work/#questions",
             feedback="https://paperdeck.pilab.work/feedback/",
             releases="https://github.com/elianafang/PaperDeck/releases/latest",
             terms="https://www.elsevier.cn/legal/elsevier.com-terms-and-conditions-chinese",
             privacy="https://www.elsevier.cn/legal/privacy-policy-zh-cn")


class PaperDeck(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="app.paperdeck.Linux")
        self.folder=Path(GLib.get_user_data_dir())/"paperdeck"
        self.folder.mkdir(mode=0o700,parents=True,exist_ok=True)
        self.pool=ThreadPoolExecutor(1)
        self.started = self.ready = self.stopping = False

    def do_activate(self):
        if self.started:
            self.desktop.reveal()
            return
        self.started=True
        self.vault=Vault(self.folder/"accounts.json")
        self.portals=browser.Portals(self,self.folder/"profiles",ASSETS)
        self.win=Gtk.ApplicationWindow(application=self,title="PaperDeck")
        Gtk.Window.set_default_icon_from_file(str(ICON))
        file=self.folder/"desktop.json"
        try:
            pref=json.loads(file.read_text())
        except (OSError,ValueError):
            pref={}
        self.desktop=desktop.Desktop(self,self.win,file,pref,ICON)
        manager=WK.UserContentManager()
        manager.connect("script-message-received::paperdeck",self.message)
        manager.register_script_message_handler("paperdeck")
        self.view=WK.WebView(web_context=browser.context(self.folder/"dashboard"),user_content_manager=manager)
        background=Gdk.RGBA()
        background.parse("#141115")
        self.view.set_background_color(background)
        self.view.get_settings().set_enable_developer_extras(False)
        self.view.connect("decide-policy",self.policy)
        self.view.connect("create",lambda *_:None)
        self.view.connect("button-press-event",self.mouse)
        self.view.connect("web-process-terminated",self.terminated)
        self.win.add(self.view)
        self.view.load_uri(LOCAL)
        self.win.show_all()
        GLib.timeout_add_seconds(35,self.tick)

    def tick(self):
        # Hidden WebKit views can throttle JS timers.
        if not self.win.get_visible():
            self.desktop.send("tick")
        return not self.stopping

    def mouse(self, _, event):
        self.desktop.drag=event.time
        return False

    def terminated(self,*_):
        self.ready=False
        self.vault.grant=None
        self.portals.close()
        if not self.stopping:
            browser.after(800,self.view.load_uri,LOCAL)

    def stop(self):
        self.stopping=True
        self.desktop.flush()
        self.portals.close()
        self.pool.shutdown(wait=True)
        self.quit()

    def external(self, key):
        try:
            Gio.AppInfo.launch_default_for_uri(LINKS[key],None)
        except GLib.Error:
            self.signal("notice","请在浏览器中打开 "+LINKS[key])

    def policy(self, view, decision, kind):
        if kind != WK.PolicyDecisionType.NAVIGATION_ACTION:
            return False
        url=decision.get_navigation_action().get_request().get_uri()
        if url==LOCAL:
            return False
        decision.ignore()
        if view.get_uri()==LOCAL and url.startswith(BRIDGE):
            route=url[len(BRIDGE):]
            if route in LINKS:
                self.external(route)
            else:
                try:
                    name,target=policy.destination(route)
                    self.portals.start(name,target,"open")
                except ValueError:
                    self.signal("notice","无法打开投稿平台")
        return True

    def signal(self, fn, *args):
        if not self.stopping and self.ready and self.view.get_uri()==LOCAL:
            browser.evaluate(self.view,fn+"("+",".join(json.dumps(arg) for arg in args)+");void 0")

    def event(self, **item):
        self.signal("portableEvent",item)

    def elsevier(self, ticket, data):
        self.signal("elsevierEvent",ticket,json.dumps(data))

    def notify(self, name, reason):
        messages={"new":"发现新增投稿","status":"投稿状态有变化","reviews":"评审人数有变化",
                  "score":"评审分数有变化","multiple":"多项投稿进展有变化"}
        if name not in policy.HOME or reason not in messages:
            return
        alert=Gio.Notification.new("PaperDeck · "+name)
        alert.set_body(messages[reason]+"，点击查看。")
        alert.set_icon(Gio.FileIcon.new(Gio.File.new_for_path(str(ICON))))
        self.send_notification(name, alert)

    def transfer(self, exporting, text):
        action=Gtk.FileChooserAction.SAVE if exporting else Gtk.FileChooserAction.OPEN
        dialog=Gtk.FileChooserNative.new("导出投稿备份" if exporting else "选择投稿备份",self.win,action,
                                         "保存" if exporting else "打开","取消")
        dialog.set_do_overwrite_confirmation(True)
        if exporting:
            dialog.set_current_name("PaperDeck.json")
        try:
            if dialog.run()!=Gtk.ResponseType.ACCEPT:
                return
            path=Path(dialog.get_filename())
            if exporting:
                write(path,json.loads(text))
                self.signal("notice","已导出投稿备份")
            elif path.is_file() and path.stat().st_size<=12_000_000:
                data=json.loads(path.read_text())
                self.desktop.send("backup",text=json.dumps(data,ensure_ascii=False))
            else:
                self.signal("notice","文件过大或格式无效")
        except (TypeError,ValueError,OSError):
            self.signal("notice","无法读取或写入投稿备份")
        finally:
            dialog.destroy()

    def account_labels(self):
        # Resolve names only when preferences are open. Keep them out of web storage.
        def read_names():
            return {k:row["username"] for k,row in self.vault.records().items() if policy.account(k)}
        def deliver(future):
            if not future.exception():
                self.event(kind="loginNames",names=future.result())
            return False
        self.pool.submit(read_names).add_done_callback(lambda f:GLib.idle_add(deliver,f))

    def authorize(self, name, req):
        ticket,mode=req["ticket"],req["mode"]
        def result(future):
            try:
                data=future.result()
            except Exception as e:
                data=dict(kind="pinError",blocked=isinstance(e,BlockingIOError))
            self.event(**data,name=name,mode=mode,ticket=ticket,hasPin=bool(self.vault.data))
            if data["kind"]=="editor" and not self.vault.automatic:
                self.signal("notice","系统密钥环不可用，下次启动后需解锁一次以恢复自动登录。")
            return False
        job=self.pool.submit(self.vault.authorize,name,ticket,mode,req["pin"],req["next"])
        job.add_done_callback(lambda future:GLib.idle_add(result,future))

    def message(self, manager, msg):
        if self.stopping or self.view.get_uri()!=LOCAL:
            return
        cmd=name=""
        try:
            raw=msg.get_js_value().to_string()
            if len(raw)>12_000_000:
                return
            r=json.loads(raw)
            cmd=r["cmd"]
            name=r.get("name","")
            if cmd=="init":
                self.ready=True
                self.event(kind="init",accounts={k:True for k in self.vault.data.get("accounts",[]) if policy.account(k)},
                           hasPin=bool(self.vault.data),multiProfile=True)
            elif cmd=="loginNames" and self.vault.data.get("accounts"):
                self.account_labels()
            elif cmd=="widget":
                self.desktop.action(r["action"],r)
            elif cmd=="snapshot":
                self.desktop.snapshot(r)
            elif cmd=="side":
                if r.get("overview"):
                    self.desktop.toggle_overview()
                if r.get("summarySize") in ("small","medium"):
                    self.desktop.pref["summarySize"]=r["summarySize"]
                    self.desktop.persist()
                    self.desktop.state()
                    self.desktop.snapshot(self.desktop.data)
                if r.get("size") in (2,5):
                    self.desktop.pref["size"]=r["size"]
                    self.desktop.persist()
                    self.desktop.state()
                    self.desktop.snapshot(self.desktop.data)
                if r.get("toggle"):
                    self.desktop.toggle_side()
            elif cmd=="notify":
                self.notify(name,r["reason"])
            elif cmd=="elsevier":
                self.portals.elsevier(r["action"],r["ticket"],r["payload"])
            elif cmd=="lock":
                if self.vault.grant and self.vault.grant[1]==r.get("ticket"):
                    self.vault.grant=None
            elif cmd in ("export","import"):
                self.transfer(cmd=="export",r.get("data"))
            elif cmd=="releases":
                self.external(cmd)
            elif cmd=="sync" and name=="ScholarOne":
                self.portals.start(name,policy.destination("scholarone/"+r["article"])[1],"sync")
            elif cmd=="sync" and name=="BMJ":
                self.portals.start(name,policy.bmj(r["article"]),"sync")
            elif policy.account(name):
                base=policy.HOME[name.split("~")[0]]
                marker=self.portals.root/(name+".pending")
                if cmd=="authorize":
                    self.authorize(name,r)
                elif cmd in ("save","forget"):
                    kind=self.vault.edit(name,r["ticket"],r.get("username"),r.get("password"),cmd=="forget")
                    if kind!="duplicate":
                        marker.unlink(missing_ok=True)
                    self.event(kind=kind,name=name)
                elif cmd=="verified":
                    marker.unlink(missing_ok=True)
                elif cmd=="openProfile":
                    if "~" in name and name not in self.vault.data.get("accounts",[]):
                        self.event(kind="portal",name=name,status="missing")
                    else:
                        self.portals.start(name,base,"open")
                elif cmd=="sync":
                    self.portals.start(name,base,"sync")
        except (KeyError,ValueError,TypeError,AttributeError,OSError,GLib.Error):
            if cmd=="sync":
                self.event(kind="result",name=name,reason="error")
            elif cmd=="elsevier":
                self.elsevier(r.get("ticket",""),dict(kind="error"))
            elif cmd in ("save","forget","authorize"):
                self.event(kind="vaultError",name=name)
            else:
                self.signal("notice","操作未完成，请检查设置和本机存储。")


if __name__=="__main__":
    os.umask(0o077)
    GLib.set_application_name("PaperDeck")
    GLib.set_prgname("paperdeck")
    raise SystemExit(PaperDeck().run())
