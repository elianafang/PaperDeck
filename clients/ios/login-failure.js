// Runs in the isolated WebKit world. Return a category only, never page text.
// A recovery link may appear next to a real error. Never discard the entire
// page just because it includes "Unable to sign in?".
(() => {
    if (/account (?:is |has been )?locked\b/.test(text)) return 'locked';
    if (/incorrect (?:email|password|username)|invalid (?:credentials|username|password|email|user name)|password is incorrect|wrong password|password combination.{0,50}does not match|username or password (?:is|are) (?:incorrect|invalid)/.test(text)) return 'denied';
    if (/authentication failed|sign in unsuccessful/.test(text)) return 'failed';
    const phrase = /\bunable to sign in\b/i;
    if (!phrase.test(text)) return '';
    // Ignore standalone help questions and visible help controls only.
    const help = /^unable to sign in\s*[?？]?$/i;
    const normalize = s => (s || '').replace(/\s+/g,' ').trim();
    const lines = text.split(/\r?\n/).map(normalize);
    const controls = [...document.querySelectorAll('a,button,[role="link"],[role="button"]')]
        .filter(el => el.getClientRects().length && help.test(normalize(el.innerText)) &&
            !el.closest('[role="alert"],[aria-live="assertive"]'));
    let remaining = lines.join('\n').replace(/\bunable to sign in\s*[?？]/gi, '');
    for (const el of controls) {
        const label = normalize(el.innerText).toLowerCase();
        if (!/[?？]$/.test(label)) remaining = remaining.replace(label, '');
    }
    return phrase.test(remaining) ? 'failed' : '';
})()
