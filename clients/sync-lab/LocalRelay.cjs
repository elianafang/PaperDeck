// In-memory fixture. No listening socket, account, external URL or persistent backend.
const {timingSafeEqual}=require('node:crypto');
const matches=(actual,expected)=>typeof actual==='string'&&Buffer.byteLength(actual)===Buffer.byteLength(expected)&&timingSafeEqual(Buffer.from(actual),Buffer.from(expected));
module.exports=function relay(channel,read,write){
  let box=null,rev=0,active=true;
  function auth(id,token,expected){
    if(!active||id!==channel||!matches(token,expected))throw Error('unauthorized');
  }
  return {
    put(token,{channel,revision,expires,sealed}){
      auth(channel,token,write);
      if(!Number.isSafeInteger(revision)||revision<=rev||!Number.isSafeInteger(expires)||expires*1000<=Date.now()||
        typeof sealed!=='string'||sealed.length>1200000)throw Error('invalid');
      box={channel,revision,expires,sealed};rev=revision;
    },
    get(id,token,now=Date.now()){
      auth(id,token,read);
      if(box&&box.expires*1000<=now)box=null;
      return box?{...box}:null;
    },
    revoke(id,token){auth(id,token,write);active=false;box=null}
  };
};
