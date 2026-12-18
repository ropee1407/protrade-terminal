// ProTrade dashboard: Overview, Deep Insight and Macro & Review tabs, including the Desk View.
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

// ---------- Desk View (v4.10): today's calls as one book, the way a risk desk reads it ----------
function deskBook() {
    if (!window.Desk || !appData.analysis || !appData.prices) return null;
    const A = appData.analysis.tickers || {};
    const sectors = (appData.watchlist && appData.watchlist.sectors) || {};
    const pp = (appData.portfolio && appData.portfolio.params) || {};
    const tickers = Object.keys(A);
    const rets = Desk.dailyReturns(appData.prices, [...new Set([...tickers, 'SPY'])], 60);
    const calls = tickers.map(t => ({ ticker: t, sector: sectors[t], bias: A[t].status === 'ไม่มีข้อมูล' ? null : A[t].bias, close: A[t].close, atr14: A[t].atr14 }));
    return {
        book: Desk.book(calls, rets, { riskPct: pp.risk_pct || 1, maxPosPct: pp.max_position_pct || 15, sectorCapPct: pp.sector_cap_pct || 40, maxGrossPct: pp.max_gross_pct || 100 }),
        conc: Desk.concentration(rets, tickers),
    };
}

// v4.11: the paper book still open from earlier calls, as the AI saw it before today's calls (meta.book_risk).
function openBookLine() {
    const br = appData.analysis && appData.analysis.meta && appData.analysis.meta.book_risk;
    if (!br) return '';
    const ob = br.open_book, at = br.attribution;
    const parts = [];
    if (ob) parts.push(`พอร์ตจำลองที่เปิดค้างจาก call ก่อนหน้า: long ${ob.n_long} / short ${ob.n_short} · net ${sgn(ob.net_pct, 0)} · beta-adjusted ${sgn(ob.beta_net_pct, 0)}${isNum(ob.var95_1d_pct) ? ` · VaR -${ob.var95_1d_pct.toFixed(1)}%` : ''}${isNum(ob.effective_bets) ? ` · ≈${ob.effective_bets.toFixed(1)} เดิมพันอิสระ` : ''}`);
    else parts.push('ไม่มีสถานะเปิดค้างจาก call ก่อนหน้า');
    if (at && isNum(at.market_share)) parts.push(`ผลงานที่ผ่านมา ${Math.round(at.market_share * 100)}% มาจากทิศตลาด`);
    return `<p class="text-[11px] text-slate-400 mt-2"><i class="ph-fill ph-robot text-purple-400 mr-1"></i>${parts.join(' · ')} — AI เห็นตัวเลขชุดนี้ก่อนตัดสินใจ (v4.11)</p>`;
}

function renderDesk() {
    const o = $('#ov-desk');
    if (!o) return;
    const head = `<div class="flex items-center justify-between gap-2 flex-wrap mb-3"><h3 class="text-sm font-bold text-white flex items-center gap-2"><i class="ph-fill ph-briefcase text-purple-400"></i> Desk View: ถ้าเปิดสถานะตาม call วันนี้ทั้งหมด</h3><span class="text-[10px] text-slate-500">ขนาดตามความผันผวนแบบเดียวกับพอร์ตจำลอง · ความเสี่ยงจากราคา 60 วันล่าสุด</span></div>`;
    const r = deskBook();
    const b = r && r.book, c = r && r.conc;
    if (!b) { o.innerHTML = head + '<p class="text-xs text-slate-500">วันนี้ไม่มี call bull/bear หรือยังโหลดราคาไม่ครบ</p>'; return; }
    const pc = (x, d = 0) => isNum(x) ? `${x > 0 ? '+' : ''}${(x * 100).toFixed(d)}%` : '—';
    const stat = (label, value, sub, cls = 'text-white') => `<div class="bg-slate-950 border border-slate-800 rounded p-2.5"><div class="text-[10px] text-slate-500 mb-0.5">${label}</div><div class="text-base font-mono font-bold ${cls}">${value}</div><div class="text-[10px] text-slate-500 mt-0.5">${sub}</div></div>`;
    const dirCls = x => !isNum(x) ? 'text-slate-400' : x > 0.25 ? 'text-emerald-400' : x < -0.25 ? 'text-red-400' : 'text-slate-200';
    const betsTxt = isNum(b.effectiveBets) ? (b.hedged ? `${b.nRisk}+` : `≈${b.effectiveBets.toFixed(1)}`) : '—';
    const top = c && c.top && c.top[0];
    const marketBet = isNum(b.betaNet) && Math.abs(b.betaNet) >= 0.3;
    const say = marketBet
        ? `พอร์ตนี้คือการเดิมพันว่าตลาดจะ<b>${b.betaNet < 0 ? 'ลง' : 'ขึ้น'}</b> มากกว่าการเลือกหุ้น — ถ้า SPY ${b.betaNet < 0 ? 'ขึ้น' : 'ลง'} 1% พอร์ตจะขาดทุน ≈ ${Math.abs(b.betaNet).toFixed(2)}%${isNum(b.effectiveBets) && !b.hedged && b.effectiveBets < b.nRisk / 2 ? ` และ ${b.nRisk} ตัวนี้เคลื่อนไหวเหมือนมีแค่ ~${b.effectiveBets.toFixed(1)} ตัว` : ''}`
        : `พอร์ตค่อนข้างเป็นกลางต่อตลาด (beta-adjusted net ${pc(b.betaNet)}) — กำไรขาดทุนจะมาจากการเลือกหุ้นเป็นหลัก`;
    o.innerHTML = head + `<div class="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-2">
            ${stat('Long / Short', `<span class="text-emerald-400">${b.nLong}</span> / <span class="text-red-400">${b.nShort}</span>`, `gross ${pc(b.gross)} ของเงินทุน`)}
            ${stat('Net exposure', pc(b.net), 'long − short', dirCls(b.net))}
            ${stat('Beta-adjusted net', pc(b.betaNet), 'ถ่วงด้วย beta ต่อ SPY', dirCls(b.betaNet))}
            ${stat('VaR 95% 1 วัน', isNum(b.var95) ? `-${(b.var95 * 100).toFixed(1)}%` : '—', 'วันแย่ 1 ใน 20 วัน', isNum(b.var95) && b.var95 > 0.03 ? 'text-red-400' : 'text-amber-300')}
            ${stat('เดิมพันอิสระจริง', `${betsTxt} <span class="text-xs text-slate-500 font-normal">/ ${b.nRisk}</span>`, b.hedged ? 'long กับ short หักล้างกัน' : 'หลังหักความสัมพันธ์กัน')}
            ${stat('คู่ที่ซ้ำกันที่สุด', top ? `${esc(top[0])}–${esc(top[1])}` : '—', top ? `correlation ${top[2].toFixed(2)}${c ? ` · เฉลี่ยทั้งลิสต์ ${c.avgCorr.toFixed(2)}` : ''}` : '', 'text-amber-300 text-sm')}
        </div>
        <div class="mt-3 p-2.5 rounded border text-xs ${marketBet ? 'border-amber-500/40 bg-amber-500/10 text-amber-200' : 'border-slate-700 bg-slate-950 text-slate-300'}"><i class="ph-fill ph-info mr-1"></i>${say}</div>
        ${openBookLine()}
        <p class="text-[10px] text-slate-500 mt-2">ไม่ใช่คำแนะนำการลงทุน · VaR แบบ parametric จากความผันผวนและ correlation 60 วัน ประเมินต่ำไปในวันที่ตลาดผันผวนผิดปกติ</p>`;
}

// ---------- Overview ----------
let ovSort = { key: null, dir: 1 };
const OV_COLS = [
    ['ticker', 'Ticker', 'left'], ['sector', 'Sector', 'left'], ['close', 'Close', 'right'],
    ['ret_1d', '1D', 'right'], ['ret_5d', '5D', 'right'], ['ret_20d', '20D', 'right'], ['rs', 'RS vs SPY', 'right'],
    ['rsi', 'RSI', 'right'], ['regime', 'Trend', 'left'], ['ai', 'AI', 'left'], ['quant', 'Rules', 'left'], ['earn', 'งบอีก', 'right'], ['mos', 'MoS (VI)', 'right'], ['tr', 'Hit rate', 'right']
];

function overviewRows() {
    const A = (appData.analysis && appData.analysis.tickers) || {};
    const sectors = (appData.watchlist && appData.watchlist.sectors) || {};
    const tr = trackRecord();
    const syms = [...new Set([...Object.keys(A), ...wl])];
    return syms.map(t => {
        const d = A[t] || {};
        const f = featuresFor(t);
        const tt = tr.byTicker[t];
        return {
            ticker: t, sector: sectors[t] || '', close: isNum(d.close) ? d.close : (closeSeries(t).slice(-1)[0] || [])[1],
            ret_1d: f.ret_1d, ret_5d: f.ret_5d, ret_20d: f.ret_20d, rs: f.rs_20d_vs_spy, rsi: d.rsi14,
            regime: f.trend_regime, ai: d.status === 'ไม่มีข้อมูล' ? null : d.bias, conf: d.confidence,
            quant: d.quant ? d.quant.bias : null, tr: tt ? tt.rate : null, trN: tt ? tt.n : 0, trH: tt ? tt.hits : 0,
            earn: d.events && isNum(d.events.trading_days_to_earnings) ? d.events.trading_days_to_earnings : null,
            earnDate: d.events ? d.events.earnings_date : null, earnIn: !!d.earnings_in_window,
            mos: (() => { const x = appData.valuation && appData.valuation.tickers && appData.valuation.tickers[t]; return x && x.kind === 'stock' ? x.margin_of_safety_pct : null; })()
        };
    });
}

function renderOverview() {
    const rows = overviewRows();
    const tr = trackRecord();
    const cnt = (k, v) => rows.filter(r => r[k] === v).length;
    const both = rows.filter(r => r.ai && r.quant);
    const agree = both.filter(r => r.ai === r.quant).length;
    const breadthUp = rows.filter(r => isNum(r.ret_1d) && r.ret_1d > 0).length;
    const withRet = rows.filter(r => isNum(r.ret_1d)).length;
    const card = (title, body, sub, icon) => `<div class="card p-4 shadow-lg"><div class="text-[10px] uppercase tracking-wider text-slate-500 mb-2 flex items-center gap-1"><i class="ph-fill ${icon}"></i> ${title}</div><div class="text-sm text-white font-mono">${body}</div><div class="text-[10px] text-slate-500 mt-1">${sub}</div></div>`;
    const dirTxt = tr.dir.n ? `<span class="${tr.dir.ai >= tr.dir.bull ? 'text-emerald-400' : 'text-red-400'} font-bold text-lg">${pctTxt(tr.dir.ai)}</span> <span class="text-slate-500 text-xs">vs ซื้อตลอด ${pctTxt(tr.dir.bull)}</span>` : '<span class="text-slate-500">รอข้อมูล</span>';
    $('#ov-summary').innerHTML = [
        card('มุมมอง AI', `<span class="text-emerald-400">${cnt('ai', 'bull')} Bull</span> · <span class="text-red-400">${cnt('ai', 'bear')} Bear</span> · <span class="text-amber-400">${cnt('ai', 'neutral')} Neutral</span>`, 'จาก analysis.json รอบล่าสุด', 'ph-robot'),
        card('Rules Baseline', both.length ? `<span class="text-emerald-400">${cnt('quant', 'bull')} Bull</span> · <span class="text-red-400">${cnt('quant', 'bear')} Bear</span> · <span class="text-amber-400">${cnt('quant', 'neutral')} Neutral</span>` : '<span class="text-slate-500">เริ่มบันทึกตั้งแต่ v4.3</span>', both.length ? `AI เห็นตรงกับกฎ ${agree}/${both.length} ตัว` : 'กฎตายตัว: เทรนด์ SMA20/50 + RSI', 'ph-ruler'),
        card('Breadth วันล่าสุด', withRet ? `<span class="text-lg font-bold ${breadthUp * 2 >= withRet ? 'text-emerald-400' : 'text-red-400'}">${breadthUp}/${withRet}</span> <span class="text-xs text-slate-500">ตัวปิดบวก</span>` : '—', 'จากราคาปิดใน data/prices', 'ph-chart-bar'),
        card('ความแม่นยำทิศทาง AI', dirTxt, tr.dir.n ? `${tr.dir.n} calls ที่ปิดผลแล้ว · ดูแท็บ Track Record` : 'ยังไม่มีผลที่ครบกำหนด', 'ph-target')
    ].join('');
    renderDesk();

    if (ovSort.key) {
        const k = ovSort.key, dir = ovSort.dir;
        rows.sort((a, b) => {
            const x = a[k], y = b[k];
            if (x == null && y == null) return 0; if (x == null) return 1; if (y == null) return -1;
            return (typeof x === 'number' ? x - y : String(x).localeCompare(String(y))) * dir;
        });
    }
    const th = OV_COLS.map(([k, l, al]) => `<th data-k="${k}" class="px-3 py-2 text-${al} font-semibold text-slate-400 cursor-pointer select-none hover:text-white">${l}${ovSort.key === k ? (ovSort.dir > 0 ? ' ▲' : ' ▼') : ''}</th>`).join('');
    const body = rows.map(r => {
        const [rg, rgc] = REGIME[r.regime] || REGIME.unknown;
        const agreeIcon = r.ai && r.quant ? (r.ai === r.quant ? '<i class="ph-bold ph-check text-emerald-500 ml-1" title="ตรงกับ Rules"></i>' : '<i class="ph-bold ph-x text-amber-500 ml-1" title="ต่างจาก Rules"></i>') : '';
        return `<tr data-t="${esc(r.ticker)}" class="border-t border-slate-800/70 hover:bg-slate-800/40 cursor-pointer ${r.ticker === cur ? 'bg-blue-600/10' : ''}">
            <td class="px-3 py-2 font-bold text-white">${esc(r.ticker)}</td>
            <td class="px-3 py-2 text-slate-400 font-sans">${esc(r.sector || '—')}</td>
            <td class="px-3 py-2 text-right text-slate-200">${num(r.close)}</td>
            <td class="px-3 py-2 text-right" style="${heat(r.ret_1d, 3)}">${sgn(r.ret_1d)}</td>
            <td class="px-3 py-2 text-right" style="${heat(r.ret_5d, 6)}">${sgn(r.ret_5d)}</td>
            <td class="px-3 py-2 text-right" style="${heat(r.ret_20d, 12)}">${sgn(r.ret_20d)}</td>
            <td class="px-3 py-2 text-right ${isNum(r.rs) ? (r.rs >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-600'}">${sgn(r.rs, 1, 'pp')}</td>
            <td class="px-3 py-2 text-right ${isNum(r.rsi) ? (r.rsi >= 70 ? 'text-red-400' : r.rsi <= 30 ? 'text-emerald-400' : 'text-slate-300') : 'text-slate-600'}">${isNum(r.rsi) ? r.rsi.toFixed(0) : '—'}</td>
            <td class="px-3 py-2 font-sans ${rgc}">${rg}</td>
            <td class="px-3 py-2">${chip(r.ai, isNum(r.conf) ? ` ${r.conf}%` : '')}</td>
            <td class="px-3 py-2">${chip(r.quant)}${agreeIcon}</td>
            <td class="px-3 py-2 text-right ${r.earnIn ? 'text-amber-400 font-bold' : isNum(r.earn) && r.earn <= 10 ? 'text-amber-300' : 'text-slate-500'}" title="${esc(r.earnDate || 'ไม่มีวันประกาศงบ (ETF หรือยังไม่ประกาศ)')}">${isNum(r.earn) ? `${r.earn} วัน${r.earnIn ? ' <i class="ph-fill ph-lightning"></i>' : ''}` : '—'}</td>
            <td class="px-3 py-2 text-right ${isNum(r.mos) ? (r.mos >= 30 ? 'text-emerald-400 font-bold' : r.mos >= 0 ? 'text-emerald-300' : 'text-red-400') : 'text-slate-600'}" title="Margin of safety จากมูลค่าที่แท้จริง (แท็บ Value)">${isNum(r.mos) ? sgn(r.mos, 0) : '—'}</td>
            <td class="px-3 py-2 text-right ${r.trN ? (r.tr >= 0.5 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-600'}" title="${r.trH}/${r.trN} calls">${r.trN ? `${pctTxt(r.tr)} <span class="text-slate-600">(${r.trN})</span>` : '—'}</td>
        </tr>`;
    }).join('');
    const tbl = $('#ov-table');
    tbl.innerHTML = `<thead class="bg-slate-950/60"><tr>${th}</tr></thead><tbody>${body || `<tr><td colspan="${OV_COLS.length}" class="text-center text-slate-500 py-10">กำลังโหลดข้อมูล...</td></tr>`}</tbody>`;
    tbl.querySelectorAll('th').forEach(h => h.onclick = () => {
        const k = h.dataset.k;
        ovSort = ovSort.key === k ? { key: k, dir: -ovSort.dir } : { key: k, dir: ['ticker', 'sector', 'regime', 'ai', 'quant'].includes(k) ? 1 : -1 };
        renderOverview();
    });
    tbl.querySelectorAll('tbody tr[data-t]').forEach(tr => tr.onclick = () => {
        const t = tr.dataset.t;
        if (!wl.includes(t)) { wl.push(t); try { localStorage.setItem('protrade_watchlist', JSON.stringify(wl)); } catch (e) {} }
        pick(t); setTab('insight');
    });
}

function renderInsight() {
    const o = $('#ins');
    const data = appData.analysis && appData.analysis.tickers ? appData.analysis.tickers[cur] : null;

    if (!data) {
        o.innerHTML = `<div class="card p-8 text-center flex flex-col items-center justify-center border-dashed border-slate-700 bg-slate-900/50 min-h-[300px]"><i class="ph-duotone ph-robot text-4xl text-slate-600 mb-2"></i><p class="text-slate-400">ยังไม่ได้วิเคราะห์ <span class="text-white">${esc(cur)}</span></p></div>`;
        return;
    }

    if (data.status === 'ไม่มีข้อมูล') {
        o.innerHTML = `<div class="card p-8 text-center flex flex-col items-center justify-center border-slate-700 bg-slate-800/40 text-slate-400 min-h-[300px]">
            <i class="ph-duotone ph-prohibit text-4xl text-slate-500 mb-2"></i>
            <h4 class="text-base font-bold text-slate-300 mb-1">${esc(cur)} — ไม่มีข้อมูล</h4>
            <p class="text-xs text-slate-500">${esc(data.reason || 'ไม่สามารถดึงข้อมูลราคาหรือยืนยันความถูกต้องได้ในรอบนี้')}</p>
        </div>`;
        return;
    }

    const [b, c] = BI[data.bias] || BI['neutral'];
    const lvls = data.levels || {};
    const f = featuresFor(cur);
    const tr = trackRecord();
    const tt = tr.byTicker[cur];
    const capped = isNum(data.confidence_raw) && data.confidence_raw !== data.confidence;
    const q = data.quant;
    const ev = data.events || {};
    const heads = Array.isArray(ev.headlines) ? ev.headlines : [];
    const [rg, rgc] = REGIME[f.trend_regime] || REGIME.unknown;
    const stats = [
        ['1 วัน', sgn(f.ret_1d), f.ret_1d], ['5 วัน', sgn(f.ret_5d), f.ret_5d], ['20 วัน', sgn(f.ret_20d), f.ret_20d], ['60 วัน', sgn(f.ret_60d), f.ret_60d],
        ['RS vs SPY (20D)', sgn(f.rs_20d_vs_spy, 1, 'pp'), f.rs_20d_vs_spy],
        ['RSI 14', isNum(data.rsi14) ? data.rsi14.toFixed(0) : '—', null],
        ['Bollinger %B', isNum(f.bb_pctb) ? f.bb_pctb.toFixed(2) : '—', null],
        ['ห่าง SMA50', sgn(f.dist_sma50_atr, 1, ' ATR'), f.dist_sma50_atr],
        ['ห่าง SMA200', sgn(f.dist_sma200_atr, 1, ' ATR'), f.dist_sma200_atr],
        ['ผันผวน 20D (ต่อปี)', isNum(f.rvol_20d_ann_pct) ? f.rvol_20d_ann_pct.toFixed(0) + '%' : '—', null],
        ['จากจุดสูงสุด 1 ปี', sgn(f.pct_from_high, 1), f.pct_from_high],
        ['Volume / เฉลี่ย 20D', isNum(data.vol_ratio_20d) ? data.vol_ratio_20d.toFixed(2) + 'x' : '—', null]
    ].filter(([, v]) => v !== '—');

    o.innerHTML = `
        <div class="card p-5 lg:p-6 shadow-lg relative overflow-hidden">
            <div class="absolute top-0 right-0 w-32 h-32 bg-blue-500/5 rounded-full blur-3xl -mr-10 -mt-10"></div>
            <div class="flex flex-wrap items-center gap-3 mb-6 relative z-10">
                <span class="px-3 py-1.5 rounded-md border font-bold text-sm shadow-sm ${c}">${b}</span>
                <span class="font-mono text-sm px-2 py-1 bg-slate-800 rounded text-slate-300 border border-slate-700" ${capped ? `title="AI ให้ ${data.confidence_raw}% แต่ถูกจำกัดตามผลงานจริงใน Track Record"` : ''}>มั่นใจ <span class="text-white font-bold">${data.confidence || 0}%</span>${capped ? ` <span class="text-[10px] text-amber-400">(AI ${data.confidence_raw}% → จำกัด)</span>` : ''} / กรอบ <span class="text-white">${esc(data.horizon || '-')}</span></span>
                ${isNum(data.confidence_calibrated) ? `<span class="font-mono text-xs px-2 py-1 rounded border ${data.confidence_calibrated < (data.confidence || 0) - 5 ? 'bg-amber-500/10 border-amber-500/40 text-amber-300' : 'bg-slate-950 border-slate-800 text-slate-400'}" title="call แบบ bull/bear ในอดีตที่ AI ให้ความมั่นใจระดับเดียวกันนี้ ทายทิศถูกจริงกี่ % (ปรับตามจำนวนวันที่มีข้อมูลแล้ว) — ดูตารางในแท็บ Track Record">ผลจริงระดับนี้ ≈ ${data.confidence_calibrated}%</span>` : ''}
                ${q ? `<span class="text-xs px-2 py-1 bg-slate-950 rounded border border-slate-800 text-slate-400 flex items-center gap-1.5" title="${esc(q.rule || '')}">Rules: ${chip(q.bias)} ${q.bias === data.bias ? '<span class="text-emerald-400">ตรงกัน</span>' : '<span class="text-amber-400">ต่างกัน</span>'}</span>` : ''}
                ${stateBaseChip(data.state_base)}
                <span class="text-xs px-2 py-1 bg-slate-950 rounded border border-slate-800 ${rgc}">เทรนด์: ${rg}</span>
                ${ev.earnings_date ? `<span class="text-xs px-2 py-1 rounded border ${data.earnings_in_window ? 'bg-amber-500/10 border-amber-500/50 text-amber-300' : 'bg-slate-950 border-slate-800 text-slate-400'}" title="${data.earnings_in_window ? 'งบออกภายในกรอบเวลาของ call นี้ — confidence ถูกจำกัด' : ''}"><i class="ph-fill ph-calendar-star mr-1"></i>งบ ${esc(ev.earnings_date)}${isNum(ev.trading_days_to_earnings) ? ` (อีก ${ev.trading_days_to_earnings} วันทำการ)` : ''}</span>` : ''}
                ${data.analysis_mode ? `<span class="font-mono text-[10px] uppercase px-2 py-1 bg-slate-950 rounded text-slate-400 border border-slate-800">Mode: ${esc(data.analysis_mode)}</span>` : ''}
                <div class="sm:ml-auto flex flex-col items-end"><span class="text-sm font-mono font-bold text-white">ปิด ${num(data.close)}</span><span class="text-[10px] text-slate-500">Source: ${esc(data.source || '-')}</span></div>
            </div>
            <div class="grid grid-cols-3 gap-3 font-mono text-center mb-6 relative z-10">
                ${[['แนวรับ (Support)', lvls.support, 'text-emerald-400'], ['แนวต้าน (Resistance)', lvls.resistance, 'text-red-400'], ['จุดยอมแพ้ (Invalidation)', lvls.invalidation, 'text-amber-400']].map(([l, v, k]) => `<div class="bg-slate-950 border border-slate-800 rounded-lg p-3 shadow-inner flex flex-col justify-center"><div class="text-[10px] sm:text-xs text-slate-500 mb-1 leading-tight">${l}</div><div class="${k} font-bold text-base sm:text-lg">${num(v)}</div></div>`).join('')}
            </div>
            ${stats.length ? `<div class="relative z-10 grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-2 mb-6">${stats.map(([l, v, raw]) => `<div class="bg-slate-950/70 border border-slate-800 rounded p-2"><div class="text-[10px] text-slate-500 leading-tight">${l}</div><div class="font-mono text-sm font-bold ${isNum(raw) ? (raw > 0 ? 'text-emerald-400' : raw < 0 ? 'text-red-400' : 'text-slate-300') : 'text-slate-200'}">${v}</div></div>`).join('')}</div>` : ''}
            <div class="relative z-10 grid grid-cols-1 md:grid-cols-2 gap-4 bg-slate-900/50 p-4 rounded-lg border border-slate-800/50">
                <div>${list('<i class="ph-fill ph-check-circle text-emerald-500 mr-1"></i> เหตุผลที่สนับสนุนมุมมองนี้', data.reasons)}</div>
                <div>${list('<i class="ph-fill ph-warning text-red-500 mr-1"></i> ความเสี่ยง / ข้อโต้แย้ง', data.risks)}</div>
            </div>
            ${tt ? `<div class="mt-4 text-xs font-mono text-slate-400 relative z-10"><i class="ph ph-clock-counter-clockwise mr-1"></i>สถิติ AI กับ ${esc(cur)}: ถูก <span class="${tt.rate >= 0.5 ? 'text-emerald-400' : 'text-red-400'} font-bold">${tt.hits}/${tt.n}</span> (${pctTxt(tt.rate)}) — ${tt.n < 10 ? 'ตัวอย่างยังน้อย อย่าเพิ่งเชื่อมาก' : 'ใช้ประกอบการตัดสินใจ'}</div>` : ''}
            ${data.catalyst ? `<div class="mt-5 p-3 border-l-2 border-blue-500 bg-blue-900/10 text-sm relative z-10"><b class="text-blue-400">ตัวเร่ง (Catalyst):</b> <span class="text-slate-300">${esc(data.catalyst)}</span></div>` : ''}
            ${heads.length ? `<div class="mt-5 relative z-10"><h4 class="text-xs font-bold text-slate-400 mb-2 flex items-center gap-1.5"><i class="ph-duotone ph-newspaper text-sky-400"></i> พาดหัวข่าวที่ AI เห็นรอบนี้ <span class="font-normal text-slate-600">(Yahoo Finance — บางข่าวเป็นบทความความเห็น)</span></h4><ul class="space-y-1">${heads.map(h => `<li class="text-xs text-slate-300 flex gap-2"><span class="font-mono text-slate-600 shrink-0">${esc(h.published || '')}</span><span>${esc(h.title || '')}${h.publisher ? ` <span class="text-slate-500">· ${esc(h.publisher)}</span>` : ''}</span></li>`).join('')}</ul></div>` : ''}
            ${data.long_term ? `<div class="mt-5 pt-5 border-t border-slate-800 relative z-10"><h4 class="text-sm font-bold text-slate-300 mb-2 flex items-center gap-2"><i class="ph-duotone ph-binoculars text-purple-400"></i> มุมมองระยะยาว (Long Term)</h4><p class="text-sm text-slate-400 mb-2">${esc(data.long_term.view || '')}</p>${data.long_term.zone ? `<p class="text-sm font-mono"><span class="text-slate-500">โซนสะสม:</span> <span class="text-purple-400 font-bold">${esc(data.long_term.zone)}</span></p>` : ''}</div>` : ''}
            ${data.yesterday && data.yesterday.call ? `<div class="mt-4 pt-4 border-t border-slate-800/60 flex items-center justify-between text-xs text-slate-400 font-mono"><span>ผลรอบก่อน (${esc(data.yesterday.call)}): <strong class="uppercase text-white">${esc(data.yesterday.result || 'n/a')}</strong></span><span>${esc(data.yesterday.note || '')}</span></div>` : ''}
        </div>
    `;
}

function renderReview() {
    const rev = appData.analysis && appData.analysis.market_review ? appData.analysis.market_review : {};
    $('#macro-output').innerHTML = rev.macro_md ? parseMdSafe(rev.macro_md) : '<p class="text-slate-500 text-center text-sm py-4">รอรายงาน Macro Sentinel จาก data/analysis.json</p>';
    $('#daily-review-output').innerHTML = `<div class="space-y-6"><div>${rev.analyst_md ? parseMdSafe(rev.analyst_md) : '<p class="text-slate-500 text-sm">รอรายงาน Analyst</p>'}</div><div class="bg-slate-800/30 p-4 rounded-lg border border-slate-700/50">${rev.critic_md ? parseMdSafe(rev.critic_md) : '<p class="text-slate-500 text-sm">รอรายงาน Critic</p>'}</div></div>`;
}
