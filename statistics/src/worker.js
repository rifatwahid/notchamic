// Counts the copies of Notchamic whose users agreed to share statistics, and shows the sums to the maintainer.
//
//   POST /count   one Mac, once a day: {"app":"1.0.4","macos":"27.3","chip":"apple","screen":"island","firstThisMonth":true}
//   GET  /        the statistics page, behind a password
//
// Each report is added to the sums right away and then forgotten. Nothing about a single Mac is kept: no ID, no IP
// address, no time. The app says itself if it is the first report of the month, so nobody has to be recognized.

import page from './page.html';

const RULES = {
    app: /^\d{1,2}(\.\d{1,2}){1,2}$/,
    macos: /^\d{2}(\.\d{1,2})?$/,
    chip: /^(apple|intel)$/,
    screen: /^(notch|island|none)$/,
};
const MAX_BYTES = 300;

export default {
    async fetch(request, env) {
        const { pathname, protocol, hostname } = new URL(request.url);
        // The password and the reports only travel encrypted. Localhost is for testing.
        if (protocol !== 'https:' && hostname !== 'localhost') {
            return request.method === 'GET' ? reply(301, { Location: `https://${hostname}${pathname}` }) : reply(403);
        }
        if (pathname === '/count') return request.method === 'POST' ? count(request, env) : reply(405);
        if (pathname === '/') return request.method === 'GET' ? show(request, env) : reply(405);
        return reply(404);
    },
};

const reply = (status, headers = {}) => new Response(null, { status, headers: { 'Cache-Control': 'no-store', ...headers } });

// Too many requests from one address. Cloudflare counts them for a minute and does not store the address.
async function isBusy(request, env, purpose) {
    const { success } = await env.LIMIT.limit({ key: `${purpose} ${request.headers.get('CF-Connecting-IP') ?? ''}` });
    return !success;
}

// MARK: counting

function readReport(text) {
    let report;
    try { report = JSON.parse(text); } catch { return null; }
    if (report === null || typeof report !== 'object' || Array.isArray(report)) return null;
    if (Object.keys(report).length !== 5 || typeof report.firstThisMonth !== 'boolean') return null;
    for (const [name, rule] of Object.entries(RULES)) {
        if (typeof report[name] !== 'string' || !rule.test(report[name])) return null;
    }
    return report;
}

async function count(request, env) {
    if (Number(request.headers.get('Content-Length') ?? MAX_BYTES + 1) > MAX_BYTES) return reply(413);
    if (await isBusy(request, env, 'count')) return reply(429);
    const text = await request.text();
    const report = text.length <= MAX_BYTES ? readReport(text) : null;
    if (!report) return reply(400);

    const day = new Date().toISOString().slice(0, 10);
    const periods = report.firstThisMonth ? [day, day.slice(0, 7)] : [day];
    const add = env.DB.prepare('INSERT INTO counts VALUES (?, ?, ?, 1) ON CONFLICT DO UPDATE SET n = n + 1');
    await env.DB.batch(periods.flatMap(period => [
        add.bind(period, 'users', ''),
        ...Object.keys(RULES).map(name => add.bind(period, name, report[name])),
    ]));
    return reply(204);
}

// MARK: the page

async function isMaintainer(request, env) {
    const [scheme, code] = (request.headers.get('Authorization') ?? '').split(' ');
    if (scheme !== 'Basic' || !code) return false;
    let given;
    try { given = atob(code); } catch { return false; }
    given = given.slice(given.indexOf(':') + 1);
    // Compares sums of equal length, so the time it takes says nothing about the password.
    const sum = text => crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
    const [a, b] = await Promise.all([sum(given), sum(env.PASSWORD)]);
    return crypto.subtle.timingSafeEqual(a, b);
}

async function show(request, env) {
    if (!env.PASSWORD) return new Response('Set the password first: wrangler secret put PASSWORD', { status: 503 });
    if (await isBusy(request, env, 'page')) return reply(429);
    if (!(await isMaintainer(request, env))) {
        return reply(401, { 'WWW-Authenticate': 'Basic realm="Notchamic statistics", charset="UTF-8"' });
    }
    const since = new Date(Date.now() - 400 * 86_400_000).toISOString().slice(0, 10);
    const [days, months] = await env.DB.batch([
        env.DB.prepare("SELECT period, n FROM counts WHERE what = 'users' AND length(period) = 10 AND period >= ? ORDER BY period").bind(since),
        env.DB.prepare('SELECT period, what, value, n FROM counts WHERE length(period) = 7 ORDER BY period, what, n DESC'),
    ]);
    const today = new Date().toISOString().slice(0, 10);
    const data = JSON.stringify({ today, days: days.results, months: months.results }).replaceAll('<', '\\u003c');
    const nonce = crypto.randomUUID();
    return new Response(page.replaceAll('NONCE', nonce).replace('"DATA"', () => data), {
        headers: {
            'Content-Type': 'text/html; charset=utf-8',
            'Cache-Control': 'no-store',
            'Content-Security-Policy': `default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}'; connect-src https://api.github.com; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
            'Referrer-Policy': 'no-referrer',
            'Strict-Transport-Security': 'max-age=31536000',
            'X-Content-Type-Options': 'nosniff',
            'X-Robots-Tag': 'noindex',
        },
    });
}
