(() => {
  const languages = ['zh','en','ko','ja','hi','ru','de','fr'];
  const key = 'paperdeck.language';
  const match = value => {
    const code = String(value || '').toLowerCase().split(/[-_]/)[0];
    return languages.includes(code) ? code : '';
  };
  const url = new URL(location.href);
  const direct = match(url.pathname.split('/')[1]);
  let saved;
  try { saved = match(localStorage.getItem(key)); } catch {}
  const preferred = match(url.searchParams.get('lang')) || direct || saved ||
    (navigator.languages || [navigator.language]).map(match).find(Boolean) || 'en';
  function go(code, manual) {
    url.pathname = '/' + code + '/';
    url.searchParams.delete('lang');
    if (manual) {
      try { localStorage.setItem(key, code); } catch {}
      const os = document.body.dataset.os;
      if (os) url.searchParams.set('platform', os);
      location.assign(url.href);
    } else location.replace(url.href);
  }
  if (preferred !== (direct || 'zh')) return go(preferred, false);
  addEventListener('DOMContentLoaded', () => {
    const menu = document.getElementById('language');
    const update = () => menu.value = preferred;
    update();
    addEventListener('pageshow', update);
    menu.addEventListener('change', () => go(menu.value, true));
  });
})();
