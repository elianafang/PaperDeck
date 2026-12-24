import {gcm} from '@noble/ciphers/aes.js';
const utf8=bytes=>{
  let text='';
  for(let i=0;i<bytes.length;i+=4096)
    text+=String.fromCharCode(...bytes.subarray(i,i+4096));
  return decodeURIComponent(escape(text));
};
// Adapter injection is for the offline test. A future service must be explicitly configured and approved.
export function pull(pair,packet,previousRevision,decode,now=Date.now()){
  if(!packet || packet.channel!==pair.channel || !/^[0-9a-f-]{36}$/.test(pair.channel) ||
      !Number.isSafeInteger(packet.revision)||packet.revision<=previousRevision||
      !Number.isSafeInteger(packet.expires)||packet.expires*1000<=now||
      typeof packet.sealed!=='string'||packet.sealed.length>1200000)throw Error('同步数据过期或无效');
  const secret=new Uint8Array(decode(pair.key)),bytes=new Uint8Array(decode(packet.sealed));
  try{
    if(secret.length!==32 || bytes.length<=28)throw Error('配对无效');
    const aad=Uint8Array.from(('paperdeck.v1|'+pair.channel+'|'+packet.revision+'|'+packet.expires).split('').map(c=>c.charCodeAt(0)));
    const clear=gcm(secret,bytes.subarray(0,12),aad).decrypt(bytes.subarray(12));
    try{return utf8(clear)}finally{clear.fill(0)}
  }finally{secret.fill(0)}
}
