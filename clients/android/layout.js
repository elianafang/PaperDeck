(()=>{
 const size=phoneTextSize();
 $('more').addEventListener('click',()=>$('settings').prepend(size.control()));
 pinDashboard($('refresh-now'));
})();
