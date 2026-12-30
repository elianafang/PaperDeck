"""Linux desktop controls. A single dashboard owns both window modes."""
from gi.repository import Gtk, Gdk, GLib, Pango, GdkPixbuf
from vault import write

STYLE = b"""
#side {background:#211a22;color:#fff}
#side label {color:#fcf8fa;font: 13px sans-serif;}
#side #brand {font-size:16px;font-weight:bold;}
#side #ref {color:#c5b7c0;font-size:12px;}
#side #ok {color:#75e1ba;}
#side #score {color:#9ad6ff;font-weight:bold;}
#side #pending {color:#ffcf78;}
#side #paper {font-weight:bold;}
#side button {background:#422b37;color:#ff9abe;border:none;box-shadow:none;text-shadow:none;}
#side separator {background:#45323c;}
#side progressbar progress {background:#fa85b0;border-color:#fa85b0;}
#side progressbar trough {background:#4a3945;border-color:#4a3945;}
"""


def monitor_rect(win):
    screen = win.get_display()
    gdk = win.get_window()
    return (screen.get_monitor_at_window(gdk) if gdk else screen.get_monitor(0)).get_workarea()


def on_screen(win, x, y, w, h):
    m = monitor_rect(win)
    win.move(max(m.x, min(x, m.x+m.width-w)), max(m.y, min(y, m.y+m.height-h)))


def label(text, name):
    item = Gtk.Label(label=str(text), xalign=0, name=name)
    item.set_ellipsize(Pango.EllipsizeMode.END)
    item.set_tooltip_text(str(text))
    return item


class Desktop:
    def __init__(self, app, win, path, pref, icon):
        self.app, self.win, self.path, self.pref = app, win, path, pref
        self.mini = self.dialog = self.hover = False
        self.pending = 0
        self.last_layout = {}
        self.data = {}
        self.drag = None
        self.icon = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(icon),22,22,True)
        self.wayland = "wayland" in type(win.get_display()).__name__.lower()
        self.side = Gtk.Window(application=app, title="PaperDeck · 关注稿件", name="side")
        self.side.set_type_hint(Gdk.WindowTypeHint.UTILITY)
        self.side.set_decorated(False)
        self.side.set_keep_above(True)
        self.side.set_skip_taskbar_hint(True)
        self.side.set_resizable(False)
        self.side.connect("delete-event", lambda *_: self.toggle_side() or True)
        self.overview=Gtk.Window(application=app,title="PaperDeck · 投稿总览",name="side")
        self.overview.set_decorated(False)
        self.overview.set_keep_above(True)
        self.overview.set_skip_taskbar_hint(True)
        self.overview.set_resizable(False)
        self.overview.connect("delete-event",lambda *_:self.toggle_overview() or True)
        css = Gtk.CssProvider()
        css.load_from_data(STYLE)
        Gtk.StyleContext.add_provider_for_screen(win.get_screen(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.menu = Gtk.Menu()
        actions = [
            ("显示 / 隐藏 PaperDeck", self.toggle),
            ("切换桌面小组件 / 独立窗口", lambda: self.set_mode(not self.desktop)),
            ("切换缩略模式", lambda: self.send("toggle")),
            ("恢复自动大小", lambda: self.action("auto", {})),
            ("显示 / 隐藏投稿总览", self.toggle_overview),
            ("显示 / 隐藏投稿明细", self.toggle_side),
            ("更新日志…", self.history),
            ("刷新全部投稿", lambda: self.send("refresh")),
            ("首选项…", self.settings),
            ("PaperDeck 官网", lambda: app.external("site")),
            ("退出 PaperDeck", app.stop),
        ]
        for text, callback in actions:
            item = Gtk.MenuItem.new_with_label(text)
            item.connect("activate", lambda _, fn=callback: fn())
            self.menu.append(item)
        self.menu.show_all()
        try:
            import gi
            gi.require_version("AyatanaAppIndicator3", "0.1")
            from gi.repository import AyatanaAppIndicator3 as Indicator
            self.tray = Indicator.Indicator.new("paperdeck", str(icon), Indicator.IndicatorCategory.APPLICATION_STATUS)
            self.tray.set_menu(self.menu)
            self.tray.set_status(Indicator.IndicatorStatus.ACTIVE)
        except (ImportError, ValueError):
            self.tray = Gtk.StatusIcon.new_from_file(str(icon))
            self.tray.set_visible(True)
            self.tray.connect("activate", lambda *_: self.toggle())
            self.tray.connect("popup-menu", lambda _, btn, t:self.menu.popup(None,None,None,None,btn,t))
        win.connect("delete-event", lambda *_: self.hide() or True)
        win.connect("configure-event", self.configured)
        win.connect("key-press-event", self.hotkey)
        self.set_mode(self.desktop, initial=True)

    @property
    def desktop(self):
        return self.pref.get("desktop", True)

    def hotkey(self, win, e):
        if e.state & Gdk.ModifierType.CONTROL_MASK:
            calls = {Gdk.KEY_q:self.app.stop, Gdk.KEY_comma:self.settings, Gdk.KEY_r:lambda:self.send("refresh"),
                     Gdk.KEY_m:lambda:self.send("toggle"), Gdk.KEY_w:self.hide}
            if e.keyval in calls:
                calls[e.keyval]()
                return True
        return False

    def persist(self):
        if self.pending:
            GLib.source_remove(self.pending)
        self.pending = GLib.timeout_add(250, self.flush)

    def flush(self):
        self.pending = 0
        write(self.path,self.pref)
        return False

    def configured(self, win, event):
        if not win.is_visible() or win.is_maximized() or self.dialog:
            return False
        key = "widget" if self.desktop else "window"
        geo = self.pref.setdefault(key,{})
        if not self.wayland:
            geo["x"],geo["y"] = win.get_position()
        if not self.desktop or self.pref.get("manual"):
            geo["w"] = event.width
            if not self.desktop or not self.mini:
                geo["h"] = event.height
        self.persist()
        return False

    def send(self, action, **data):
        self.app.signal("linuxHost.dispatch",dict(kind="widget",action=action,**data))

    def state(self):
        self.send("state",desktop=self.desktop,compact=self.pref.get("compact",False),
                  opacity=self.pref.get("opacity",75),size=self.pref.get("size",2),summarySize=self.pref.get("summarySize","medium"))

    def set_mode(self, desktop, initial=False):
        win = self.win
        self.pref["desktop"] = desktop
        win.set_decorated(not desktop)
        win.set_keep_below(desktop)
        win.set_skip_taskbar_hint(desktop)
        win.set_resizable(True)
        geo = self.pref.get("widget" if desktop else "window",{})
        w,h = geo.get("w",660 if desktop else 790),geo.get("h",690 if desktop else 820)
        m=monitor_rect(win)
        win.set_size_request(min(m.width,365),90 if desktop else min(450,m.height))
        win.resize(min(w,m.width),min(h,m.height))
        if not self.wayland and "x" in geo:
            on_screen(win,geo["x"],geo["y"],w,h)
        if not initial:
            self.state()
            self.reveal()
            self.persist()
        self.fade()

    def reveal(self):
        self.win.show_all()
        self.win.present()

    def hide(self):
        self.send("lock")
        self.win.hide()

    def toggle(self):
        if self.win.get_visible() and not self.win.get_window().get_state() & Gdk.WindowState.ICONIFIED:
            self.hide()
        else:
            self.reveal()

    def history(self):
        self.reveal()
        self.send("history")

    def settings(self):
        self.reveal()
        self.send("settings")

    def fade(self):
        faint = self.desktop and self.mini and not self.dialog and not self.hover
        self.win.set_opacity(self.pref.get("opacity",75)/100 if faint else 1)

    def layout(self, req):
        self.last_layout = req
        self.dialog = req.get("dialog")=="1"
        self.pref["compact"] = self.mini = req.get("compact")=="1"
        self.persist()
        self.fade()
        if not self.desktop:
            return
        m = monitor_rect(self.win)
        scale = min(150,max(80,int(req.get("scale",100))))/100
        auto = not self.pref.get("manual")
        w = int((430 if self.mini else 660)*scale) if auto else self.pref.get("widget",{}).get("w",620)
        h = min(int(req.get("height",600)),int(m.height*.86))
        if not self.mini and not auto:
            h = self.pref.get("widget",{}).get("h",640)
        if self.dialog:
            w,h = max(w,560),max(h,660)
        self.win.resize(min(m.width,max(w,365)),min(m.height,max(h,100 if self.mini else 340)))

    def action(self, op, req):
        if op=="ready":
            self.state()
        elif op=="layout":
            self.layout(req)
        elif op in ("desktop","window"):
            self.set_mode(op=="desktop")
        elif op=="hide":
            self.hide()
        elif op=="auto":
            self.pref["manual"]=False
            self.layout(self.last_layout)
        elif op=="opacity" and int(req["value"]) in (60,75,90,100):
            self.pref["opacity"]=int(req["value"])
            self.persist()
            self.fade()
            self.state()
        elif op in ("hover","leave"):
            self.hover = op=="hover"
            self.fade()
        elif op in ("move","resize") and self.desktop:
            pointer=self.win.get_display().get_default_seat().get_pointer()
            _,x,y=pointer.get_position()
            ts = self.drag or Gdk.CURRENT_TIME
            if op=="resize":
                self.pref["manual"]=True
                self.win.begin_resize_drag(Gdk.WindowEdge.SOUTH_EAST,1,x,y,ts)
            else:
                self.win.begin_move_drag(1,x,y,ts)

    def toggle_side(self):
        self.pref["side"] = not self.side.get_visible()
        self.persist()
        if self.pref["side"]:
            self.snapshot(self.data)
        else:
            self.side.hide()

    def toggle_overview(self):
        self.pref["overview"]=not self.overview.get_visible()
        self.persist()
        if self.pref["overview"]:
            self.update_overview(self.data)
        else:
            self.overview.hide()

    def update_overview(self,data):
        first=not self.overview.get_visible()
        if self.overview.get_child():
            self.overview.get_child().destroy()
        total=data.get("total",0)
        accepted=data.get("accepted",0)
        conf=data.get("conferences",0)
        mini=self.pref.get("summarySize")=="small"
        content=Gtk.Box(orientation=Gtk.Orientation.VERTICAL,spacing=8,border_width=15)
        content.set_size_request(180 if mini else 332,-1)
        surface=Gtk.EventBox()
        row=Gtk.Box(spacing=7)
        row.add(Gtk.Image.new_from_pixbuf(self.icon))
        row.pack_start(label("PaperDeck","brand"),True,True,0)
        row.pack_end(label("投稿总览","ref"),False,False,0)
        surface.add(row)
        surface.connect("button-press-event",lambda _,e:self.overview.begin_move_drag(1,int(e.x_root),int(e.y_root),e.time))
        content.add(surface)
        content.add(label(f"共 {total} 篇    在投 {total-accepted}    录用 {accepted}","ok"))
        if not mini:
            content.add(label(f"会议 {conf} 篇      期刊 {total-conf} 篇","paper"))
            bar=Gtk.ProgressBar()
            bar.set_fraction(conf/max(total,1))
            content.add(bar)
        line=Gtk.Box(spacing=6)
        line.pack_start(label("最近刷新 "+data["last"] if data.get("last") else "本机记录","ref"),True,True,0)
        for text,fn in (("查看",self.reveal),("隐藏",self.toggle_overview)):
            button=Gtk.Button(label=text)
            button.connect("clicked",lambda _,cb=fn:cb())
            line.pack_end(button,False,False,0)
        content.add(line)
        self.overview.add(content)
        self.overview.show_all()
        if first and not self.wayland:
            m=monitor_rect(self.win)
            self.overview.move(max(m.x,m.x+m.width-380),m.y+(104 if m.height>=800 else 18))

    def snapshot(self, data):
        self.data = data
        if self.pref.get("overview"):
            self.update_overview(data)
        if not self.pref.get("side"):
            return
        if self.side.get_child():
            self.side.get_child().destroy()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8,border_width=14)
        box.set_size_request(332,-1)
        self.side.add(box)
        head=Gtk.Box(spacing=8)
        head.add(Gtk.Image.new_from_pixbuf(self.icon))
        head.pack_start(label("PaperDeck","brand"),True,True,0)
        head.pack_end(label("录用 "+str(data.get("accepted",0)),"ok"),False,False,0)
        head.pack_end(label("共 "+str(data.get("total",0))+" 篇","ref"),False,False,0)
        surface=Gtk.EventBox()
        surface.add(head)
        surface.connect("button-press-event",lambda _,e:self.side.begin_move_drag(1,int(e.x_root),int(e.y_root),e.time))
        box.add(surface)
        if not data.get("rows"):
            box.add(label("请重新选择在投稿件" if data.get("pinned") else "暂无在投稿件","ref"))
        for row in data.get("rows",[])[:self.pref.get("size",2)]:
            box.add(Gtk.Separator())
            pair=Gtk.Box(spacing=6)
            pair.pack_start(label(row["ref"],"ref"),True,True,0)
            status=label(row["status"],"ok" if row["accepted"] else "pending")
            status.set_max_width_chars(22)
            pair.pack_end(status,False,False,0)
            box.add(pair)
            box.add(label(row["title"],"paper"))
            if row.get("score"):
                box.add(label(row["score"],"score"))
        foot=Gtk.Box(spacing=7)
        for text,fn in (("查看全部",self.reveal),("刷新",lambda:self.send("refresh")),("隐藏",self.toggle_side)):
            b=Gtk.Button(label=text)
            b.connect("clicked",lambda _,cb=fn:cb())
            foot.pack_start(b,True,True,0)
        box.add(foot)
        first=not self.side.get_visible()
        self.side.show_all()
        if first and not self.wayland:
            m=monitor_rect(self.win)
            top = 288 if m.height>=800 else 202
            x = m.x+m.width-380
            h = self.side.get_preferred_height().natural_height
            if h+top>m.height and self.pref.get("overview") and m.width>=764:
                x -= 374
            self.side.move(max(m.x,x),m.y+max(0,min(top,m.height-h-8)))
