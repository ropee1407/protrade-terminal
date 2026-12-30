// ProTrade dashboard: Shared formatting and statistics: bias chips, price features, Wilson and clustered CIs, track record (mirrors scripts/quant_features.py).
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

const BI = { bull: ['ขาขึ้น (Bullish)', 'text-emerald-400 bg-emerald-500/10 border-emerald-500/30'], bear: ['ขาลง (Bearish)', 'text-red-400 bg-red-500/10 border-red-500/30'], neutral: ['ไซด์เวย์ (Sideway)', 'text-amber-400 bg-amber-500/10 border-amber-500/30'] };
const formatArg = (txt) => txt.replace(/\(Bull\)/gi, '<span class="bg-emerald-900/40 text-emerald-400 px-1.5 py-0.5 rounded text-[10px] uppercase font-bold mr-1">Bull</span>')
    .replace(/\(Skeptic\)/gi, '<span class="bg-red-900/40 text-red-400 px-1.5 py-0.5 rounded text-[10px] uppercase font-bold mr-1">Skeptic</span>');
const list = (t, a) => a && a.length ? `<h4 class="text-xs font-bold text-slate-400 mt-4 mb-2">${t}</h4><ul class="list-none text-sm space-y-2 text-slate-300">${a.map(x => `<li class="flex items-start"><i class="ph-fill ph-caret-right text-slate-500 mt-1 mr-1.5 shrink-0"></i> <span>${formatArg(esc(plainTerms(x)))}</span></li>`).join('')}</ul>` : '';

// ---------- Analytics helpers (mirror scripts/quant_features.py) ----------
const isNum = v => typeof v === 'number' && isFinite(v);
const sgn = (v, dec = 2, unit = '%') => isNum(v) ? `${v > 0 ? '+' : ''}${v.toFixed(dec)}${unit}` : '—';
const pctTxt = r => isNum(r) ? `${(r * 100).toFixed(0)}%` : '—';

// v4.68: how far a stock usually moves in 3 trading days (scripts/range_study.py). 80% range of the 3-day log return in units
// of ATR14/close x sqrt(3), fitted on 2012-2020; on 2021-2026 it held 81% of closes on days with no report ahead.
// v4.69: with a report 0-3 trading days ahead that range held only 52%. There the stock's average move on its last reports is
// added (root of squares) with its own quantiles: 80% held. No report history: ATR alone, widened. How far, not which way.
// v4.80 (scripts/report_day_study.py): a report after the close of day 3 moves the price on day 4, so that day keeps the plain range
// and the other report days a wider one. On 121 stocks not used to set it: 79% held (was 74%), 78% on the day-3 reports (was 97%).
const RANGE_Q = [-0.815, 0.898], RANGE_Q_EARN = [-1.208, 1.298], RANGE_Q_EARN_ATR = [-1.573, 1.732];
const RANGE_TARGET = 0.8, RANGE_STUDY = 0.81, RANGE_STUDY_FUND = 0.77, RANGE_STUDY_EARN = 0.79, EARN_MIN_N = 4;
// A neutral call is a hit when |move| <= 0.3 x ATR x sqrt(3). Any stock on any day does that ~36% of the time.
const NEUTRAL_CHANCE = 0.36;
// v4.73: Christmas week is quiet (scripts/event_study.py). When 2 of the next 3 trading days fall on Dec 24-31 the usual range
// held 89% (2012-2020) and 95% (2021-2025) of single-stock closes, so stocks get a narrower one: 81% and 87% held. Funds keep
// the usual range: the narrow one held only 69-77% there. A neutral call then comes true by chance ~49% of the time, not 36%.
const RANGE_Q_XMAS = [-0.626, 0.689], RANGE_STUDY_XMAS = 0.87, NEUTRAL_CHANCE_XMAS = 0.49;
// v4.79 (scripts/oversold_study.py): with RSI14 <= 30 a stock beat the average of the others that day by 0.09-0.21% over 3 days since
// 2012, but only 49-50% of the time. Real in four samples, too small and too uneven to call a direction from.
const BOUNCE_NOTE = 'เฉลี่ยเด้งมากกว่าหุ้นอื่นราว 0.1–0.2% แต่ชนะแค่ครึ่งหนึ่งของครั้ง ไม่ใช่สัญญาณซื้อ';
const bounceNote = sb => /\/oversold$/.test((sb && sb.state) || '') ? BOUNCE_NOTE : '';
const isFund = t => /ETF|Index/.test(((appData.watchlist && appData.watchlist.sectors) || {})[t] || '');  // same rule as the pipeline
function quietWeek(day) {
    const d = new Date(`${day}T00:00:00Z`);
    if (isNaN(d)) return false;
    for (let n = 0, quiet = 0; ;) {
        d.setUTCDate(d.getUTCDate() + 1);
        const wd = d.getUTCDay(), dec = d.getUTCMonth() === 11 ? d.getUTCDate() : 0;
        if (wd === 0 || wd === 6 || dec === 25 || (dec === 24 && wd === 5) || (dec === 26 && wd === 1)) continue;  // weekend, NYSE Christmas
        if (dec >= 24) quiet++;
        if (++n === 3) return quiet >= 2;
    }
}
// How often the resolved neutral calls would have come true by chance, given when they were made
function neutralChance(hist) {
    const c = (hist || []).filter(r => r.bias === 'neutral' && ['hit', 'miss'].includes(r.outcome)).map(r => quietWeek(r.date) ? NEUTRAL_CHANCE_XMAS : NEUTRAL_CHANCE);
    return c.length ? c.reduce((a, b) => a + b, 0) / c.length : NEUTRAL_CHANCE;
}
// v4.72: a neutral call names no direction, so its confidence is not the chance of anything (it said 57% on average, 36% came
// true, and higher numbers were not right more often). Lists show the word instead of a percentage.
const confTag = (bias, conf) => bias === 'neutral' ? 'ยืนดู' : conf ? `${conf}%` : '';

// earn: null, or { move } when a report is inside the 3 days (move = average % move on past reports, null if unknown)
// quiet: a single stock in Christmas week; a report ahead wins over it
function expRange(close, atr, earn = null, quiet = false) {
    if (!isNum(close) || !isNum(atr) || close <= 0 || atr <= 0) return null;
    const s = atr / close * Math.sqrt(3);
    const known = earn && isNum(earn.move);
    const width = known ? Math.hypot(s, earn.move / 100) : s;
    return (known ? RANGE_Q_EARN : earn ? RANGE_Q_EARN_ATR : quiet ? RANGE_Q_XMAS : RANGE_Q).map(q => close * Math.exp(q * width));
}

// Did past closes land inside the range known on the call day? 3-day calls only, every bias.
// v4.70: chance that a shown level is reached within 3 trading days (scripts/touch_study.py): logistic in the distance measured
// in ATRs, fitted 2012-2020, within 5 points on 2021-2026. resistance = a high touches it; stops = an open or close beyond it.
// v4.77: support missed that bar there (5.2), then passed on 2000-2011 with nothing refitted (3.7; the other three 1.1 to 4.4).
const TOUCH = { support: [1.4903, -2.3803, 0.2224], resistance: [1.9771, -2.7595, 0.2638], stop_bull: [0.4718, -1.7533, 0.0832], stop_bear: [0.7471, -1.8382, 0.0199] };
// v4.82 (scripts/month_up_study.py): share of 20-day windows that ended higher, lowest and highest of 2000-2011, 2012-2020 and
// 2021-2026. The 200-day average did not split it. Stocks are today's survivors, so theirs is flattered.
const MONTH_UP = { stock: [55, 61], fund: [59, 67] };
const monthUp = t => MONTH_UP[isFund(t) ? 'fund' : 'stock'].join('–');
// v4.81 (scripts/fund_range_study.py): funds reach support more often than the stock curve says (up to 12 points), so they have their
// own: at most 3.7 points off on 25 unseen funds and on 2000-2011. Their bull stop has no curve that passed, so no number.
const TOUCH_FUND = { support: [1.5411, -2.0526, 0.1424], stop_bull: null };
const TOUCH_EARN_K = 1.31, TOUCH_MAX_Z = 5;
function touchChance(kind, close, level, atr, earn = null, fund = false) {
    const b = fund && kind in TOUCH_FUND ? TOUCH_FUND[kind] : TOUCH[kind];
    if (!b || ![close, level, atr].every(isNum) || close <= 0 || level <= 0 || atr <= 0) return null;
    if (earn && kind === 'resistance') return null;  // v4.80: up to 11 points too high around reports, and two repairs missed the bar
    if (earn && !isNum(earn.move)) return null;  // report ahead without enough report history: not tested, so no number
    const day = atr / close, w = earn ? TOUCH_EARN_K * Math.hypot(day * Math.sqrt(3), earn.move / 100) / Math.sqrt(3) : day;
    const z = Math.min(TOUCH_MAX_Z, Math.abs(Math.log(level / close)) / w);
    return 1 / (1 + Math.exp(-(b[0] + b[1] * z + b[2] * z * z)));
}

// Did the bull/bear calls end beyond their stop as often as the formula said? 3-day calls only, same prices as the scoring.
function stopCoverage(hist) {
    let n = 0, hit = 0, sum = 0;
    const days = new Set();
    (hist || []).forEach(r => {
        if (!['bull', 'bear'].includes(r.bias) || String(r.horizon || '3d') !== '3d' || !isNum(r.outcome_close) || !isNum(r.invalidation)) return;
        const p = touchChance(`stop_${r.bias}`, r.entry_close, r.invalidation, r.atr14, r.earnings_in_window ? { move: r.earnings_move_pct } : null, isFund(r.ticker));
        if (p === null) return;
        n++; sum += p; days.add(r.date);
        if (r.bias === 'bull' ? r.outcome_close < r.invalidation : r.outcome_close > r.invalidation) hit++;
    });
    return { n, hit, days: days.size, rate: n ? hit / n : null, expected: n ? sum / n : null };
}

// v4.74: is the AI's chance of a higher close better than the base rate stored with the same call? Brier score = mean squared
// miss, lower is better. Fixed before the first number came in: 3-day calls only, one value per signal day, t counts a day as a
// third (holds overlap), and nothing is claimed before 40 signal days or while |t| < 2.
const PROB_MIN_DAYS = 40;
function probStats(hist) {
    const rows = (hist || []).filter(r => String(r.horizon || '3d') === '3d' && isNum(r.prob_up_ai) && isNum(r.prob_up_base) && isNum(r.entry_close));
    const done = rows.filter(r => isNum(r.outcome_close)), by = {};
    let ai = 0, base = 0, up = 0;
    done.forEach(r => {
        const y = r.outcome_close > r.entry_close ? 1 : 0, a = (r.prob_up_ai / 100 - y) ** 2, b = (r.prob_up_base / 100 - y) ** 2;
        ai += a; base += b; up += y;
        (by[r.date] = by[r.date] || []).push(b - a);
    });
    const g = Object.values(by).map(x => x.reduce((p, q) => p + q, 0) / x.length), d = g.length, n = done.length;
    const mean = d ? g.reduce((p, q) => p + q, 0) / d : null;
    const sd = d > 1 ? Math.sqrt(g.reduce((p, q) => p + (q - mean) ** 2, 0) / (d - 1)) : 0;
    const t = sd > 0 ? mean / (sd / Math.sqrt(d / 3)) : null;
    return { n, days: d, waiting: rows.length - n, ai: n ? ai / n : null, base: n ? base / n : null, up: n ? up / n : null, t,
        verdict: d < PROB_MIN_DAYS || t === null ? 'wait' : t >= 2 ? 'better' : t <= -2 ? 'worse' : 'same' };
}

function rangeCoverage(hist) {
    let n = 0, inside = 0;
    const days = new Set(), earn = { n: 0, inside: 0 };
    (hist || []).forEach(r => {
        const rep = r.earnings_in_window && !r.report_after_window;
        const g = r.horizon === '3d' && isNum(r.outcome_close) ? expRange(r.entry_close, r.atr14, rep ? { move: r.earnings_move_pct } : null, quietWeek(r.date) && !isFund(r.ticker)) : null;
        if (!g) return;
        n++; days.add(r.date);
        const ok = r.outcome_close >= g[0] && r.outcome_close <= g[1];
        if (ok) inside++;
        if (rep) { earn.n++; if (ok) earn.inside++; }
    });
    return { n, inside, days: days.size, rate: n ? inside / n : null, earn };
}
const heat = (v, scale = 5) => {
    if (!isNum(v) || v === 0) return '';
    const a = (Math.min(Math.abs(v) / scale, 1) * 0.35 + 0.05).toFixed(2);
    return `background:${v > 0 ? `rgba(16,185,129,${a})` : `rgba(239,68,68,${a})`}`;
};
const BIAS_CHIP = {
    bull: 'text-emerald-400 bg-emerald-500/10 border-emerald-500/30',
    bear: 'text-red-400 bg-red-500/10 border-red-500/30',
    neutral: 'text-amber-400 bg-amber-500/10 border-amber-500/30'
};
const BIAS_TH = { bull: 'ขึ้น', bear: 'ลง', neutral: 'ยืนดู' };  // v4.83: one word for each view on every page
const chip = (bias, extra = '') => bias ? `<span class="inline-block px-1.5 py-0.5 rounded border text-[10px] font-bold uppercase ${BIAS_CHIP[bias] || 'text-slate-400 border-slate-700'}">${esc(BIAS_TH[bias] || bias)}${extra}</span>` : '<span class="text-slate-500">—</span>';
const REGIME = { up: ['ขาขึ้น', 'text-emerald-400'], down: ['ขาลง', 'text-red-400'], mixed: ['ผสม', 'text-amber-400'], unknown: ['—', 'text-slate-500'] };

function priceDays() { return Object.keys(appData.prices || {}).sort(); }
function closeSeries(t) {
    return priceDays().map(d => [d, appData.prices[d] && appData.prices[d][t] ? appData.prices[d][t][1] : null]).filter(x => isNum(x[1]));
}
function retOver(s, k) { return s.length > k ? (s[s.length - 1][1] / s[s.length - 1 - k][1] - 1) * 100 : null; }
function smaOf(s, w) { if (s.length < w) return null; let sum = 0; for (let i = s.length - w; i < s.length; i++) sum += s[i][1]; return sum / w; }
function regimeOf(c, s20, s50) {
    if (!isNum(c) || !isNum(s20) || !isNum(s50)) return 'unknown';
    if (c > s50 && s20 > s50) return 'up';
    if (c < s50 && s20 < s50) return 'down';
    return 'mixed';
}

// Pipeline features when present (v4.3+), otherwise derived from the stored daily closes.
function featuresFor(t) {
    const d = (appData.analysis && appData.analysis.tickers && appData.analysis.tickers[t]) || {};
    const f = Object.assign({}, d.features || {});
    const s = closeSeries(t);
    if (!isNum(f.ret_1d)) f.ret_1d = retOver(s, 1);
    if (!isNum(f.ret_5d)) f.ret_5d = retOver(s, 5);
    if (!isNum(f.ret_20d)) f.ret_20d = retOver(s, 20);
    if (!f.trend_regime) f.trend_regime = s.length ? regimeOf(s[s.length - 1][1], smaOf(s, 20), smaOf(s, 50)) : 'unknown';
    return f;
}

const CONF_BUCKETS = [[0, 59, '<60'], [60, 69, '60-69'], [70, 79, '70-79'], [80, 100, '80+']];
// 95% interval for a hit rate (Wilson score), same as quant_features.wilson
function wilsonCi(k, n, z = 1.96) {
    if (!n) return null;
    const p = k / n, den = 1 + z * z / n, mid = (p + z * z / (2 * n)) / den;
    const half = z * Math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den;
    return [Math.max(0, mid - half), Math.min(1, mid + half)];
}
// Mean with a rough 95% interval that averages calls per day and discounts 3-day overlap
// (mirrors quant_features.clustered_mean_ci).
function clusteredCi(rows, h = 3, z = 1.96) {
    const by = {};
    rows.forEach(([d, v]) => { if (isNum(v)) (by[d] = by[d] || []).push(v); });
    const days = Object.values(by);
    if (!days.length) return null;
    const all = days.flat(), mean = all.reduce((a, b) => a + b, 0) / all.length;
    const dm = days.map(v => v.reduce((a, b) => a + b, 0) / v.length);
    const nEff = dm.length / Math.max(1, h);
    if (dm.length < 2 || nEff < 2) return { mean, ci: null, n: all.length, verdict: 'unclear' };
    const m = dm.reduce((a, b) => a + b, 0) / dm.length;
    const half = z * Math.sqrt(dm.reduce((a, b) => a + (b - m) ** 2, 0) / (dm.length - 1) / nEff);
    return { mean, ci: [mean - half, mean + half], n: all.length, verdict: mean - half > 0 ? 'positive' : mean + half < 0 ? 'negative' : 'unclear' };
}
const trackFilter = { period: 'all', model: 'all', src: 'all' };
function filteredHistory(f = trackFilter) {
    let hist = Array.isArray(appData.history) ? appData.history : [];
    if (f.model !== 'all') hist = hist.filter(r => (r.model || 'ไม่ระบุ') === f.model);
    // v4.67: calls on screener picks (from_screener) read apart from the hand-picked watchlist
    if (f.src === 'watch') hist = hist.filter(r => !r.from_screener);
    if (f.src === 'screen') hist = hist.filter(r => r.from_screener === true);
    if (f.period !== 'all') {
        const days = priceDays(), last = days[days.length - 1] || '';
        const from = last ? new Date(Date.parse(last) - Number(f.period) * 864e5).toISOString().slice(0, 10) : '';
        hist = hist.filter(r => (r.date || '') >= from);
    }
    return hist;
}
function initTrackFilters() {
    const sel = $('#tf-model');
    if (!sel || sel._src === appData.history) return;  // rebuild only when a new history set is loaded
    sel._src = appData.history;
    const models = [...new Set((appData.history || []).map(r => r.model || 'ไม่ระบุ'))].sort();
    if (trackFilter.model !== 'all' && !models.includes(trackFilter.model)) trackFilter.model = 'all';
    sel.innerHTML = '<option value="all">ทุกโมเดล</option>' + models.map(m => `<option value="${esc(m)}">${esc(m)}</option>`).join('');
    sel.value = trackFilter.model;
    sel.onchange = () => { trackFilter.model = sel.value; renderScore(); };
    $('#tf-period').onchange = e => { trackFilter.period = e.target.value; renderScore(); };
    const src = $('#tf-src'); if (src) src.onchange = e => { trackFilter.src = e.target.value; renderScore(); };
}

let _trackCache = null;
// filtered=true only in the Track Record tab; Overview / Deep Insight always use everything loaded
// v4.27: mirrors quant_features.payoff_stats. Hit rate hides how big the wins and losses are.
function payoffStats(v) {
    if (!v.length) return null;
    const w = v.filter(x => x > 0), l = v.filter(x => x <= 0).map(x => -x);
    const m = a => a.length ? a.reduce((s, x) => s + x, 0) / a.length : null;
    const aw = m(w), al = m(l);
    return { n: v.length, winRate: w.length / v.length, avgWin: aw, avgLoss: al, exp: m(v), ratio: aw && al ? aw / al : null };
}

function trackRecord(filtered = false) {
    const f = filtered ? trackFilter : { period: 'all', model: 'all', src: 'all' };
    const key = f.period + '|' + f.model + '|' + (f.src || 'all');
    if (_trackCache && _trackCache.src === appData.history && _trackCache.key === key) return _trackCache.val;
    const hist = filteredHistory(f);
    const P = appData.prices || {};
    const days = priceDays();
    const resolved = hist.filter(r => r.outcome === 'hit' || r.outcome === 'miss');
    const group = fn => {
        const m = {};
        resolved.forEach(r => { const k = fn(r); m[k] = m[k] || { hits: 0, n: 0 }; m[k].n++; if (r.outcome === 'hit') m[k].hits++; });
        Object.values(m).forEach(v => v.rate = v.n ? v.hits / v.n : null);
        return m;
    };
    const prevClose = (t, d) => {
        for (let i = days.length - 1; i >= 0; i--) { if (days[i] < d && P[days[i]][t]) return P[days[i]][t][1]; }
        return null;
    };
    let n = 0, ai = 0, bull = 0, qn = 0, qok = 0, fn = 0, fy = 0;
    // Fair score (mirrors quant_features.score_call): return over the horizon and excess vs SPY, signed by call direction.
    const fairAcc = () => ({ n: 0, ret: 0, exc: 0, beat: 0 });
    const fair = { ai: fairAcc(), bull: fairAcc(), quant: fairAcc() };
    const addFair = (acc, ret, exc) => { acc.n++; acc.ret += ret; acc.exc += exc; if (exc > 0) acc.beat++; };
    const closeAt = (d, t) => (P[d] && P[d][t] && isNum(P[d][t][1])) ? P[d][t][1] : null;
    const aiExc = [], aiEdge = [], earn = {}, pay = {};
    hist.forEach(r => {
        if ((r.outcome !== 'hit' && r.outcome !== 'miss') || (r.bias !== 'bull' && r.bias !== 'bear')) return;
        const x1 = closeAt(r.target_date, r.ticker), b0 = closeAt(r.date, 'SPY'), b1 = closeAt(r.target_date, 'SPY');
        if (!isNum(x1) || !isNum(r.entry_close) || !isNum(b0) || !isNum(b1)) return;
        const ret = (x1 / r.entry_close - 1) * 100, exc = ret - (b1 / b0 - 1) * 100;
        const s = r.bias === 'bull' ? 1 : -1;
        aiExc.push([r.date, s * exc]);
        (pay[r.bias] = pay[r.bias] || []).push(s * ret);
        aiEdge.push([r.date, s * exc - exc]);
        if (typeof r.earnings_in_window === 'boolean') {
            const e = earn[r.earnings_in_window ? 'in' : 'out'] = earn[r.earnings_in_window ? 'in' : 'out'] || { n: 0, ok: 0, exc: 0 };
            e.n++; if (s * ret > 0) e.ok++; e.exc += s * exc;
        }
        addFair(fair.ai, s * ret, s * exc);
        addFair(fair.bull, ret, exc);
        if (r.quant_bias === 'bull' || r.quant_bias === 'bear') { const q = r.quant_bias === 'bull' ? 1 : -1; addFair(fair.quant, q * ret, q * exc); }
    });
    // avgMkt: the part of the return that came from the market's move in the called direction (return − excess)
    const fairOut = a => ({ n: a.n, avgRet: a.n ? a.ret / a.n : null, avgExc: a.n ? a.exc / a.n : null, avgMkt: a.n ? (a.ret - a.exc) / a.n : null, beat: a.n ? a.beat / a.n : null });
    hist.forEach(r => {
        if (r.bias !== 'bull' && r.bias !== 'bear') return;
        const pc = prevClose(r.ticker, r.date);
        if (isNum(pc) && isNum(r.entry_close) && r.entry_close !== pc) { fn++; if ((r.entry_close > pc) === (r.bias === 'bull')) fy++; }
        if (r.outcome !== 'hit' && r.outcome !== 'miss') return;
        const tp = P[r.target_date] && P[r.target_date][r.ticker];
        if (!tp || !isNum(tp[1])) return;
        const up = tp[1] > r.entry_close;
        n++; if ((r.bias === 'bull') === up) ai++; if (up) bull++;
        if (r.quant_bias === 'bull' || r.quant_bias === 'bear') { qn++; if ((r.quant_bias === 'bull') === up) qok++; }
    });
    const hits = resolved.filter(r => r.outcome === 'hit').length;
    const val = {
        total: hist.length,
        resolved: resolved.length,
        pending: hist.filter(r => r.outcome == null).length,
        na: hist.filter(r => r.outcome === 'n/a').length,
        hitRate: resolved.length ? hits / resolved.length : null,
        hits,
        byBias: group(r => r.bias),
        byConf: group(r => (CONF_BUCKETS.find(([lo, hi]) => (r.confidence || 0) >= lo && (r.confidence || 0) <= hi) || [0, 0, '?'])[2]),
        byTicker: group(r => r.ticker),
        dir: { n, ai: n ? ai / n : null, bull: n ? bull / n : null, qn, quant: qn ? qok / qn : null,
               aiCi: wilsonCi(ai, n), bullCi: wilsonCi(bull, n), quantCi: wilsonCi(qok, qn) },
        unc: { exc: clusteredCi(aiExc), edge: clusteredCi(aiEdge) },
        earn,
        fair: { ai: fairOut(fair.ai), bull: fairOut(fair.bull), quant: fairOut(fair.quant) },
        payoff: Object.fromEntries(Object.entries(pay).map(([k, v]) => [k, payoffStats(v)])),
        range: rangeCoverage(hist), stops: stopCoverage(hist), neutralChance: neutralChance(hist), prob: probStats(hist),
        follows: fn ? fy / fn : null,
        followsN: fn,
        recent: resolved.slice().sort((a, b) => (b.outcome_date || b.target_date || '').localeCompare(a.outcome_date || a.target_date || '')).slice(0, 15)
    };
    _trackCache = { src: appData.history, key, val };
    return val;
}
