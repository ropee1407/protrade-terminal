// ProTrade desk math (v4.10): what a risk desk asks first about today's calls.
// Pure functions, no DOM: index.html uses them as window.Desk, node tests/check_desk.js tests them.
// prices: {date: {ticker: [open, close, ...]}} (data/prices); returns are close-to-close.
(function (root) {
    'use strict';
    const isNum = x => typeof x === 'number' && isFinite(x);
    const mean = xs => xs.reduce((a, b) => a + b, 0) / xs.length;
    const sd = xs => { if (xs.length < 2) return null; const m = mean(xs); return Math.sqrt(xs.reduce((a, x) => a + (x - m) ** 2, 0) / (xs.length - 1)); };
    const Z95 = 1.645;

    // {ticker: {date: daily return}} over the last `window` trading days.
    function dailyReturns(prices, tickers, window = 60) {
        const days = Object.keys(prices || {}).sort().slice(-(window + 1));
        const out = {};
        tickers.forEach(t => {
            const m = {};
            for (let i = 1; i < days.length; i++) {
                const a = prices[days[i - 1]] && prices[days[i - 1]][t], b = prices[days[i]] && prices[days[i]][t];
                if (a && b && isNum(a[1]) && isNum(b[1]) && a[1] > 0) m[days[i]] = b[1] / a[1] - 1;
            }
            out[t] = m;
        });
        return out;
    }

    // Covariance / correlation over the dates both series have; null below minN common days.
    function pairStats(a, b, minN = 20) {
        const ks = Object.keys(a || {}).filter(k => b && k in b);
        if (ks.length < minN) return null;
        const xs = ks.map(k => a[k]), ys = ks.map(k => b[k]);
        const mx = mean(xs), my = mean(ys);
        let cov = 0, vx = 0, vy = 0;
        for (let i = 0; i < ks.length; i++) { cov += (xs[i] - mx) * (ys[i] - my); vx += (xs[i] - mx) ** 2; vy += (ys[i] - my) ** 2; }
        const n1 = ks.length - 1;
        return { n: ks.length, cov: cov / n1, varA: vx / n1, varB: vy / n1, corr: vx > 0 && vy > 0 ? cov / Math.sqrt(vx * vy) : null };
    }

    // How many independent names a list really is: N / (1 + (N - 1) * average pairwise correlation).
    function concentration(rets, tickers, minN = 20) {
        const pairs = [];
        for (let i = 0; i < tickers.length; i++) {
            for (let j = i + 1; j < tickers.length; j++) {
                const s = pairStats(rets[tickers[i]], rets[tickers[j]], minN);
                if (s && isNum(s.corr)) pairs.push([tickers[i], tickers[j], s.corr]);
            }
        }
        if (!pairs.length) return null;
        const n = new Set(pairs.flatMap(p => [p[0], p[1]])).size;
        const avgCorr = mean(pairs.map(p => p[2]));
        return { n, avgCorr, effective: n / (1 + (n - 1) * Math.max(avgCorr, 0)), top: pairs.slice().sort((x, y) => y[2] - x[2]).slice(0, 3) };
    }

    // Today's calls as one book, sized like the paper portfolio (scripts/portfolio.py): risk_pct of equity
    // per 1 ATR, capped per ticker, then per sector and gross pro rata. Weights are fractions of equity, + long / - short.
    function book(calls, rets, opts) {
        const o = Object.assign({ riskPct: 1, maxPosPct: 15, sectorCapPct: 40, maxGrossPct: 100, benchmark: 'SPY', minN: 20 }, opts || {});
        const pos = (calls || []).filter(c => (c.bias === 'bull' || c.bias === 'bear') && isNum(c.close) && c.close > 0).map(c => {
            const atr = isNum(c.atr14) && c.atr14 > 0 ? c.atr14 : c.close * 0.02;
            return { ticker: c.ticker, sector: c.sector || c.ticker, side: c.bias === 'bull' ? 1 : -1,
                     size: Math.min(o.riskPct / 100 / (atr / c.close), o.maxPosPct / 100) };
        });
        if (!pos.length) return null;
        const squeeze = (items, room) => {
            const tot = items.reduce((a, p) => a + p.size, 0);
            if (tot > room) items.forEach(p => { p.size *= Math.max(room, 0) / tot; });
        };
        const bySec = {};
        pos.forEach(p => { (bySec[p.sector] = bySec[p.sector] || []).push(p); });
        Object.values(bySec).forEach(items => squeeze(items, o.sectorCapPct / 100));
        squeeze(pos, o.maxGrossPct / 100);

        const bench = rets[o.benchmark] || {};
        pos.forEach(p => {
            const r = rets[p.ticker] || {};
            const vals = Object.values(r);
            p.w = p.side * p.size;
            p.vol = vals.length >= o.minN ? sd(vals) : null;
            const s = pairStats(r, bench, o.minN);
            p.beta = p.ticker === o.benchmark ? 1 : (s && s.varB > 0 ? s.cov / s.varB : null);
        });
        // Daily variance of the book from pairwise covariances; names without enough history stay out of the risk numbers.
        const R = pos.filter(p => isNum(p.vol));
        let v = 0;
        for (let i = 0; i < R.length; i++) {
            for (let j = 0; j < R.length; j++) {
                if (i === j) { v += (R[i].w * R[i].vol) ** 2; continue; }
                const s = pairStats(rets[R[i].ticker], rets[R[j].ticker], o.minN);
                if (s && isNum(s.corr)) v += R[i].w * R[j].w * s.corr * R[i].vol * R[j].vol;
            }
        }
        const vol = Math.sqrt(Math.max(v, 0));
        const standalone = R.reduce((a, p) => a + Math.abs(p.w) * p.vol, 0);
        // Diversification ratio squared ~ number of independent bets; above the name count means longs hedge shorts.
        const bets = vol > 0 ? (standalone / vol) ** 2 : null;
        const withBeta = pos.filter(p => isNum(p.beta));
        return {
            positions: pos.map(p => ({ ticker: p.ticker, sector: p.sector, weight: p.w, beta: p.beta, vol: p.vol })),
            nLong: pos.filter(p => p.side > 0).length,
            nShort: pos.filter(p => p.side < 0).length,
            gross: pos.reduce((a, p) => a + p.size, 0),
            net: pos.reduce((a, p) => a + p.w, 0),
            betaNet: withBeta.length ? withBeta.reduce((a, p) => a + p.w * p.beta, 0) : null,
            volDaily: R.length ? vol : null,
            var95: R.length ? Z95 * vol : null,
            nRisk: R.length,
            effectiveBets: isNum(bets) ? Math.min(bets, R.length) : null,
            hedged: isNum(bets) && bets > R.length + 1e-9,
        };
    }

    const Desk = { dailyReturns, pairStats, concentration, book };
    root.Desk = Desk;
    if (typeof module !== 'undefined' && module.exports) module.exports = Desk;
})(typeof window !== 'undefined' ? window : globalThis);
