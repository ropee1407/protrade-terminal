// Browser check of the dashboard (v4.15): node tests/browser_smoke.mjs
// Serves the repo on localhost, opens index.html with the committed data/ in Chromium at desktop and phone size,
// clicks every tab and fails on:
// - a JavaScript error, or a local file that fails to load (other than months with no data yet)
// - a tab whose panel is missing or empty, or a page that scrolls sideways
// - a class used on the page that has no CSS rule (assets/app.css must be rebuilt when classes change)
// - (v4.17) any file from another site loaded before a tab is opened, or an icon class without CSS (run scripts/vendor_assets.py)
// Outside requests (TradingView) are blocked so the result does not depend on other sites.
// Uses Playwright's Chromium; PW_CHANNEL=msedge or chrome uses an installed browser instead.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TYPES = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css',
  '.json': 'application/json', '.svg': 'image/svg+xml', '.png': 'image/png', '.webmanifest': 'application/manifest+json',
};
// classes that are hooks for scripts or Tailwind's group marker, not styles
const NO_CSS_OK = new Set(['pn', 'group', 'peer', 'dark', 'tradingview-widget-container__widget']);
const VIEWPORTS = [['desktop', { width: 1280, height: 800 }], ['phone', { width: 375, height: 812 }]];

const server = http.createServer((req, res) => {
  const p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  const file = path.join(root, p === '/' ? 'index.html' : p);
  if (!file.startsWith(root) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream' });
  fs.createReadStream(file).pipe(res);
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
const base = `http://127.0.0.1:${server.address().port}/`;

const failures = [];
const fail = (where, msg) => failures.push(`[${where}] ${msg}`);
const browser = await chromium.launch(process.env.PW_CHANNEL ? { channel: process.env.PW_CHANNEL } : {});

try {
  for (const [name, viewport] of VIEWPORTS) {
    const context = await browser.newContext({ viewport, isMobile: name === 'phone', hasTouch: name === 'phone' });
    const external = [];
    await context.route('**/*', (route) => {
      const u = route.request().url();
      if (u.startsWith(base)) return route.continue();
      external.push(u);
      return route.abort();
    });
    const page = await context.newPage();
    page.on('pageerror', (e) => fail(name, `JavaScript error: ${e.message}`));
    page.on('console', (m) => {
      if (m.type() === 'error' && !/Failed to load resource|ERR_FAILED/.test(m.text())) fail(name, `console error: ${m.text().slice(0, 200)}`);
    });
    page.on('response', (r) => {
      const url = r.url();
      // monthly history/price files are probed by month; a month with no data yet is a normal 404
      if (url.startsWith(base) && r.status() >= 400 && !/data\/(history|prices)\//.test(url)) fail(name, `${r.status()} ${url.slice(base.length)}`);
    });

    await page.goto(base + 'index.html', { waitUntil: 'load' });
    await page.waitForFunction(() => document.querySelector('#h1')?.textContent?.trim() !== '---', null, { timeout: 15000 })
      .catch(() => fail(name, 'data never loaded (ticker heading still "---")'));
    await page.waitForTimeout(500);

    // v4.17: fonts and icons come from this site, so nothing outside may load before a tab asks for it (TradingView)
    if (external.length) fail(name, `loads ${external.length} outside file(s) before any tab is opened: ${external.slice(0, 3).join(' ')}`);

    const tabs = await page.$$eval('#tabs button[data-t]', (bs) => bs.map((b) => [b.dataset.t, b.innerText.trim().split('\n')[0]]));
    if (tabs.length < 6) fail(name, `only ${tabs.length} tabs found`);
    for (const [t, label] of tabs) {
      await page.click(`#tabs button[data-t="${t}"]`);
      await page.waitForTimeout(400);
      // v4.83: the open tab must be visible in the strip (on a phone five of the nine start outside it)
      const off = await page.evaluate(() => { const n = document.querySelector('#tabs').getBoundingClientRect(), b = document.querySelector('#tabs [aria-selected=true]').getBoundingClientRect(); return b.left < n.left - 1 || b.right > n.right + 1; });
      if (off) fail(name, `tab "${label}" is open but its button is outside the visible strip`);
      const r = await page.evaluate(() => {
        const shown = [...document.querySelectorAll('section.pn')].filter((s) => !s.classList.contains('hidden') && s.offsetHeight > 0);
        const main = document.querySelector('main');
        return { panels: shown.map((s) => s.id), text: shown.map((s) => s.innerText.trim().length),
                 sideways: main ? main.scrollWidth - main.clientWidth : 0, pageSideways: document.documentElement.scrollWidth - window.innerWidth };
      });
      if (r.panels.length !== 1) fail(name, `tab "${label}" shows ${r.panels.length} panels (${r.panels.join(', ')})`);
      else if (r.text[0] < 80) fail(name, `tab "${label}" panel #${r.panels[0]} is nearly empty (${r.text[0]} characters)`);
      if (r.sideways > 1 || r.pageSideways > 1) fail(name, `tab "${label}" scrolls sideways by ${Math.max(r.sideways, r.pageSideways)}px`);
      // text must keep a 4.5:1 contrast against the first opaque background behind it (WCAG AA)
      const low = await page.evaluate(() => {
        const L = (c) => { const m = c.match(/[\d.]+/g).map(Number); const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }; return 0.2126 * f(m[0]) + 0.7152 * f(m[1]) + 0.0722 * f(m[2]); };
        const bg = (e) => { for (; e; e = e.parentElement) { const b = getComputedStyle(e).backgroundColor; const a = b.match(/[\d.]+/g); if (a && (a.length < 4 || +a[3] >= 0.5)) return b; } return 'rgb(2, 6, 23)'; };
        const panel = [...document.querySelectorAll('section.pn')].find((x) => !x.classList.contains('hidden'));
        const bad = [];
        if (panel) panel.querySelectorAll('*').forEach((e) => {
          if (!e.offsetParent || ![...e.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim())) return;
          const a = L(getComputedStyle(e).color), b = L(bg(e)), r = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
          if (r < 4.5) bad.push(`${e.textContent.trim().slice(0, 20)} (${r.toFixed(2)})`);
        });
        return bad;
      });
      if (low.length) fail(name, `tab "${label}": ${low.length} text element(s) below 4.5:1 contrast: ${low.slice(0, 4).join(' | ')}`);

      if (t === 'value') {
        const row = await page.$('#value-output tr[data-v]');
        if (!row) fail(name, 'Value tab has no stock rows');
        else {
          await row.click();
          await page.waitForTimeout(300);
          const detail = await page.$eval('#value-detail', (d) => d.innerText);
          if (!/MoS/.test(detail)) fail(name, 'clicking a Value row did not show its detail card');
        }
        const bt = await page.$eval('#value-backtest', (d) => d.innerText.length);
        if (bt < 500) fail(name, 'Value tab backtest panel is empty');
      }
    }

    if (name === 'desktop') {
      // v4.38: known answers for the dashboard's own math (mirrors of the Python, and the savings simulator)
      const math = await page.evaluate(() => {
        const out = [];
        const p = payoffStats([0.5, 0.5, 0.5, -3]);
        if (!(p.n === 4 && p.winRate === 0.75 && Math.abs(p.exp + 0.375) < 1e-9 && Math.abs(p.ratio - 0.5 / 3) < 1e-9)) out.push('payoffStats');
        const flat = savingsSim(Array(120).fill(0), 1000, 100, 5, 0, 50);
        if (!(flat.put === 1000 + 100 * 60 && Math.abs(flat.p50 - flat.put) < 1e-6 && flat.ddMed === 0)) out.push('savingsSim flat');
        const step = savePath(Array(24).fill(0), 0, 100, 0, 1, 500);
        if (step.put !== 12 * 100 + 12 * 500) out.push('savePath step-up');
        const up = savingsSim(Array(120).fill(1), 0, 100, 5, 0, 50, 0, 0, 1);
        if (!(up.p50 > up.put && up.pGoal === 1)) out.push('savingsSim growth/goal');
        const d = drawdownStats([10, -50, 100]);
        if (!(Math.abs(d.worst + 50) < 1e-9 && d.s30 === 0.25)) out.push('drawdownStats');
        const d2 = drawdownStats([...Array(11).fill(0), 100]);
        const sp = savePath(Array(24).fill(0), 100, 10, 0);
        if (!(sp.yv.length === 2 && sp.yp[1] === 340 && sp.yv[0] === 220)) out.push('savePath yearly');
        const vs = viewStability(['bull', 'bull', 'bear', 'neutral', 'neutral', 'bull'].map((b, i) => ({ ticker: 'X', date: '2026-01-0' + (i + 1), bias: b })), 'X');
        if (!(vs && vs.n === 6 && vs.changes === 3 && vs.gaps === 5) || viewStability([], 'X') !== null) out.push('viewStability');
        const vst = versionStats([{ prompt_version: 'v4.2-X', bias: 'bull', outcome: 'hit', entry_close: 100, outcome_close: 110 }, { prompt_version: 'v4.2-X', bias: 'bear', outcome: 'miss', entry_close: 100, outcome_close: 105 },
            { prompt_version: 'v4.10-X', bias: 'neutral', outcome: 'hit' }, { prompt_version: 'v4.10-X', bias: 'bear', outcome: null }]);
        if (!(vst.length === 2 && vst[0].v === 'v4.2' && vst[0].rate === 0.5 && Math.abs(vst[0].avg - 2.5) < 1e-9 && vst[1].v === 'v4.10' && vst[1].n === 1 && vst[1].neutralShare === 1)) out.push('versionStats');
        { const a = rebalanceNew(80000, 30000, 20, 2000), b = rebalanceNew(90000, 10000, 20, 5000), c = rebalanceNew(80000, 20000, 20, 1000);
          if (!a || a.toCore !== 2000 || a.toSat !== 0 || a.months !== 20 || Math.abs(a.moveNow - 8000) > 1e-6 || Math.abs(a.afterPct - 30000 / 1120) > 1e-9
              || b.toSat !== 5000 || b.months !== 3 || c.toSat !== 200 || c.months !== 0 || rebalanceNew(0, 0, 20, 0) !== null) out.push('rebalanceNew'); }
        { const P = {}; ['2026-12-10', '2026-12-11', '2026-12-14', '2026-12-15', '2026-12-16', '2026-12-17', '2026-12-18'].forEach((d, i) => { P[d] = { SPY: [0, 100 + i], X: [0, 50 - i] }; });
          const H = [{ ticker: 'X', bias: 'bear', outcome: 'hit', outcome_date: '2026-12-17', ret_pct: -4, date: '2026-12-12' },
            { ticker: 'SPY', bias: 'bear', outcome: 'miss', outcome_date: '2026-12-18', ret_pct: 2, date: '2026-12-15' },
            { ticker: 'X', bias: 'neutral', outcome: 'hit', outcome_date: '2026-12-16', ret_pct: 0.1, date: '2026-12-11' },
            { ticker: 'X', bias: 'bull', outcome: 'miss', outcome_date: '2026-12-11', ret_pct: -1, date: '2026-12-08' }];
          const w = weekRecap(H, P, '2026-12-18');
          if (!w || w.from !== '2026-12-14' || Math.abs(w.spy - 500 / 101) > 1e-9 || w.n !== 3 || w.hits !== 2 || w.bear.n !== 2 || w.best.ticker !== 'X' || w.worst.ticker !== 'SPY'
              || w.movers[0].t !== 'SPY' || weekRecap(H, { a: {} }, '2026-12-18') !== null) out.push('weekRecap'); }
        { const u = upcomingEarnings({ A: { events: { earnings_date: '2027-01-20', trading_days_to_earnings: 7, earnings_moves: { avg_abs_move_pct: 4.3 } } },
            B: { events: { earnings_date: '2027-01-14', trading_days_to_earnings: 3 } }, C: { events: { earnings_date: '2027-02-20', trading_days_to_earnings: 30 } }, D: {} });
          if (u.map(x => x.t).join() !== 'B,A' || u[1].avg !== 4.3 || u[0].avg !== null) out.push('upcomingEarnings'); }
        { const e = earnMoves({ n: 8, avg_abs_move_pct: 4.32, typical_day_pct: 1.6, up: 2, moves: [{ date: '2026-11-17', move_pct: -2.89, surprise_pct: 8.3 }] });
          if (earnMoves(null) !== null || !e || !/±4\.3%/.test(e.html) || !/2\.7 เท่า/.test(e.html) || e.cls !== 'text-amber-300' || !/-2\.9%/.test(e.title)) out.push('earnMoves'); }
        { const H = [{ ticker: 'L', date: '2026-12-01', bias: 'bull', outcome: 'hit' }, { ticker: 'L', date: '2026-12-02', bias: 'bull', outcome: 'miss' },
            { ticker: 'L', date: '2026-12-04', bias: 'bull', outcome: 'miss' }, { ticker: 'L', date: '2026-12-03', bias: 'bull', outcome: 'miss' },
            { ticker: 'L', date: '2026-12-05', bias: 'neutral', outcome: null }, { ticker: 'M', date: '2026-12-05', bias: 'bear', outcome: 'hit' }];
          const s = missStreak(H, 'L');
          if (!s || s.n !== 3 || s.bias !== 'bull' || s.label !== 'ขึ้น' || missStreak(H, 'M') !== null || missStreak(H, 'Z') !== null) out.push('missStreak'); }
        { // v4.68: 3-day range = close x exp(q x ATR/close x sqrt3), and its live coverage
          const g = expRange(100, 2), e = x => 100 * Math.exp(x * 0.02 * Math.sqrt(3));
          const c = (o, h = '3d') => ({ date: '2026-01-02', horizon: h, entry_close: 100, atr14: 2, outcome_close: o });
          const v = rangeCoverage([c(100), c(102), c(110), c(90), c(100, '1d'), c(null)]);
          if (!g || Math.abs(g[0] - e(-0.815)) > 1e-9 || Math.abs(g[1] - e(0.898)) > 1e-9 || expRange(100, null) !== null || expRange(0, 1) !== null) out.push('expRange');
          if (v.n !== 4 || v.inside !== 2 || v.days !== 1 || rangeCoverage([]).rate !== null) out.push('rangeCoverage');
          // v4.69: a report inside the 3 days adds the usual report move; unknown history widens ATR alone
          const s2 = Math.hypot(0.02 * Math.sqrt(3), 0.05), w = expRange(100, 2, { move: 5 }), u = expRange(100, 2, { move: null });
          const ce = rangeCoverage([{ ...c(106), earnings_in_window: true, earnings_move_pct: 5 }, { ...c(106), earnings_in_window: true }, c(106)]);
          if (Math.abs(w[0] - 100 * Math.exp(-1.208 * s2)) > 1e-9 || Math.abs(w[1] - 100 * Math.exp(1.298 * s2)) > 1e-9 || Math.abs(u[1] - e(1.732)) > 1e-9) out.push('expRange earnings');
          const cl = rangeCoverage([{ ...c(106), earnings_in_window: true, earnings_move_pct: 5, report_after_window: true }]);
          if (cl.n !== 1 || cl.inside !== 0 || cl.earn.n !== 0) out.push('rangeCoverage report after the window');
          if (ce.n !== 3 || ce.inside !== 2 || ce.earn.n !== 2 || ce.earn.inside !== 2) out.push('rangeCoverage earnings'); }
        {   // v4.74 known answers: Brier 0.16 vs 0.25 on one day; verdict only from 40 days on, and only when |t| >= 2
          const c = (d, ai, o, h = '3d') => ({ date: d, horizon: h, entry_close: 100, prob_up_ai: ai, prob_up_base: 50, outcome_close: o });
          const a = probStats([c('2027-01-04', 60, 101), c('2027-01-04', 40, 99), c('2027-01-04', 40, 100), c('2027-01-05', 55, null), c('2027-01-04', 90, 90, '1d'), { ...c('2027-01-04', 60, 101), prob_up_ai: null }]);
          if (a.n !== 3 || a.days !== 1 || a.waiting !== 1 || Math.abs(a.ai - 0.16) > 1e-9 || Math.abs(a.base - 0.25) > 1e-9 || Math.abs(a.up - 1 / 3) > 1e-9 || a.verdict !== 'wait') out.push('probStats');
          const days = (k, good) => Array.from({ length: k }, (_, i) => c(`d${i}`, i % 4 ? 60 : 52, good ? 101 : 99));
          const v = [days(39, true), days(40, true), days(40, false), Array.from({ length: 40 }, (_, i) => c(`d${i}`, 60, i % 2 ? 101 : 99))].map(x => probStats(x).verdict).join();
          if (v !== 'wait,better,worse,same' || probStats([]).verdict !== 'wait' || probStats(null).n !== 0) out.push('probStats verdict ' + v); }
        {   // v4.73 known answers: Christmas on Fri (2026), Sat (2021), Sun (2022); stocks narrower, funds and report days unchanged
          const q = { '2026-12-21': false, '2026-12-22': true, '2026-12-29': true, '2026-12-30': false, '2021-12-22': true, '2021-12-21': false, '2022-12-21': false, '2022-12-22': true, '2026-07-01': false };
          if (Object.entries(q).some(([d, v]) => quietWeek(d) !== v) || quietWeek(null) !== false) out.push('quietWeek');
          const s = 0.02 * Math.sqrt(3), x = expRange(100, 2, null, true), w = expRange(100, 2, { move: 5 }, true);
          if (Math.abs(x[0] - 100 * Math.exp(-0.626 * s)) > 1e-9 || Math.abs(x[1] - 100 * Math.exp(0.689 * s)) > 1e-9 || w[0] !== expRange(100, 2, { move: 5 })[0]) out.push('expRange Christmas');
          const c = (t, d) => ({ ticker: t, date: d, horizon: '3d', entry_close: 100, atr14: 2, outcome_close: 102.8 });  // between the two upper ends
          if (!bounceNote({ state: 'below200/oversold' }) || bounceNote({ state: 'above200/mid' }) || bounceNote(null)) out.push('bounceNote');
          if (monthUp('SPY') !== '59–67' || monthUp('NVDA') !== '55–61') out.push('monthUp');
          if (!isFund('SPY') || !isFund('VGT') || isFund('NVDA') || isFund('ZZZ')) out.push('isFund');
          if (rangeCoverage([c('NVDA', '2026-12-23')]).inside !== 0 || rangeCoverage([c('SPY', '2026-12-23')]).inside !== 1 || rangeCoverage([c('NVDA', '2026-12-16')]).inside !== 1) out.push('rangeCoverage Christmas');
          const n = (d, o = 'hit') => ({ bias: 'neutral', date: d, outcome: o });
          if (Math.abs(neutralChance([n('2026-12-16'), n('2026-12-23', 'miss'), n('2026-12-23', null)]) - 0.425) > 1e-9 || neutralChance([]) !== 0.36) out.push('neutralChance'); }
        if (confTag('neutral', 52) !== 'ยืนดู' || confTag('bull', 60) !== '60%' || confTag('bear', null) !== '' || confTag(undefined, undefined) !== '') out.push('confTag');
        {   // v4.70 known answers: level 1.5 ATR away, at the close, unknown kind, report ahead with and without history
          const lg = (b, z) => 1 / (1 + Math.exp(-(b[0] + b[1] * z + b[2] * z * z))), R = [1.9771, -2.7595, 0.2638], near = (a, b) => Math.abs(a - b) < 1e-9;
          const at = z => 100 * Math.exp(z * 0.02), wz = 1.5 * 0.02 / (1.31 * Math.hypot(0.02 * Math.sqrt(3), 0.05) / Math.sqrt(3));
          if (!near(touchChance('resistance', 100, at(1.5), 2), lg(R, 1.5)) || !near(touchChance('resistance', 100, 100, 2), lg(R, 0))
            || !near(touchChance('stop_bull', 100, at(-1), 2), lg([0.4718, -1.7533, 0.0832], 1)) || !near(touchChance('stop_bear', 100, at(9), 2), lg([0.7471, -1.8382, 0.0199], 5))) out.push('touchChance');
          if (!near(touchChance('support', 100, at(-1.5), 2, null, true), lg([1.5411, -2.0526, 0.1424], 1.5)) || touchChance('stop_bull', 100, 97, 2, null, true) !== null
            || touchChance('resistance', 100, at(1.5), 2, null, true) !== touchChance('resistance', 100, at(1.5), 2)) out.push('touchChance funds');
          if (touchChance('other', 100, 97, 2) !== null || !near(touchChance('support', 100, at(-1.5), 2), lg([1.4903, -2.3803, 0.2224], 1.5)) || touchChance('resistance', 100, 103, 2, { move: null }) !== null
            || touchChance('resistance', 100, at(1.5), 2, { move: 5 }) !== null || !near(touchChance('support', 100, at(-1.5), 2, { move: 5 }), lg([1.4903, -2.3803, 0.2224], wz))) out.push('touchChance limits');
          const k = (bias, inv, out3) => ({ date: '2026-01-05', bias, horizon: '3d', entry_close: 100, atr14: 2, invalidation: inv, outcome_close: out3 });
          const sc = stopCoverage([k('bull', 97, 96), k('bull', 97, 99), k('bear', 103, 104), k('neutral', null, 90), { ...k('bull', 97, 96), horizon: '1d' }, k('bear', 103, null)]);
          if (sc.n !== 3 || sc.hit !== 2 || sc.days !== 1 || !near(sc.expected, (2 * touchChance('stop_bull', 100, 97, 2) + touchChance('stop_bear', 100, 103, 2)) / 3) || stopCoverage([]).rate !== null) out.push('stopCoverage');
        }
        { const a = altView({ alt_funded: { base: 493.94, mos: -166.2, owner_earnings_ps: 14.2, growth_capex_ps: 5.6, ppe_to_sales: 0.378 } });
          if (!/493\.94/.test(a) || !/แพงกว่ามูลค่า 166%/.test(a) || !/0\.38 เท่า/.test(a) || altView({}) !== ''
              || altView({ alt_funded: { base: 10, growth_capex_ps: 0 } }) !== '') out.push('altView'); }
        { if (yearsToTell(4.2) !== 18 || yearsToTell(14.1) !== 199 || yearsToTell(0) !== null || yearsToTell(null) !== null
            || Math.abs(luckBand(9.3, 252) - 18.6) > 1e-9 || Math.abs(luckBand(10, 63) - 10) > 1e-9 || luckBand(5, 0) !== null) out.push('yearsToTell'); }
        { const rows = [{ s: 'AAA', name: 'Alpha', sector: 'X', in: ['NDX'], mom_12_1: 10, calm: true, trend: 'up', w: false },
                        { s: 'BBB', name: 'Beta', sector: 'Y', in: ['SP100'], mom_12_1: 50, calm: false, trend: 'up', w: true },
                        { s: 'CCC', name: 'Gamma', sector: 'X', in: ['NDX', 'SP100'], mom_12_1: null, calm: true, trend: 'down', w: false },
                        { s: 'DDD', name: 'Delta', sector: 'Y', in: ['SP100'], mom_12_1: -5, calm: true, trend: 'mixed', w: false }];
          const ids = f => screenRows(rows, f).map(r => r.s).join();
          if (ids({ sort: 'mom_12_1', dir: -1 }) !== 'BBB,AAA,DDD,CCC' || ids({ sort: 'mom_12_1', dir: 1 }) !== 'DDD,AAA,BBB,CCC'
            || ids({ sort: 'mom_12_1', dir: -1, calm: true }) !== 'AAA,DDD,CCC' || ids({ sort: 's', dir: 1, idx: 'NDX' }) !== 'AAA,CCC'
            || ids({ sort: 's', dir: 1, q: 'gam' }) !== 'CCC' || ids({ sort: 's', dir: -1, sector: 'Y', up: true }) !== 'BBB'
            || ids({ sort: 's', dir: 1, watch: true }) !== 'BBB') out.push('screenRows'); }
        { const keep = appData.history;
          appData.history = [{ ticker: 'A', model: 'm', date: '2026-01-02' }, { ticker: 'B', model: 'm', date: '2026-01-02', from_screener: true },
                             { ticker: 'C', model: 'm', date: '2026-01-02', from_screener: false }];
          const ids = src => filteredHistory({ period: 'all', model: 'all', src }).map(r => r.ticker).join();
          const bad = ids('all') !== 'A,B,C' || ids('watch') !== 'A,C' || ids('screen') !== 'B';
          appData.history = keep;
          if (bad) out.push('filteredHistory src'); }
        if (vixLine(null) !== '' || !/16\.0 \(ปกติ\)/.test(vixLine({ close: 16, band: 'normal', pct_rank_1y: 0.4, chg_1d_pct: 1 }))) out.push('vixLine');
        const wf = withFee([0, 12], 12);
        if (!(Math.abs(wf[0] + 1) < 1e-9 && Math.abs(wf[1] - 10.88) < 1e-9 && withFee([5], 0)[0] === 5)) out.push('withFee');
        if (!(Math.abs(d2.miss10) < 1e-9 && Math.abs(d2.cagr - 100) < 1e-9)) out.push('drawdownStats miss10');
        { const pt = [  // v4.83: names and units change, numbers do not
            ['อยู่ใน trend_regime down (dist_sma200_atr -1.0, ret_60d -9.99%)', 'อยู่ในเทรนด์ขาลง (ห่างเส้น 200 วัน -1.0 ATR, ผลตอบแทน 60 วัน -9.99%)'],
            ['dist_sma50_atr -0.57 ATR', 'ห่างเส้น 50 วัน -0.57 ATR'], ['quant_signal (bear) (trend_regime: up)', 'กฎพื้นฐาน (ขาลง) (เทรนด์ขาขึ้น)'],
            ['dir_rate 0.111, dir_rate 69.2%, p_up_3d อยู่ที่ 0.553 และ 0.523', 'อัตราทายทิศถูก 11.1%, อัตราทายทิศถูก 69.2%, โอกาสขึ้นใน 3 วัน อยู่ที่ 55.3% และ 52.3%'],
            ['vol_ratio_20d 0.64 SMA20 (659.24) RSI14 54.5', 'วอลุ่มเทียบปกติ 0.64 เท่า เส้น 20 วัน (659.24) RSI 54.5'],
            ['state_base_rate (below200/mid) above_sma200: false', 'ฐานสถิติ 15 ปี (ใต้เส้น 200 วัน, RSI กลาง) อยู่ใต้เส้น 200 วัน'],
            ['ทาย bear ตามฐานสถิติ state_base ไม่ใช่ always-bull (Bull)', 'ทายขาลง ตามฐานสถิติ 15 ปี ไม่ใช่ always-bull (Bull)'], ['open_book.beta_net_pct 0.1% new_name_x 5', 'น้ำหนักสุทธิตามตลาด 0.1% new_name_x 5'], ['<b>', '<b>'], [null, ''],
            ['มีจุด bull_invalidation ที่ 330.72 รวมถึง bull miss 2 ครั้ง สัญญาณ uptrend ใน WDC', 'มีจุดยอมแพ้ฝั่งขึ้น ที่ 330.72 รวมถึงทายขึ้นพลาด 2 ครั้ง สัญญาณขาขึ้น ใน WDC']];
          pt.forEach(([a, b]) => { if (plainTerms(a) !== b) out.push('plainTerms ' + plainTerms(a)); }); }
        { const h = (ticker, date, bias, outcome, close, extra) => ({ ticker, date, bias, outcome, horizon: '3d', entry_close: 100, atr14: 2, outcome_close: close, outcome_date: outcome ? '2026-10-09' : null, target_date: '2026-10-09', ...extra });
          const H = [h('A', '2026-10-06', 'bull', 'hit', 102), h('B', '2026-10-06', 'bear', 'miss', 110), h('C', '2026-10-06', 'neutral', 'hit', 100), h('D', '2026-10-06', 'neutral', 'miss', 103),
                     h('A', '2026-10-05', 'bull', 'miss', 90, { outcome_date: '2026-10-08' }), h('A', '2026-10-07', 'bull', null, null, { target_date: '2026-10-12' }), h('B', '2026-10-08', 'bull', null, null, { target_date: '2026-10-13' })];
          const a = latestRound(H), b = nextRound(H, '2026-10-09');
          if (a.date !== '2026-10-09' || a.from.join() !== '2026-10-06' || a.n !== 4 || a.dirHit !== 1 || a.dirN !== 2 || a.neuIn !== 1 || a.neuN !== 2 || a.rangeIn !== 3 || a.rangeN !== 4 || Math.abs(a.dir[1].move - 10) > 1e-9) out.push('latestRound ' + JSON.stringify(a));
          if (b.target !== '2026-10-12' || b.n !== 1 || b.from.join() !== '2026-10-07' || latestRound([]) !== null || nextRound(null, null) !== null || nextDay('2026-12-31') !== '2027-01-01') out.push('nextRound ' + JSON.stringify(b)); }
        { setTab('overview');  // a call card and a stock in the list both open that stock's analysis, and the title follows the tab
          const c = document.querySelector('#today-calls [data-call]'), anyCall = Object.values(appData.analysis.tickers).some(d => d.bias === 'bull' || d.bias === 'bear');
          if (anyCall !== !!c) out.push('call cards missing');
          if (c) { const t = c.dataset.call; c.click(); if (tab !== 'insight' || cur !== t || $('#h1').textContent !== t) out.push('call card click'); }
          setTab('score'); if ($('#h1').textContent !== 'ผลงาน AI') out.push('tab title');
          $('#wl button').click(); if (tab !== 'insight' || $('#h1').textContent !== cur) out.push('openStock'); }
        { const r = { bias: 'bull', rsi14: 52.7, reasons: ['rules_backtest_3d: dir_rate 68.6%', 'rs_20d_vs_spy +9.16% ยืนเหนือ SMA20 (336.43) และ SMA50 (325.37) macd_hist_atr +0.06 ต่ำกว่า SMA200'],
            features: { trend_regime: 'up', above_sma200: false, rs_20d_vs_spy: 9.16, macd_hist_atr: 0.06 } };
          const got = x => citedEvidence(x).map(i => i.id).join();
          if (got(r) !== 'trend_up,rs20,macd,own_record' || got({ ...r, bias: 'neutral' }) !== '' || got({ bias: 'bull' }) !== '') out.push('citedEvidence ' + got(r));
          const h = evidenceCheck(r);
          if (!/จาก 4 ข้อที่ AI อ้าง/.test(h) || (h.match(/<li/g) || []).length !== 4 || evidenceCheck({ bias: 'bull', reasons: ['x'] }) !== '') out.push('evidenceCheck');
          if ((evidenceTable().match(/<tr/g) || []).length !== appData.evidence.items.length + 1) out.push('evidenceTable'); }
        if (!/>ขึ้น 60%</.test(chip('bull', ' 60%')) || !/>ยืนดู</.test(chip('neutral')) || !/—/.test(chip(null))) out.push('chip');
        if ([[0.48, 0.4], [0.55, 0.4], [0.3, 0.4], [null, 0.4]].map(([ai, bull]) => dirTone({ ai, bull })).join() !== 'warn,good,bad,neutral') out.push('dirTone');
        const fl = biasFlips({ A: { bias: 'neutral', yesterday: { call: 'bear 3d' } }, B: { bias: 'neutral', yesterday: { call: 'bear 3d' } }, C: { bias: 'bull', yesterday: { call: 'bull 3d' } }, D: { bias: 'bull' } });
        if (fl !== 'ลง→ยืนดู: A, B') out.push('biasFlips ' + fl);
        const bb = buyBelowList({ mos_bar_pct: 30, tickers: { X: { kind: 'stock', price: 100, fair_value: { base: 100 } }, Y: { kind: 'stock', price: 50, fair_value: { base: 100 } }, Z: { kind: 'etf', price: 1, fair_value: { base: 9 } } } });
        if (!(bb.length === 2 && bb[0].t === 'Y' && Math.abs(bb[0].fall + 40) < 1e-9 && Math.abs(bb[1].fall - 30) < 1e-9)) out.push('buyBelowList');
        return out;
      });
      if (math.length) fail(name, `math checks failed: ${math.join(', ')}`);

      // every class on the page (after visiting all tabs) must have a rule in our own stylesheet
      const missing = await page.evaluate((ok) => {
        const selectors = [];
        const walk = (rules) => {
          for (const rule of rules) {
            if (rule.cssRules) walk(rule.cssRules);
            if (rule.selectorText) selectors.push(rule.selectorText);
          }
        };
        for (const sheet of document.styleSheets) {
          if (sheet.href && !sheet.href.startsWith(location.origin)) continue;
          try { walk(sheet.cssRules); } catch (e) { /* unreadable sheet */ }
        }
        const all = selectors.join(' ') + ' ';
        // selectors are serialized like CSS.escape (".\\32 xl\\:grid-cols-2"), so compare in that form
        const has = (c) => {
          const needle = '.' + CSS.escape(c);
          for (let i = all.indexOf(needle); i >= 0; i = all.indexOf(needle, i + 1)) {
            if (!/[\w\\-]/.test(all[i + needle.length])) return true;
          }
          return false;
        };
        const used = new Set();
        document.querySelectorAll('[class]').forEach((el) => el.classList.forEach((c) => used.add(c)));
        return [...used].filter((c) => !ok.includes(c) && !has(c)).sort();
      }, [...NO_CSS_OK]);
      if (missing.length) fail(name, `${missing.length} classes have no CSS (run npm run build:css or add them to the safelist): ${missing.slice(0, 25).join(' ')}`);
    }
    console.log(`${name}: ${tabs.length} tabs checked`);
    await context.close();
  }
} finally {
  await browser.close();
  server.close();
}

if (failures.length) {
  console.error(failures.map((f) => 'FAIL ' + f).join('\n'));
  console.error(`${failures.length} browser check(s) failed`);
  process.exit(1);
}
console.log('browser checks OK');
