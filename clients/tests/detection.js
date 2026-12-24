const assert=require('node:assert/strict'), fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const base=process.argv[2]||'site';
const js=fs.readFileSync(path.join(base,'app.js'),'utf8');
const detect=vm.runInNewContext('('+js.slice(js.indexOf('function detectPlatform(')).trim()+')');
let cases=[
 [{userAgent:'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)',maxTouchPoints:0},'mac'],
 [{userAgent:'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)',maxTouchPoints:5},'ios'],
 [{userAgent:'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)'},'ios'],
 [{userAgent:'Mozilla/5.0 (iPad; CPU OS 16_0 like Mac OS X)'},'ios'],
 [{userAgent:'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Gecko/20100101 Firefox/130.0',maxTouchPoints:10},'windows'],
 [{platform:'Win32'},'windows'],
 [{userAgent:'Mozilla/5.0 (Linux; Android 16; Pixel 9 Pro)'},'android'],
 [{userAgentData:{platform:'Android'},platform:'Linux armv8'},'android'],
 [{userAgentData:{platform:'Windows'}},'windows'],
 [{userAgentData:{platform:'macOS'}},'mac'],
 [{userAgent:'Mozilla/5.0 (X11; Linux x86_64)'},''],
 [{platform:'Linux armv8l',userAgentData:{platform:'Chrome OS'}},''],
 [{},'']
];
for(const [device,expected] of cases)assert.equal(detect(device),expected,JSON.stringify(device));
console.log(cases.length+' platform cases passed');
