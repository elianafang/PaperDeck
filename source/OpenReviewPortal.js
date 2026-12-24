if (location.origin !== 'https://openreview.net') {
    return JSON.stringify({ error: 'OpenReview 会话已离开官方网站' });
}

class ReadError extends Error {}

const field = (content, name) => content?.[name]?.value;
const read = async (path, query) => {
    const url = new URL(path, 'https://api2.openreview.net');
    url.search = new URLSearchParams(query);
    let response;
    try {
        response = await fetch(url, {
            credentials: 'include',
            redirect: 'error',
            signal: AbortSignal.timeout(20_000),
        });
    } catch {
        throw new ReadError('OpenReview 官方接口连接超时或中断');
    }
    if (response.status === 429) throw new ReadError('rate-limited:' + (response.headers.get('Retry-After') || ''));
    if (!response.ok) throw new ReadError('OpenReview 官方接口返回 HTTP ' + response.status);
    return response.json();
};

const ownProfileID = () => {
    const cookieName = 'openreview.user=';
    const cookie = document.cookie.split(';').map(item => item.trim())
        .find(item => item.startsWith(cookieName));
    try {
        const id = JSON.parse(decodeURIComponent(cookie?.slice(cookieName.length))).profile?.id;
        return typeof id === 'string' && id.startsWith('~') ? id : null;
    } catch {
        return null;
    }
};

const byInvitation = (notes, name) => notes.filter(note =>
    note.invitations?.some(invitation => invitation.endsWith('/-/' + name)));

function readStatus(note, settings, replies) {
    const venueID = field(note.content, 'venueid');
    if (venueID && venueID === field(settings, 'withdrawn_venue_id')) return 'withdrawn';
    if (venueID && venueID === field(settings, 'desk_rejected_venue_id')) return 'deskRejected';

    const decisionName = field(settings, 'decision_name') || 'Decision';
    const decision = byInvitation(replies, decisionName).at(-1);
    if (decision) {
        const label = field(decision.content, 'decision');
        if (typeof label === 'string' && /^accept/i.test(label.trim())) return 'accepted';
        if (typeof label === 'string' && /reject/i.test(label)) return 'rejected';
        throw new ReadError('投稿 #' + note.number + ' 的正式决定无法识别');
    }

    if (venueID && venueID === field(settings, 'rejected_venue_id')) return 'rejected';
    if (venueID && venueID === field(settings, 'accepted_venue_id')) return 'accepted';
    return 'pending';
}

function averageRating(reviews, configuration) {
    const entries = Array.isArray(configuration) ? configuration : [configuration];
    const rating = entries.find(entry => {
        const name = typeof entry === 'string' ? entry : Object.keys(entry ?? {})[0];
        return /^(rating|overall_assessment|preliminary_recommendation)$/i.test(name ?? '');
    });
    const fields = typeof rating === 'string' ? [rating] : Object.values(rating ?? {})[0] ?? [];
    const scores = reviews.flatMap(review => {
        const value = fields.map(name => field(review.content, name)).find(item => item != null);
        const score = String(value ?? '').match(/^\s*([+-]?\d+(?:\.\d+)?)(?=$|\s|:)/)?.[1];
        return score === undefined ? [] : [Number(score)];
    });
    return scores.length ? (scores.reduce((sum, score) => sum + score, 0) / scores.length).toFixed(2) : null;
}

function overallAssessments(replies, settings, number) {
    const metaReviews = byInvitation(replies, field(settings, 'meta_review_name') || 'Meta_Review');
    return metaReviews.flatMap(review => {
        const value = field(review.content, 'overall_assessment');
        if (value == null) return [];
        const score = String(value).match(/^\s*(\d+(?:\.\d+)?)(?=\s|=|:|$)/)?.[1];
        if (score === undefined || Number(score) < 1 || Number(score) > 5) {
            throw new ReadError('投稿 #' + number + ' 的元评审 Overall Assessment 无法识别');
        }
        return [score];
    });
}

try {
    const profileID = ownProfileID();
    if (!profileID) throw new ReadError('OpenReview 已登录网页中未找到当前账号');

    const group = (await read('/groups', { id: consoleID })).groups?.[0];
    if (!group?.domain) throw new ReadError('OpenReview 未返回作者控制台的会议信息');
    const domain = (await read('/groups', { id: group.domain })).groups?.[0];
    const settings = domain?.content;
    const invitation = field(settings, 'submission_id');
    if (!invitation) throw new ReadError('OpenReview 未返回会议投稿类型');

    const limit = 200;
    const papers = [];
    const seen = new Set();
    let verifiedEmpty = false;
    for (let offset = 0; ; offset += limit) {
        const batch = await read('/notes', {
            'content.authorids': profileID,
            details: 'directReplies',
            domain: group.domain,
            invitation,
            sort: 'number:asc',
            limit,
            offset,
        });
        if (!Array.isArray(batch.notes)) throw new ReadError('OpenReview 接口未返回投稿列表');
        if (offset === 0 && batch.notes.length === 0 && batch.count === 0) verifiedEmpty = true;
        for (const note of batch.notes) {
            const title = field(note.content, 'title');
            if (!note.id || note.id !== note.forum || seen.has(note.id) ||
                !Number.isInteger(note.number) || typeof title !== 'string' || !title.trim()) {
                throw new ReadError('OpenReview 接口中的投稿记录无法识别');
            }
            seen.add(note.id);
            const replies = note.details?.directReplies ?? [];
            const reviews = byInvitation(replies, field(settings, 'review_name') || 'Official_Review');
            const authors = field(note.content, 'authors');
            const authorIDs = field(note.content, 'authorids');
            const authorNames = Array.isArray(authors) ? authors.map((author, index) => {
                const id = Array.isArray(authorIDs) ? authorIDs[index] : author?.username;

                const name = typeof author === 'string' ? author : author?.fullname;
                if (typeof name === 'string' && name.trim()) return name;
                return typeof id === 'string' && id.startsWith('~') ? id : '';
            }) : null;
            const correspondingFields = ['corresponding_author', 'corresponding_authors', 'corresponding_author_names'];
            const corresponding = correspondingFields.flatMap(name => field(note.content, name) ?? [])
                .filter(value => typeof value === 'string' && value.trim());
            papers.push({
                number: String(note.number), title: title.trim(),
                submittedAt: Number.isFinite(note.cdate) && note.cdate > 0 ? note.cdate / 1000 : null,
                status: readStatus(note, settings, replies), reviews: reviews.length,
                averageRating: averageRating(reviews, field(settings, 'review_rating')),
                overallAssessments: consoleID.startsWith('aclweb.org/ACL/ARR/') ?
                    overallAssessments(replies, settings, note.number) : null,
                authors: authorNames,
                correspondingAuthors: corresponding.length ?
                    corresponding.flatMap(name => [name, ...name.split(/[;\n,]+/)]) : null,
            });
        }
        if (batch.notes.length < limit || (Number.isInteger(batch.count) && papers.length >= batch.count)) break;
    }
    return JSON.stringify({ papers, verifiedEmpty });
} catch (error) {
    return JSON.stringify({ error: error instanceof ReadError ? error.message : 'OpenReview 官方接口返回了无法识别的数据' });
}
