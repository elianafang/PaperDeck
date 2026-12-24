// Pass the local miniprogram-ci 2.1.31 dist/modules/fullcompiler/trans/wcc directory.
const path=require('path'),fs=require('fs'),vm=require('vm'),assert=require('node:assert/strict');
const root=path.resolve(__dirname,'../wechat/mini');
(async()=>{
 const config=require(root+'/app.json');
 for(const name of ['app','model','store',...config.pages])new vm.Script(fs.readFileSync(path.join(root,name+'.js'),'utf8'));
 for(const [compiler,ext] of [['wcc','wxml'],['wcsc','wxss']]){
  const compile=require(path.resolve(process.argv[2],'lib',compiler));
  const files=config.pages.map(p=>'./'+p+'.'+ext);
  const output=await compile({files,pageCount:files.length,cwd:root});
  assert(output&&JSON.stringify(output).length>100);
  console.log('PASS WeChat '+compiler, files.length,'pages', JSON.stringify(output).length,'bytes');
 }
})().catch(e=>{console.error(e.message.slice(0,450));process.exitCode=1})
