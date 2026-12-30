import struct, sys, shutil, pathlib
P=pathlib.Path
root=P(__file__).resolve().parents[1]
system=sys.argv[1]
assert system in ('windows','android','ios','web','linux')
out=P(sys.argv[2])
if system=='web' and out.resolve()==(root.parent/'site/app').resolve():
    sys.exit('The public web app has been retired. Use a separate test folder.')
out.mkdir(exist_ok=True,parents=True)
ui=out if system=='web' else out/'ui'
ui.mkdir(exist_ok=True)
for filename in ['index.html','model.js','deck.css','deck.js','icon.png','touch.png','large.png','app.webmanifest','sw.js']:
    if system!='web' and filename in ('large.png','sw.js','app.webmanifest'):continue
    shutil.copyfile(root/'shared'/filename,ui/filename)
if system=='web':sys.exit()
html=ui/'index.html'
html.write_text(html.read_text().replace('data-platform="web"',f'data-platform="{system}"').replace('<link rel="manifest" href="app.webmanifest">',''))
reader=(root/'tools/reader.in.js').read_text()
for name in ['OpenReview','Elsevier','IEEE','Springer','Publisher']:
    reader=reader.replace('/*'+name+'*/',(root.parent/'source'/(name+'Portal.js')).read_text().strip().rstrip(';'))
(out/'reader.js').write_text(reader)
# Keep the portable official-page adapter in lockstep with the Mac form.
mac=(root.parent/'source/ElsevierQuery.swift').read_text()
def mac_js(signature):
    return mac.split(signature,1)[1].split('#"""',1)[1].split('"""#',1)[0].strip()
query=(root/'tools/elsevier-step.in.js').read_text()
probe=mac_js('static func probe(reader:').replace(r'\#(reader)',(root.parent/'source/ElsevierPortal.js').read_text().strip().rstrip(';'))
assert "const result = (" in probe
query=query.replace('/*MAC_PROBE*/',probe).replace('/*MAC_SUBMIT*/',mac_js('static let submit ='))
for name in ('terms','privacy'):
    query=query.replace('/*MAC_'+name.upper()+'*/',mac.split('static let '+name+' = ')[1].splitlines()[0])
(out/'elsevier-step.js').write_text(query)
# Existing Windows updaters accept a fixed set of asset paths.
with (ui/'deck.js').open('a',encoding='utf-8') as bundle:
    bundle.write('\n;\n'+(root/'shared/elsevier.js').read_text()+'\n')
if system=='ios':
    shutil.copyfile(root/'ios/auto-read.in.js',out/'ready.js')
if system in ('windows','android','linux'):
    reader=reader.replace('    /*NativePortals*/',(root/'tools/conferences.in.js').read_text())
    for key,filename in [('CMT','CMTPortal'),('Publishing','IEEEPublishing')]:
        reader=reader.replace('/*'+key+'*/',(root.parent/'source'/(filename+'.js')).read_text().strip().rstrip(';'))
    (out/'reader.js').write_text(reader)
if system=='windows':
    png=(root/'shared/icon.png').read_bytes()
    (out.parent/'logo.ico').write_bytes(struct.pack('<HHHBBBBHHII',0,1,1,192,192,0,0,1,32,len(png),22)+png)

if system in ('windows','android','linux'):
    from add_auto import add
    add(root,ui,out,system)
