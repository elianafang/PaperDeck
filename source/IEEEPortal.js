(() => {
    const visible = element => element.getClientRects().length > 0;
    const clean = text => text.replace(/\s+/g, ' ').trim();
    const lines = element => (element.innerText || '').split('\n').map(clean).filter(Boolean);
    const region = document.body;
    if (!region) return '';
    const notice = region.querySelector('[role="alert"],.error-message')?.innerText || '';
    const rateText = notice + '\n' + (region.innerText || '').slice(0, 600);
    if (/^\s*(?:429\b|too many requests\b|rate limit exceeded\b|访问次数过多|请求过于频繁)/im.test(rateText)) return 'rate-limited';
    const parts = element => {
        const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
        const result = [];
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            if (!node.parentElement || !visible(node.parentElement)) continue;
            const text = clean(node.textContent || '');
            if (text) result.push(text);
        }
        return result;
    };
    const headings = [...region.querySelectorAll('h1, h2, h3, [role="heading"]')].filter(visible);
    if (headings.some(element => /^Submission Overview$/i.test(clean(element.innerText || '')))) {
        const authors = headings.find(element => /^Authors$/i.test(clean(element.innerText || '')));
        if (!authors) return '';
        const nextHeading = headings[headings.indexOf(authors) + 1];
        const table = [...region.querySelectorAll('table, [role="table"]')].find(element =>
            visible(element) && (authors.compareDocumentPosition(element) & Node.DOCUMENT_POSITION_FOLLOWING) &&
            (!nextHeading || (element.compareDocumentPosition(nextHeading) & Node.DOCUMENT_POSITION_FOLLOWING)));
        if (!table) return '';
        const rows = [...table.querySelectorAll('tr, [role="row"]')]
            .map(row => [...row.querySelectorAll('td, [role="cell"]')]).filter(cells => cells.length >= 4);
        const names = rows.map(cells => {
            const fields = lines(cells[1]).map(line => line.replace(/^Name\s*:\s*/i, ''));
            const name = fields.find(line => line && !/^(Name|:|Corresponding Author|Submitting Author)$/i.test(line));
            return {
                name: (name || '').replace(/\s+[0-9]+(?:\s*,\s*[0-9]+)*$/, ''),
                corresponding: /\bCorresponding Author\b/i.test(cells[1].innerText || '')
            };
        });
        return names.length && names.every(author => author.name) ? JSON.stringify(names) : '';
    }
    const heading = headings.find(element => /^My Submissions$/i.test(clean(element.innerText || '')));
    if (!heading) return '';

    // WebKit polls this reader. Change at most one
    // control per pass, then reacquire the controls after the page re-renders.
    const filters = [
        ['Publication', 'All Publications', '期刊'],
        ['Submission Status', 'All Submission Statuses', '投稿状态'],
        ['Author Role', 'All Author Roles', '作者角色']
    ];
    const stateKey = Symbol.for('paperdeck.ieee.filters');
    const state = document[stateKey] ||= {attempts: [0, 0, 0], lastAction: 0};
    const now = Date.now();
    const same = (a, b) => clean(a || '').toLowerCase() === b.toLowerCase();
    const controls = [...region.querySelectorAll('select, [role="combobox"]')].filter(visible);
    const labelled = (box, name) => {
        const ids = (box.getAttribute('aria-labelledby') || '').split(/\s+/);
        return same(box.getAttribute('aria-label'), name) ||
            ids.some(id => id && same(document.getElementById(id)?.textContent, name)) ||
            [...(box.labels || [])].some(label => same(label.innerText, name));
    };
    function control(name) {
        const matches = controls.filter(box => labelled(box, name));
        if (matches.length) return matches.length === 1 ? matches[0] : null;
        // Some comboboxes have a separate visible caption without a label ID.
        const candidates = controls.filter(box => {
            for (let el = box.parentElement; el && el !== region; el = el.parentElement) {
                if (controls.some(other => other !== box && el.contains(other))) break;
                if (lines(el).some(text => same(text, name))) return true;
            }
            return false;
        });
        return candidates.length === 1 ? candidates[0] : null;
    }
    function selected(box, target) {
        if (box.tagName === 'SELECT') return same(box.selectedOptions[0]?.textContent, target);
        if (box.getAttribute('aria-expanded') === 'true') return false;
        if (box.getAttribute('aria-valuetext')) return same(box.getAttribute('aria-valuetext'), target);
        if (box.value) return same(box.value, target);
        // The selected text in React Select is a sibling of the input. Never
        // count text from a closed menu, a live announcement or another filter.
        for (let el = box; el && el !== region; el = el.parentElement) {
            if (controls.some(other => other !== box && el.contains(other))) break;
            const value = el.querySelector('[class*="singleValue"],[class*="single-value"]');
            if (value && visible(value)) return same(value.innerText, target);
            const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
            for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                if (same(node.textContent, target) && visible(node.parentElement) &&
                    !node.parentElement.closest('[role="listbox"],[role="option"],[aria-live],option,[aria-hidden="true"]')) return true;
            }
        }
        return false;
    }
    function choose(box, target, attempt) {
        if (box.disabled || box.getAttribute('aria-disabled') === 'true') return;
        if (box.tagName === 'SELECT') {
            const option = [...box.options].find(item => !item.disabled && same(item.textContent, target));
            if (!option) return;
            box.selectedIndex = option.index;
            for (const event of ['input','change']) box.dispatchEvent(new Event(event, {bubbles:true}));
            return;
        }
        const owners = (box.getAttribute('aria-controls') || box.getAttribute('aria-owns') || '').split(/\s+/);
        let menu = owners.map(id => id && document.getElementById(id)).find(el => el && visible(el));
        if (!menu && box.getAttribute('aria-expanded') === 'true') {
            const menus = [...region.querySelectorAll('[role="listbox"]')].filter(visible);
            if (menus.length === 1) menu = menus[0];
        }
        if (menu) {
            const options = [...menu.querySelectorAll('[role="option"],[id*="-option-"],li')];
            const option = options.find(item => visible(item) && same(item.innerText, target) &&
                !item.disabled && item.getAttribute('aria-disabled') !== 'true');
            if (option) {
                option.dispatchEvent(new MouseEvent('mousedown', {bubbles:true,cancelable:true,button:0}));
                if (option.isConnected) option.click();
            }
        } else if (box.getAttribute('aria-expanded') !== 'true') {
            box.focus({preventScroll:true});
            if (attempt % 2 === 0) {
                box.dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowDown',code:'ArrowDown',bubbles:true,cancelable:true}));
            } else {
                box.dispatchEvent(new MouseEvent('mousedown', {bubbles:true,cancelable:true,button:0}));
                if (box.getAttribute('aria-expanded') !== 'true') box.click();
            }
        }
    }
    const loading = [...region.querySelectorAll('[aria-busy="true"],[role="progressbar"]')].some(visible);
    if (loading) { state.sample = null; return ''; }
    for (const [index, [name, target, label]] of filters.entries()) {
        const box = control(name);
        if (box && selected(box, target)) continue;
        state.sample = null;
        if (box && now - state.lastAction >= 350 && state.attempts[index] < 10) {
            state.lastAction = now;
            choose(box, target, state.attempts[index]++);
        }
        return 'filtered:' + label;
    }
    // Ignore stale cards still on screen while IEEE fetches the unfiltered list.
    function stable(json) {
        if (state.sample !== json) {
            state.sample = json;
            state.since = now;
            return '';
        }
        return now - state.since >= (state.lastAction ? 2000 : 850) ? json : '';
    }

    const value = (values, label) => {
        const index = values.findIndex(line => label.test(line));
        if (index < 0) return '';
        return values[index].replace(label, '').trim() || values.slice(index + 1).find(line => line !== ':') || '';
    };
    const idLabel = /^(?:Manuscript|Submission) ID(?:\s*:\s*|$)/i;
    const statusLabel = /^Submission Status(?:\s*:\s*|$)/i;
    // Only an explicit submission date can order resubmissions. Never use the update date.
    function submittedAt(values) {
        const date = value(values, /^(?:Submission Date|Date Submitted|Submitted (?:On|Date)|Original Submission Date)(?:\s*:\s*|$)/i);
        if (!/^(?:\d{4}-\d\d-\d\d|\d{1,2}\s+[a-z]{3,9}\s+\d{4}|[a-z]{3,9}\s+\d{1,2},?\s+\d{4})$/i.test(date)) return null;
        const timestamp = Date.parse(date + (date.includes('-') ? 'T00:00:00Z' : ' 00:00:00 UTC'));
        return Number.isFinite(timestamp) ? timestamp / 1000 : null;
    }
    const rows = new Map();
    // WebKit can lay out labels and values on one line at wider viewport sizes.
    // Read the separate text nodes of each submission list item in that case.
    for (const card of region.querySelectorAll('li, [role="listitem"]')) {
        const heading = card.querySelector('h2,h3,h4,[role="heading"]');
        if (!heading || !visible(heading)) continue;
        const title = clean(heading.innerText || '');
        const values = parts(card);
        if (values.filter(line => statusLabel.test(line)).length !== 1) continue;
        const number = value(values,idLabel);
        const status = value(values,statusLabel);
        if (!number || !title || !status || /^draft\b/i.test(status)) continue;
        const overview = [...card.querySelectorAll('a[href]')].find(link =>
            /submission overview/i.test(link.innerText || link.getAttribute('aria-label') || ''));
        const publication = values[0] !== title ? values[0] : '';
        rows.set(number, {number, title, status, publication, submittedAt: submittedAt(values), overview: overview?.href || null});
    }
    const walker = document.createTreeWalker(region, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        if (!statusLabel.test(clean(node.textContent)) || !visible(node.parentElement)) continue;
        for (let card = node.parentElement; card && card !== region; card = card.parentElement) {
            const values = parts(card);
            if (values.filter(line => statusLabel.test(line)).length > 1) break;
            const number = value(values, idLabel);
            const status = value(values, statusLabel);
            if (!number || !status) continue;
            const title = [...card.querySelectorAll('h2, h3, [role="heading"]')].filter(visible)
                .map(element => clean(element.innerText || '')).find(text => text && values.join(' ').includes(text));
            const overview = [...card.querySelectorAll('a[href]')].find(link =>
                /submission overview/i.test(link.innerText || link.getAttribute('aria-label') || ''));
            if (!title) continue;
            // A submitted author card provides a manuscript ID and status. Drafts have not been submitted.
            if (!/^draft\b/i.test(status)) {
                const publication = values[0] !== title ? values[0] : '';
                rows.set(number, { number, title, status, publication, submittedAt: submittedAt(values), overview: overview?.href || null });
            }
            break;
        }
    }
    const expected = [...region.querySelectorAll('a[href*="/submission/submissionBoard/"]')]
        .filter(link => visible(link) && /submission overview/i.test(link.innerText || ''));
    // A paper can already be Submitted while the journal is assigning an ID.
    // Use its own submission board until the permanent number arrives.
    const covered = new Set([...rows.values()].map(row => row.overview).filter(Boolean));
    for (const link of expected) {
        if (covered.has(link.href)) continue;
        const url = new URL(link.href);
        const id = url.pathname.match(/^\/submission\/submissionBoard\/([a-zA-Z0-9_-]+)\//)?.[1];
        if (!id || url.origin !== 'https://ieee.submission.researchexchange.com' || url.username || url.password) continue;
        for (let card=link.parentElement; card && card!==region; card=card.parentElement) {
            const values=parts(card);
            const fields=values.filter(line=>statusLabel.test(line)).length;
            if (fields>1 || values.some(line=>idLabel.test(line))) break;
            if (fields!==1) continue;
            const status=value(values,statusLabel);
            const heading=[...card.querySelectorAll('h2,h3,h4,[role="heading"]')].find(visible);
            const title=clean(heading?.innerText || '');
            if (!title || !/^submitted$/i.test(status)) continue;
            const number='pending:'+id;
            const publication=values[0]!==title ? values[0] : '';
            rows.set(number,{number,title,status,publication,submittedAt:submittedAt(values),overview:link.href});
            covered.add(link.href);
            break;
        }
    }
    if (expected.length > rows.size) { state.sample = null; return ''; }
    if (rows.size) return stable(JSON.stringify([...rows.values()]));
    const empty = lines(region).some(line => /^(?:You have no submissions|You haven['’]t submitted any manuscripts yet|No submissions to display)\.?$/i.test(line));
    if (empty) return stable('[]');
    state.sample = null;
    return '';
})()
