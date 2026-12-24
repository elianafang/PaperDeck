'use strict';
// Configure your own Web3Forms public form ID to enable submissions.
const publicFormId='';
const form=document.querySelector('form'),body=document.querySelector('#body'),reply=document.querySelector('#reply');
const send=form.querySelector('button'),statusLine=form.querySelector('strong'),count=form.querySelector('output');
let sending=false;
function draw(){
  count.value=body.value.length+' / 2000';
  send.disabled=sending||!body.value.trim();
  send.textContent=sending?'发送中…':'提交反馈';
  body.readOnly=reply.readOnly=sending;
}
form.oninput=()=>{statusLine.textContent='';draw();};
form.onsubmit=async e=>{
  e.preventDefault();
  if(sending||!body.value.trim())return;
  if(!publicFormId){statusLine.textContent='当前部署未配置反馈表单。';return;}
  sending=true;draw();statusLine.textContent='';statusLine.className='';
  const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),25000);
  try{
    const response=await fetch('https://api.web3forms.com/submit',{
      method:'POST',credentials:'omit',redirect:'error',signal:controller.signal,
      headers:{'Content-Type':'application/json',Accept:'application/json'},
      body:JSON.stringify({access_key:publicFormId,subject:'PaperDeck · 软件反馈',
        from_name:'PaperDeck Feedback',message:body.value.trim(),contact:reply.value.trim()||'未填写'})
    });
    if(response.status===429){statusLine.textContent='发送过于频繁，请稍后重试。';return;}
    if(!response.ok||(await response.json()).success!==true)throw Error();
    form.reset();statusLine.className='ok';statusLine.textContent='已提交，谢谢你的反馈！';
  }catch{statusLine.textContent='未确认发送成功，内容已保留，请重试。';}
  finally{clearTimeout(timer);sending=false;draw();}
};
draw();
