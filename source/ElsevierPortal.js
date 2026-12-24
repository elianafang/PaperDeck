(() => {
    if (location.origin !== 'https://track.authorhub.elsevier.com') return '';
    const lines = (document.body?.innerText || '').split('\n').map(line => line.trim()).filter(Boolean);
    if (lines.some(line => /article you.re looking for has not been found|submission not found/i.test(line))) {
        return JSON.stringify({ error: 'Elsevier 未找到稿件，追踪链接可能已失效或审稿已结束' });
    }

    const heading = name => lines.findIndex(line => line.toLowerCase() === name.toLowerCase());
    const value = label => {
        const prefix = label.toLowerCase() + ':';
        const index = lines.findIndex(line => line.toLowerCase() === label.toLowerCase() || line.toLowerCase().startsWith(prefix));
        if (index < 0) return null;
        const inline = lines[index].toLowerCase().startsWith(prefix) ? lines[index].slice(prefix.length).trim() : '';
        return inline || lines[index + 1] || null;
    };
    const titleIndex = heading('Article Title');
    const statusIndex = heading('Submission status and date');
    const detailsIndex = heading('Manuscript Details');
    if (heading('Track your submission') < 0 || titleIndex < 0 || statusIndex <= titleIndex || detailsIndex <= statusIndex) return '';

    const activityIndex = heading('Detailed Reviewer Activity');
    const titleEnd = activityIndex > titleIndex && activityIndex < statusIndex ? activityIndex : statusIndex;
    const title = lines.slice(titleIndex + 1, titleEnd).join(' ');
    const statusLines = lines.slice(statusIndex + 1, detailsIndex);
    const lastActivityIndex = statusLines.findIndex(line => /^Last review activity\b|^The meaning of Last review activity/i.test(line));
    const candidates = (lastActivityIndex < 0 ? statusLines : statusLines.slice(0, lastActivityIndex))
        .filter(line => !/^(?:\[?\d+(?:st|nd|rd|th)?\s+revision\]?|(?:original|initial) submission)$/i.test(line));
    const status = candidates[0];
    const number = value('Manuscript number');
    const publication = value('Journal');
    if (!title || !status || !number || !publication) return '';

    return JSON.stringify({ paper: {
        title, status, number, publication,
        firstAuthor: value('First author'), correspondingAuthor: value('Corresponding author'),
        submittedOn: value('Date of submission'),
        reviewsCompleted: value('Reviews completed'),
        reviewsAccepted: value('Review invitations accepted'),
        reviewsInvited: value('Review invitations sent'),
        lastReviewActivity: value('Last review activity')
    }});
})()
