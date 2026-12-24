'use strict';
(() => {
  const status = document.querySelector('#status');
  try {
    const raw = localStorage.getItem('paperdeck.local.v1');
    if (!raw) return;
    const data = JSON.parse(raw);
    if (!Array.isArray(data.papers)) throw new Error();
    status.textContent = '本机有 '+data.papers.length+' 条投稿记录。';
    document.querySelector('section').hidden = false;
    document.querySelector('#backup').onclick = () => {
      const link = document.createElement('a');
      link.href = URL.createObjectURL(new Blob([raw], {type:'application/json'}));
      link.download = 'PaperDeck-backup.json';
      document.body.append(link);
      link.click();
      link.remove();
      setTimeout(() => URL.revokeObjectURL(link.href), 60000);
    };
  } catch {
    status.textContent = '暂时无法读取本机备份。请保留网站数据，并尝试从原设备上的旧版导出。';
  }
})();
