"""Package native-only automation. Reuse the exact credential guards from the Mac client."""
from pathlib import Path
import os,re,json

def phone_assets(root,ui,target):
    # Include the same compact header and font controls in both mobile WebViews.
    for ext in ('css','js'):
        file=ui/(target+'.'+ext)
        code=(root/'shared'/('phone.'+ext)).read_text()
        file.write_text(code+'\n'+file.read_text())
    for name in ('deck.css',target+'.css'):
        style=ui/name
        css=re.sub(r'(font(?:-size)?:)\s*([0-9.]+)px',lambda m:m[1]+'calc('+m[2]+'px * var(--text-scale, 1))',style.read_text())
        style.write_text(css)

def add(root,ui,out,system):
    auto=root/'auto'
    version=os.environ.get('PD_VERSION','1.2.29')
    page=ui/'index.html'
    page.write_text(page.read_text().replace('</head>','<link rel="stylesheet" href="automation.css"><script defer src="automation.js"></script></head>'))
    log=json.loads((root.parent/'source/release-notes.json').read_text())
    assert log['version']==version
    for filename in ('automation.js','automation.css'):
        (ui/filename).write_text((auto/filename).read_text().replace('__VERSION__',version).replace('/*RELEASE_LOG*/null',json.dumps(log,ensure_ascii=False)))
    for ext in ('js','css'):
        file=ui/('automation.'+ext)
        file.write_text(file.read_text()+'\n'+(root/('windows' if system=='linux' else system)/('layout.'+ext)).read_text())
    script=ui/'automation.js'
    removal=(root/'windows/removal.js').read_text()
    script.write_text(removal+'\n'+script.read_text())
    if system=='android':
        phone_assets(root,ui,'automation')
    else:
        css=ui/'automation.css'
        sizing=(root/'shared/phone.js').read_text().split('// Keep the original controls')[0]
        script.write_text('\n'.join([sizing,script.read_text()]))
        styles=(root/'shared/phone.css').read_text().splitlines()
        css.write_text(css.read_text()+'\n'+'\n'.join(x for x in styles if x.startswith('.text-size-')))
        for style in [ui/'deck.css',css]:
            style.write_text(re.sub(r'(font(?:-size)?:)\s*([0-9.]+)px',lambda m:m[1]+'calc('+m[2]+'px * var(--text-scale, 1))',style.read_text()))
    if system=='linux':
        css.write_text(css.read_text()+'\n.provider-actions [data-login-name]{white-space:normal;overflow-wrap:anywhere;text-align:left}.provider-actions [data-login-name] strong{color:var(--pink)}.provider-actions [data-login-name] small{display:block;margin-top:4px;color:var(--muted)}\n')
        script.write_text((root/'linux/desktop.js').read_text()+'\n'+script.read_text())
    login_scripts(root,out)
    (out/'update-public.pem').write_bytes((root/'tools/update-public.pem').read_bytes())

def login_scripts(root,out):
    auto=root/'auto'
    swift=(root.parent/'source/PortalLogin.swift').read_text()
    classify=swift.split('static let classify = #"""')[1].split('"""#')[0]
    validate=swift.split('static let validate = #"""')[1].split('static let fill =')[0].split('"""#')
    validate=validate[0]+classify+validate[1].split('#"""')[1]
    fill=swift.split('static let fill = #"""')[1].split('"""#')[0]
    for part in ('probe','fill'):
        js=(auto/(part+'.in.js')).read_text().replace('/*CLASSIFY*/',classify).replace('/*VALIDATE*/',validate).replace('/*FILL*/',fill)
        (out/(part+'.js')).write_text(js)
