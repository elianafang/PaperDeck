"""Build static language routes from the release directory's own Chinese page and scripts."""
import html
import json
import re
import sys
from pathlib import Path
from types import SimpleNamespace

here = Path(__file__).resolve().parent
root = Path(sys.argv[1])
template = (root / 'index.html').read_text()
script = (root / 'app.js').read_text()
origin = 'https://paperdeck.pilab.work'
codes = re.findall('<option lang="([a-z]+)"', template)
assert set(codes) == {p.stem for p in here.glob('*.json')} | {'zh'}


def translate(source, phrases, code, markup=False):
    # Replace in one pass so Japanese labels never get translated a second time.
    pattern = '|'.join(map(re.escape, sorted(phrases, key=len, reverse=True)))
    def sub(m):
        value = phrases[m[0]]
        if markup:
            return html.escape(value)
        assert not re.search(r"""[<>"'\\`]|\$\{""", value), value
        return value
    result = re.sub(pattern, sub, source)
    if code and code != 'ja':
        remaining = re.findall(r'[一-龥]+', re.sub('<select .*?</select>', '', result))
        if remaining:
            raise ValueError((code, remaining[:15]))
    return result


def build(code):
    folder = root / code
    folder.mkdir(exist_ok=True)
    page = template.replace('</head>', f'<link rel="canonical" href="{origin}/{code}/">\n</head>')
    page = page.replace(f'value="{code}">', f'value="{code}" selected>')
    if code == 'zh':
        (folder/'index.html').write_text(page)
        return
    data = json.loads((here / (code+'.json')).read_text())
    d = SimpleNamespace(**{k: SimpleNamespace(**v) for k,v in data.items()})
    m, f, a, r, v, i, p, s, b, l = (d.main, d.faq, d.actions, d.roles, d.review,
                                      d.indicators, d.device, d.system, d.mobile, d.labels)
    page = page.replace('href="/poster/?lang=zh"', f'href="/poster/?lang={code}"')
    t = {
        'iOS 与微信小程序开发中':{'zh': 'iOS 与微信小程序开发中', 'en': 'iOS and WeChat Mini Program in development', 'ja': 'iOS 版と WeChat ミニプログラムを開発中', 'ko': 'iOS 앱 및 WeChat 미니 프로그램 개발 중', 'fr': 'iOS et mini-programme WeChat en développement', 'de': 'iOS und WeChat Mini Program in Entwicklung', 'ru': 'iOS и мини-приложение WeChat в разработке', 'hi': 'iOS और WeChat Mini Program पर काम जारी है'}[code],
        'Linux 预览版':m.linuxPreview,
        '宣传片':{'en':'Video','ko':'영상','ja':'動画','hi':'वीडियो','de':'Video','ru':'Видео','fr':'Vidéo'}[code],
        '语言':m.language,'主导航':m.menu,'如何安装':m.install,'常见问题 · 下载、登录与更新':m.download+' · '+d.mac.login+' · '+a.check,
        '返回首页':m.home,'常见问题':'FAQ','F&amp;Q':'FAQ','F&Q · PaperDeck':'FAQ · PaperDeck',
        '选择你的设备':m.choose,'论文投到哪一步，':m.hero1,'一眼就能看清。':m.hero2,
        '选择下载平台':l.unknown,'请启用 JavaScript 以选择下载平台。':'JavaScript · '+l.unknown,
        '选择平台后查看版本和安装说明':p.unknown,'查看安装引导':l.guide,'找不到「仍要打开」？':m.openHelp,
        '小组件交互示例':a.demo,'最小化，显示缩略总览':a.mini,'模拟检查 PaperDeck 更新':l.checks,'检查更新':a.check,
        '全部展开':a.expand,'模拟刷新':a.refresh,'模拟刷新投稿状态':l.refreshList,'按状态筛选':l.filterStatus,
        '按作者身份筛选':l.filterRole,'投稿列表，可滚动':l.list,'重置演示':a.reset,'重置':a.reset,
        '安装引导':l.guide,'请选择安装平台':l.unknown,
        '选择设备':l.select,'把 PaperDeck 装到 Mac':p.mac,'安装 PaperDeck':s.install,'应用程序':s.apps,
        '系统设置':s.settings,'隐私与安全性':s.privacy,'安全性':s.security,'模拟点击仍要打开':s.anyway,
        '仍要打开':s.anyway,'打开 PaperDeck？':s.open+' PaperDeck?','模拟确认打开 PaperDeck':s.open+' PaperDeck',
        '打开':s.open,'首选项':s.prefs,'请填写你的名字':s.author,'账号或邮箱':s.account,'保存并登录':s.save,
        '模拟刷新论文列表':l.refreshList,'会议投稿':r.conferences,'期刊投稿':r.journals,'7 篇':'7','5 篇':'5',
        '共 12 篇 · 点击右上角刷新':r.total+' 12 · '+a.refresh+' ↗','操作演示 · 不会更改设备设置':l.demoOnly,
        '跳至最后一步':a.skip,'选择安装步骤':a.chooseStep,'上一步':a.prev,'下一步':a.next,'安装指南':l.guide,
        '第一作者':r.first,'第二作者':r.second,'通讯作者':r.corresponding,'尾作者':r.last, **d.mini.__dict__,'在投':r.pending,'录用':r.accepted,
        '拒稿':r.rejected,'撤稿':r.withdrawn,'出分':v.scores,'Rebuttal 截止':v.due,'2026 年 10 月':'2026-10',
        '元评审':v.meta,'（时区未注明）':' ('+v.tz+')','筛选':i.filter+' ','，再次点击清除':' · '+i.clear,
        '查看全部投稿':l.list,'待定':v.submitted,'投稿日期　':r.submitted+' ','历史投稿 · 不计入统计':r.history,
        '会议':r.conferences,'更新时间 · ':' · '+i.updated+' · ','共 ':r.total+' ',' 篇':'','刷新中':i.refreshing,
        '正常':i.ok,'最大化，恢复论文表格':a.restore,'全部收起':a.collapse,'期刊':r.journals,'}投稿':'}',
        '编号':'ID','论文标题':r.title,'Average Rating':r.score,'Overall Assessment':r.overall,'状态':r.status,
        '投稿状态':r.status,'会议 · AoE':r.conference+' · AoE','稿件':v.manuscripts,'清除筛选':a.clear,
        '点击左上角还原':i.restore,'滚动查看投稿':i.scroll,'点击论文查看详情':i.tap,'点击分组或数字':i.filter,
        '功能演示':i.demo,'示例数据':i.example,'检查中…':i.checking,'正在模拟检查更新…':i.checking,
        '模拟检查':l.simulation,'已是最新版':i.latest,'新录用 1 篇':i.accepted,'进入外审':i.new,
        '正在刷新示例投稿…':i.refreshing,'已恢复初始示例':i.restored,'已重置':i.restored,
        'Under Review':v.external,'With Editor':v.editor,'Accepted':v.accepted,'模拟点击':l.simulation+' · ',
        '设置':s.setup,'文件资源管理器':s.explorer,'全部提取':s.extract,'下载的 APK':'APK','下载':s.downloads,
        '今天':s.today,'下载完成':s.complete,'要安装此应用吗？':s.installApp,'取消':s.cancel,'安装':m.install,
        '我的投稿':b.submissions,'分享':b.share,'拷贝':b.copy,'添加到主屏幕':b.home,'添加':b.add,
        '作为网页 App 打开':b.asApp,'第 ':l.step+' ',' 步 · ':' · ',' 步 / 共 ':' / ',' 步':'',
        '重新演示':a.tryAgain,'已添加':b.added,'已连接':b.connected,'已更新':i.updated,
        'Apple 芯片与 Intel 通用':p.universal,'便携版 ZIP':p.portable,'通用安装包 · APK':p.apk,'网页 App':p.web,
        'Safari 添加到主屏幕 · 仅手动记录与备份导入':'Safari · '+p.manual,'选择平台':l.unknown,
        '请选择要下载的版本。':p.unknown,'打开 App':a.openApp,
        '打开网页 App ↗':a.openWeb+' ↗','打开 iOS 网页 App':a.openWeb,'Download':m.download,
    }
    t.update(data["widget"])
    t.update(data["cleanupDemo"])
    t.update(data["refreshDemo"])
    t.update(zip(['投稿平台','勾选平台，查看对应的示例稿件。','完成选择'], [d.demoSources.title, d.demoSources.hint, d.demoSources.done]))
    page = page.replace('lang="zh-CN"',f'lang="{code}"').replace('src="/app.js"',f'src="/{code}/app.js"')
    page = re.sub('<title>.*?</title>', '<title>PaperDeck · '+html.escape(m.download)+' · macOS, Windows, Android, Linux</title>',page)
    page = re.sub('<meta name="description".*?>', '<meta name="description" content="'+html.escape(m.lead)+'">',page)
    page = re.sub('<p class="lead">.*?</p>', '<p class="lead">'+html.escape(m.lead)+'</p>',page)
    faq = []
    for key,question in vars(f).items():
        link = ' <a class="see-update" href="#install" data-go="1">'+html.escape(a.show)+'</a>' if key=='macOpen' else ''
        answer = data['faqA'][key]
        if isinstance(answer, list):
            body = '<ul class="release-notes">' + ''.join('<li>'+html.escape(line)+'</li>' for line in answer) + '</ul>'
        else:
            body = '<p>'+html.escape(answer)+link+'</p>'
        faq.append('<details><summary>'+html.escape(question)+'</summary>'+body+'</details>')
    page = re.sub(r'(<div class="faq-list">).*?</div>',lambda z:z[1]+'\n'+'\n'.join(faq)+'\n</div>',page,flags=re.S)
    brief = html.escape(d.macA.unzip+' '+d.macA.gate)
    page = re.sub('<p id="tour-brief">.*?</p>', '<p id="tour-brief">'+brief+'</p>',page)
    steps=[]
    for key in ['unzip','gate','login','refresh']:
        go = f'<p>{l.skipHelp} <a href="#connect" data-go="2">{d.mac.login}</a></p>' if key=='unzip' else ''
        tag = '<li id="connect">' if key=='login' else '<li>'
        steps.append(tag+'<strong>'+html.escape(data['mac'][key])+'</strong><p>'+html.escape(data['macA'][key])+'</p>'+go+'</li>')
    page = re.sub(r'(<ol id="tour-steps"[^>]*>).*?</ol>',lambda z:z[1]+'\n'+'\n'.join(steps)+'\n</ol>',page,flags=re.S)
    js = script.replace("'zh-CN'",'document.documentElement.lang')
    js = js.replace('const part=document.createElement(name);','if(!text) continue; const part=document.createElement(name);')
    for label, symbol in [('稿件','Σ'),('在投','◷'),('录用','✓')]:
        js = js.replace(f'<span>{label}</span>',f'<span data-symbol="{symbol}" title="{label}" aria-label="{label}">{label}</span>')
    for idx,(device,group) in enumerate([('windows','win'),('android','android')]):
        headings = data[group]
        t[re.findall(r"^      title:'(.*?)',",script,re.M)[idx]]=getattr(p,device)
        t[re.findall(r"^      brief:'(.*?)',",script,re.M)[idx]]=' → '.join(headings.values())
    steps = iter((heading, data[g+'A'][k]) for g in ('win','android') for k,heading in data[g].items())
    def row(z):
        heading, body = next(steps)
        return '        ['+json.dumps(heading)+','+json.dumps(body)+",'',"
    js, n = re.subn(r"^        \['[^']*','[^']*','[^']*',",row,js,flags=re.M)
    assert n==6
    if 'contact-box' in page:
        from contact import localize
        page = localize(page, folder, code, root, translate)
    (folder/'index.html').write_text(translate(page,t,code,True))
    (folder/'app.js').write_text(translate(js,t,code))


for code in codes:
    build(code)
