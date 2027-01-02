// ProTrade dashboard: Track Record & Risk tab: scoring, paper portfolios, risk tables, attribution, equity charts.
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

// Equity curves as a small inline SVG (no chart library): % change from each strategy's start.
function equityChart(series, height = 190) {
    const live = series.filter(s => s.points && s.points.length > 1);
    if (!live.length) return '<p class="text-xs text-slate-500 py-6 text-center">ยังไม่มีข้อมูลพอสำหรับกราฟ</p>';
    const dates = [...new Set(live.flatMap(s => s.points.map(p => p[0])))].sort();
    const xi = Object.fromEntries(dates.map((d, i) => [d, i]));
    const pct = s => s.points.map(([d, v]) => [d, (v / s.points[0][1] - 1) * 100]);
    const all = live.flatMap(s => pct(s).map(p => p[1]));
    let lo = Math.min(0, ...all), hi = Math.max(0, ...all);
    if (hi - lo < 1) { hi += 0.5; lo -= 0.5; }
    const W = 600, H = height, pad = 4;
    const x = d => pad + (dates.length > 1 ? xi[d] / (dates.length - 1) : 0) * (W - 2 * pad);
    const y = v => pad + (hi - v) / (hi - lo) * (H - 2 * pad);
    const lines = live.map(s => `<polyline fill="none" stroke="${s.color}" stroke-width="${s.width || 1.8}" ${s.dash ? 'stroke-dasharray="4 3"' : ''} points="${pct(s).map(([d, v]) => `${x(d).toFixed(1)},${y(v).toFixed(1)}`).join(' ')}"/>`).join('');
    const legend = live.map(s => { const p = pct(s); const last = p[p.length - 1][1]; return `<span class="flex items-center gap-1"><span class="inline-block w-3 h-0.5" style="background:${s.color}"></span>${esc(s.name)} <b class="${last >= 0 ? 'text-emerald-400' : 'text-red-400'}">${sgn(last, 1)}</b></span>`; }).join('');
    return `<div class="flex flex-wrap gap-x-4 gap-y-1 text-[11px] text-slate-300 mb-2">${legend}</div>
        <svg viewBox="0 0 ${W} ${H}" class="w-full h-auto bg-slate-950/60 rounded border border-slate-800" preserveAspectRatio="none">
            <line x1="0" x2="${W}" y1="${y(0).toFixed(1)}" y2="${y(0).toFixed(1)}" stroke="#334155" stroke-width="1"/>${lines}
        </svg>
        <div class="flex justify-between text-[10px] text-slate-500 font-mono mt-1"><span>${esc(dates[0])}</span><span>สูงสุด ${sgn(hi, 1)} · ต่ำสุด ${sgn(lo, 1)}</span><span>${esc(dates[dates.length - 1])}</span></div>`;
}

let btSource = 'uni';  // backtest shown by default: the less hand-picked large-cap universe



// Risk table under each paper portfolio (v4.10): what a risk desk reads before the return.
function riskTable(rows) {
    const rs = rows.filter(r => r[2] && r[2].risk);
    if (!rs.length) return '';
    const f = (x, d = 2) => isNum(x) ? x.toFixed(d) : '—';
    const short = rs.find(r => r[2].risk.too_short);
    const cell = (x, good, d = 2) => `<td class="text-right ${!isNum(x) ? 'text-slate-500' : good(x) ? 'text-emerald-400' : 'text-red-400'}">${f(x, d)}</td>`;
    return `<div class="overflow-x-auto"><table class="w-full text-xs font-mono mt-3 whitespace-nowrap"><thead class="text-slate-500"><tr>
            <th class="text-left font-normal pr-3">ความเสี่ยง</th><th class="text-right font-normal" title="ผลตอบแทนต่อความผันผวน ต่อปี">Sharpe</th><th class="text-right font-normal" title="เหมือน Sharpe แต่นับแค่ขาลง">Sortino</th><th class="text-right font-normal">Vol/ปี</th><th class="text-right font-normal" title="ขยับตาม SPY กี่เท่า">Beta</th><th class="text-right font-normal" title="long − short เฉลี่ย">สุทธิ</th><th class="text-right font-normal" title="กำไรรวม ÷ ขาดทุนรวม">PF</th><th class="text-right font-normal">ค่าเทรด</th></tr></thead><tbody>
        ${rs.map(([name, color, s]) => { const k = s.risk; return `<tr class="border-t border-slate-800"><td class="py-1.5 pr-3"><span class="inline-block w-2 h-2 rounded-full mr-1.5" style="background:${color}"></span>${name}</td>
            ${cell(k.sharpe, x => x >= 0.5)}${cell(k.sortino, x => x >= 0.5)}
            <td class="text-right text-slate-300">${isNum(k.ann_vol_pct) ? k.ann_vol_pct.toFixed(1) + '%' : '—'}</td>
            <td class="text-right text-slate-300">${f(k.beta)}</td>
            <td class="text-right ${isNum(k.avg_net_exposure_pct) ? (Math.abs(k.avg_net_exposure_pct) > 50 ? 'text-amber-300' : 'text-slate-300') : 'text-slate-500'}">${isNum(k.avg_net_exposure_pct) ? sgn(k.avg_net_exposure_pct, 0) : '—'}</td>
            ${cell(k.profit_factor, x => x >= 1)}
            <td class="text-right text-slate-400">${isNum(s.costs_paid_pct) ? '-' + s.costs_paid_pct.toFixed(2) + '%' : '—'}</td></tr>`; }).join('')}
        </tbody></table></div>
        ${short ? `<p class="text-[10px] text-amber-400/80 mt-1">Sharpe/Sortino จากข้อมูลแค่ ${short[2].risk.days} วัน (ต่ำกว่า 60 วัน) — ตัวเลขยังแกว่งมาก อย่าใช้ตัดสิน</p>` : ''}`;
}

// v4.19 forward test: fixed rule plans recorded each month and valued only on later real closes
// (scripts/forward_test.py). Nothing here is a backtest; the record starts on the day it went live.
function renderForward() {
    const o = $('#forward-output');
    if (!o) return;
    const fw = appData.forward;
    const head = '<h3 class="text-lg font-bold text-white flex items-center gap-2 mb-1"><i class="ph-fill ph-target text-amber-400"></i> ทดสอบกับอนาคตจริง: แผนไหนชนะ SPY</h3>';
    if (!fw || !fw.plans || !fw.summary) { o.innerHTML = head + '<p class="text-sm text-slate-500 py-4">เริ่มบันทึกในรอบที่บอทรันครั้งถัดไป (v4.19)</p>'; return; }
    const COL = ['#94a3b8', '#fbbf24', '#34d399', '#60a5fa', '#c084fc', '#f472b6', '#f87171'];
    const keys = Object.keys(fw.plans);
    const sm = fw.summary;
    const sign = v => v == null ? '—' : `${v > 0 ? '+' : ''}${Number(v).toFixed(2)}%`;
    const cls = v => v == null ? 'text-slate-500' : v > 0 ? 'text-emerald-400' : v < 0 ? 'text-red-400' : 'text-slate-300';
    const prior = p => p ? `${p.design != null ? p.design.toFixed(1) + '%' : '—'} / ${p.holdout != null ? p.holdout.toFixed(1) + '%' : '—'}` : '—';
    const hold = p => Object.entries(p.holdings || {}).slice(0, 10).map(([s, w]) => `${esc(s)} ${Math.round(w * 100)}%`).join(' · ');
    const rows = keys.map((k, i) => {
        const p = fw.plans[k], s = sm[k] || {};
        return `<tr class="border-t border-slate-800/60 align-top">
            <td class="py-2 pr-2"><span class="inline-block w-2 h-2 rounded-full mr-1" style="background:${COL[i % COL.length]}"></span><span class="text-white">${esc(k)}</span><div class="text-[10px] text-slate-500">${esc(p.desc || '')}</div><div class="text-[10px] text-slate-400 font-mono">${hold(p)}</div></td>
            <td class="text-right font-mono ${cls(s.return_pct)}">${sign(s.return_pct)}</td>
            <td class="text-right font-mono ${cls(s.vs_spy_pct)}">${k === 'SPY' ? '—' : sign(s.vs_spy_pct)}</td>
            <td class="text-right font-mono text-slate-500 text-[10px]">${prior(p.prior_cagr_pct)}</td>
            <td class="text-right font-mono text-slate-300 whitespace-nowrap">${k === 'SPY' || !yearsToTell(p.te_pct) ? '—' : yearsToTell(p.te_pct) + ' ปี'}</td></tr>`;
    }).join('');
    const days = (sm.SPY && sm.SPY.days) || 0;
    o.innerHTML = head + `<p class="text-[10px] text-slate-500 mb-3">เริ่ม ${esc(fw.started)} · ถึง ${esc(fw.asof)} · ${days} วันทำการ · จัดพอร์ตใหม่ต้นเดือนจากราคาถึงสิ้นเดือนก่อน ค่าซื้อขาย ${esc(fw.cost_bps)} bps ต่อข้าง · ประวัติไม่ถูกเขียนทับ</p>
        ${equityChart(keys.map((k, i) => ({ name: k, color: COL[i % COL.length], points: fw.plans[k].curve, dash: k === 'SPY', width: k === 'SPY' ? 2.4 : 1.6 })))}
        <div class="overflow-x-auto mt-3"><table class="w-full text-xs"><thead><tr class="text-slate-500 text-[10px]"><th class="text-left font-normal">แผน / ถืออยู่ตอนนี้</th><th class="text-right font-normal">ผลตั้งแต่เริ่ม</th><th class="text-right font-normal">เทียบ SPY</th><th class="text-right font-normal">ย้อนหลัง/ปี<br>2006–17 / 2018–26</th><th class="text-right font-normal" title="ถ้าแผนนี้เก่งกว่า SPY จริงปีละ 2% ต้องเก็บผลกี่ปีจึงแยกจากโชคได้ (t = 2)">ต้องดูกี่ปี</th></tr></thead><tbody>${rows}</tbody></table></div>
        ${keys.some(k => yearsToTell((fw.plans[k] || {}).te_pct)) ? `<p class="text-[11px] text-slate-400 mt-2"><i class="ph-fill ph-hourglass-medium text-amber-400 mr-1"></i>ต้องดูกี่ปี = ถ้าแผนนั้นเก่งกว่า SPY จริงปีละ 2% ต้องเก็บผลกี่ปีความต่างจึงจะเกินระดับที่โชคทำได้ (t = 2) คิดจากความแกว่งของผลต่างกับ SPY ช่วง 2006–2026 แผนส่วนใหญ่ต้องใช้นานกว่าช่วงลงทุนทั้งชีวิต จึงตัดสินจากผลไม่กี่เดือนหรือไม่กี่ปีไม่ได้ ซึ่งเป็นเหตุผลที่แกนหลักควรเป็น SPY ที่ค่าธรรมเนียมต่ำ</p>` : ''}
        <p class="text-[10px] ${days < 250 ? 'text-amber-400' : 'text-slate-500'} mt-3"><i class="ph ph-info mr-1"></i>${days < 250 ? `ยังไม่ถึง 1 ปี (${days}/250 วัน) ผลช่วงสั้นเป็นดวงได้มาก อย่าเพิ่งสรุปว่าแผนไหนชนะ` : 'ดูผลรวมหลายปีประกอบ ช่วงสั้นยังเป็นดวงได้'} · ตัวเลขย้อนหลังมาจากการทดสอบก่อนเริ่ม: ช่วง 2018–26 ไม่มีแผนไหนชนะ SPY · บันทึกจำลอง ไม่ใช่คำแนะนำการลงทุน</p>` + dcaSection(fw);
}

// v4.20 monthly-savings plans in baht (scripts/dca_plans.py): generic amounts, same forward-only rules
function dcaSection(fw) {
    const d = fw && fw.dca;
    const head = '<h4 class="text-sm font-bold text-white mt-6 pt-4 border-t border-slate-800 flex items-center gap-2"><i class="ph ph-wallet text-emerald-400"></i> ออมรายเดือน (DCA) คิดเป็นเงินบาท</h4>';
    if (!d || !d.summary || !Object.keys(d.summary).length) return head + '<p class="text-xs text-slate-500 py-2">เริ่มบันทึกในรอบที่บอทรันครั้งถัดไป (v4.20)</p>';
    const COL = ['#94a3b8', '#60a5fa', '#34d399', '#c084fc', '#f472b6', '#fbbf24'];
    const keys = Object.keys(d.plans);
    const baht = v => v == null ? '—' : Math.round(v).toLocaleString('en-US');
    const sign = (v, suf = '%') => v == null ? '—' : `${v > 0 ? '+' : ''}${Number(v).toFixed(2)}${suf}`;
    const cls = v => v == null ? 'text-slate-500' : v > 0 ? 'text-emerald-400' : v < 0 ? 'text-red-400' : 'text-slate-300';
    const rows = keys.map((k, i) => {
        const p = d.plans[k], s = d.summary[k] || {};
        return `<tr class="border-t border-slate-800/60 align-top"><td class="py-2 pr-2"><span class="inline-block w-2 h-2 rounded-full mr-1" style="background:${COL[i % COL.length]}"></span><span class="text-white">${esc(k)}</span><div class="text-[10px] text-slate-500">${esc(p.desc || '')}</div></td>
            <td class="text-right font-mono text-slate-300">${baht(s.paid_thb)}</td><td class="text-right font-mono text-white">${baht(s.value_thb)}</td>
            <td class="text-right font-mono ${cls(s.gain_pct)}">${sign(s.gain_pct)}</td><td class="text-right font-mono ${cls(s.irr_pct)}">${sign(s.irr_pct)}</td>
            <td class="text-right font-mono ${cls(s.vs_dca_spy_thb)}">${k === 'DCA_SPY' ? '—' : (s.vs_dca_spy_thb == null ? '—' : `${s.vs_dca_spy_thb > 0 ? '+' : ''}${baht(s.vs_dca_spy_thb)}`)}</td></tr>`;
    }).join('');
    return head + `<p class="text-[10px] text-slate-500 mb-2">ตัวอย่าง: เริ่ม ${baht(d.initial_thb)} บาท แล้วออมเดือนละ ${baht(d.monthly_thb)} บาท (ต้นเดือน) ซื้อตามสัดส่วนเป้าหมาย ปรับกลับเป้าหมายทุกมกราคม · แลกเงินด้วย USD/THB วันนั้น ${d.fx ? `(ล่าสุด ${Number(d.fx[1]).toFixed(2)})` : ''} · จำนวนเงินไม่ใช่ของใคร ขยายเท่าไรอันดับก็ไม่เปลี่ยน</p>
        ${equityChart(keys.map((k, i) => ({ name: k, color: COL[i % COL.length], points: d.plans[k].ratio_curve, dash: k === 'DCA_SPY', width: k === 'DCA_SPY' ? 2.4 : 1.6 })), 160)}
        <p class="text-[10px] text-slate-500 mt-1">กราฟ = มูลค่าเทียบเงินที่ใส่ไปทั้งหมด (กำไร/ขาดทุนสะสม %)</p>
        <div class="overflow-x-auto mt-2"><table class="w-full text-xs"><thead><tr class="text-slate-500 text-[10px]"><th class="text-left font-normal">แผนออม</th><th class="text-right font-normal">ใส่ไป (฿)</th><th class="text-right font-normal">มูลค่า (฿)</th><th class="text-right font-normal">กำไร</th><th class="text-right font-normal">ต่อปี (IRR)</th><th class="text-right font-normal">เทียบออม SPY (฿)</th></tr></thead><tbody>${rows}</tbody></table></div>
        <p class="text-[10px] text-slate-500 mt-2"><i class="ph ph-info mr-1"></i>ผลต่อปีจะแสดงเมื่อครบ 1 เดือน · ไม่รวมค่าธรรมเนียมกองทุนและค่าแลกเงิน · บันทึกจำลอง ไม่ใช่คำแนะนำการลงทุน</p>`;
}

// v4.28: the AI book split into its long calls and its short calls, each run as its own paper book.
function sideSplit(lv) {
    const L = lv.ai_long, S = lv.ai_short;
    if (!L && !S) return '';
    const f = x => isNum(x) ? (x > 0 ? '+' : '') + x.toFixed(2) + '%' : '—';
    const cell = (label, x, cls) => `<div class="bg-slate-950 p-3 rounded border border-slate-800"><div class="text-[11px] text-slate-400">${label}</div>
        <div class="text-lg font-mono font-bold ${x && isNum(x.total_return_pct) ? (x.total_return_pct >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-500'}">${x ? f(x.total_return_pct) : '—'}</div>
        <div class="text-[11px] text-slate-500">${x ? `${x.trades_closed} เทรดปิดแล้ว · ทายถูก ${pctTxt(x.win_rate)}` : 'ยังไม่มี call ฝั่งนี้'}</div></div>`;
    const worse = L && S && isNum(L.total_return_pct) && isNum(S.total_return_pct) ? (S.total_return_pct < L.total_return_pct ? 'ฝั่งขาลง (short)' : 'ฝั่งขาขึ้น (long)') : null;
    return `<div class="mt-4"><div class="text-xs font-bold text-slate-300 mb-2 flex items-center gap-1"><i class="ph-fill ph-chart-pie-slice text-purple-400"></i> แยกพอร์ต AI ตามฝั่ง</div>
        <div class="grid grid-cols-2 gap-3">${cell('เฉพาะ call ขาขึ้น (long)', L)}${cell('เฉพาะ call ขาลง (short)', S)}</div>
        ${worse ? `<p class="text-[11px] text-slate-400 mt-2">ส่วนที่ฉุดผลงานมากกว่าคือ<span class="text-amber-300">${worse}</span> แต่ละฝั่งรันเป็นพอร์ตแยก เงินเริ่มเท่ากัน จึงบวกกันไม่ได้ตรงๆ</p>` : ''}</div>`;
}

function renderPortfolio() {
    const o = $('#portfolio-output');
    if (!o) return;
    const pf = appData.portfolio;
    const head = '<h3 class="text-lg font-bold text-white flex items-center gap-2 mb-1"><i class="ph-fill ph-briefcase text-purple-400"></i> พอร์ตจำลอง &amp; ทดสอบย้อนหลัง</h3>';
    if (!pf) { o.innerHTML = head + '<p class="text-sm text-slate-500 py-4">จะมีข้อมูลหลังบอทรันรอบถัดไป (v4.6)</p>'; return; }
    const C = { ai: '#60a5fa', rules: '#c084fc', bull: '#fbbf24', spy: '#94a3b8' };
    const row = (name, color, s) => s ? `<tr class="border-t border-slate-800"><td class="py-1.5 pr-3"><span class="inline-block w-2 h-2 rounded-full mr-1.5" style="background:${color}"></span>${name}</td>
        <td class="text-right font-bold ${s.total_return_pct >= 0 ? 'text-emerald-400' : 'text-red-400'}">${sgn(s.total_return_pct)}</td>
        <td class="text-right ${isNum(s.benchmark_return_pct) && s.total_return_pct >= s.benchmark_return_pct ? 'text-emerald-400' : 'text-red-400'}">${isNum(s.benchmark_return_pct) ? sgn(s.total_return_pct - s.benchmark_return_pct) : '—'}</td>
        <td class="text-right text-red-300">${sgn(s.max_drawdown_pct)}</td>
        <td class="text-right text-slate-400">${s.trades_closed}${s.open_positions ? ` <span class="text-slate-500">(+${s.open_positions} เปิด)</span>` : ''}</td>
        <td class="text-right text-slate-400">${pctTxt(s.win_rate)}</td></tr>` : '';
    const table = rows => `<div class="overflow-x-auto"><table class="w-full text-xs font-mono mt-3 whitespace-nowrap"><thead class="text-slate-500"><tr><th class="text-left font-normal pr-3">กลยุทธ์</th><th class="text-right font-normal">ผลตอบแทน</th><th class="text-right font-normal">เทียบ SPY</th><th class="text-right font-normal">ร่วงสุด</th><th class="text-right font-normal">เทรด</th><th class="text-right font-normal">ชนะ</th></tr></thead><tbody>${rows}</tbody></table></div>`;
    const uniOk = !!(pf.backtest_universe && pf.backtest_universe.summary);
    if (!uniOk) btSource = 'watch';
    const lv = pf.live || {}, bt = (btSource === 'uni' ? pf.backtest_universe : pf.backtest) || {}, sm = bt.summary;
    const srcBtn = (k, label) => `<button data-bt="${k}" class="px-2 py-1 rounded border text-[11px] ${btSource === k ? 'border-purple-400 bg-purple-500/20 text-purple-100' : 'border-slate-700 text-slate-400 hover:text-slate-200'}">${label}</button>`;
    const srcToggle = uniOk ? `<div class="flex flex-wrap gap-2 mb-2">${srcBtn('watch', `Watchlist (${Object.keys((pf.backtest.summary || {}).by_ticker || {}).length} ตัว)`)}${srcBtn('uni', `หุ้นใหญ่ ${Object.keys(pf.backtest_universe.summary.by_ticker || {}).length} ตัว (ไม่ได้เลือกจากผล)`)}</div>
        <p class="text-[10px] text-slate-500 mb-2">${btSource === 'uni' ? 'หุ้นใหญ่ S&P 500 กระจายทุกเซกเตอร์ เลือกไว้ล่วงหน้าโดยไม่ดูผลตอบแทน — ใช้วัดว่ากฎได้ผลทั่วไปไหม (ยังมีอคติจากการเป็นบริษัทที่รอดมาถึงวันนี้อยู่บ้าง)' : 'Watchlist ถูกเลือกด้วยมือ (รู้ผลแล้ว เช่น OKLO, WDC) ตัวเลขจึงดูดีเกินจริง — เทียบกับปุ่มหุ้นใหญ่'}</p>` : '';
    const btUnc = sm && sm.uncertainty && sm.uncertainty.rules_minus_always_bull;
    const uncLine = btUnc ? `<div class="mt-2 text-[11px] font-mono ${btUnc.verdict === 'positive' ? 'text-emerald-300' : btUnc.verdict === 'negative' ? 'text-red-300' : 'text-amber-300'}">Rules − ซื้อทุกตัว: ${sgn(btUnc.mean)} ต่อ call${btUnc.ci95 ? ` (95%: ${sgn(btUnc.ci95[0])} ถึง ${sgn(btUnc.ci95[1])})` : ''} — ${btUnc.verdict === 'positive' ? 'ชนะอย่างมีนัย' : btUnc.verdict === 'negative' ? 'แพ้อย่างมีนัย' : 'แยกจากดวงไม่ได้'}</div>` : '';
    const spyOf = (...xs) => { const s = xs.find(v => v && v.benchmark_curve && v.benchmark_curve.length); return s ? s.benchmark_curve : []; };
    const liveSeries = [
        { name: 'AI', color: C.ai, points: lv.ai && lv.ai.curve, width: 2.4 },
        { name: 'Rules', color: C.rules, points: lv.rules && lv.rules.curve },
        { name: 'ซื้อทุกตัว', color: C.bull, points: lv.always_bull && lv.always_bull.curve },
        { name: 'ถือ SPY', color: C.spy, points: spyOf(lv.ai, lv.always_bull), dash: true },
    ];
    const btSeries = [
        { name: 'Rules', color: C.rules, points: bt.rules && bt.rules.curve, width: 2.4 },
        { name: 'ซื้อทุกตัว', color: C.bull, points: bt.always_bull && bt.always_bull.curve },
        { name: 'ถือ SPY', color: C.spy, points: spyOf(bt.rules, bt.always_bull), dash: true },
    ];
    const tick = sm && sm.by_ticker ? Object.entries(sm.by_ticker).sort((a, b) => (b[1].avg_excess_pct || 0) - (a[1].avg_excess_pct || 0)) : [];
    const r = sm && sm.rules, b = sm && sm.always_bull_same_days, rb = sm && sm.robustness;
    o.innerHTML = head + `<p class="text-xs text-slate-500 mb-4">เงินเริ่ม ${num(pf.params && pf.params.start_equity, 0)} · ขนาดตามความผันผวน (${pf.params ? pf.params.risk_pct : 1}% ต่อ 1 ATR, ไม่เกิน ${pf.params ? pf.params.max_position_pct : 15}% ต่อตัว / ${pf.params ? pf.params.sector_cap_pct : 40}% ต่อเซกเตอร์) · bull = ซื้อ, bear = ขายชอร์ต · ${pf.params && pf.params.cost_bps > 0 ? `หักค่าเทรด ${pf.params.cost_bps} bps ต่อขา` : 'ไม่หักค่าธรรมเนียม'}${pf.params && pf.params.tranches > 1 ? ` · แบ่งเงิน ${pf.params.tranches} ก้อนตามวันที่ถือ ทุก call ได้เทรด` : ''} · ไม่มี stop — เป็นการจำลอง ไม่ใช่คำแนะนำการลงทุน</p>
        <div class="grid grid-cols-1 xl:grid-cols-2 gap-6">
            <div>
                <h4 class="text-sm font-bold text-slate-200 mb-2">จาก call จริงที่บันทึกไว้ <span class="font-normal text-slate-500 text-xs">${lv.ai ? `${esc(lv.ai.from)} → ${esc(lv.ai.to)}` : ''}</span></h4>
                ${equityChart(liveSeries)}
                ${table(row('AI', C.ai, lv.ai) + row('Rules', C.rules, lv.rules) + row('ซื้อทุกตัว (call เดียวกัน)', C.bull, lv.always_bull))}
                ${sideSplit(lv)}
                ${riskTable([['AI', C.ai, lv.ai], ['Rules', C.rules, lv.rules], ['ซื้อทุกตัว', C.bull, lv.always_bull]]) || (lv.ai ? '<p class="text-[10px] text-slate-500 mt-2">ตารางความเสี่ยง (Sharpe, beta, ค่าเทรด) จะแสดงหลังบอทรันรอบถัดไป (v4.10)</p>' : '')}
                ${!lv.rules ? '<p class="text-[10px] text-slate-500 mt-1">Rules เริ่มมีข้อมูลจริงตั้งแต่ v4.3 — รอ call ครบกำหนด</p>' : ''}
                <p class="text-[10px] text-amber-400/80 mt-2">ช่วงเวลายังสั้นมาก ผลแบบนี้ยังสรุปอะไรไม่ได้</p>
            </div>
            <div>
                <h4 class="text-sm font-bold text-slate-200 mb-2">Backtest กฎพื้นฐานย้อนหลัง <span class="font-normal text-slate-500 text-xs">${sm ? `${esc(sm.period.from)} → ${esc(sm.period.to)} · ถือ ${sm.horizon_days} วัน` : ''}</span></h4>
                ${srcToggle}
                ${equityChart(btSeries)}
                ${table(row('Rules', C.rules, bt.rules) + row('ซื้อทุกตัวทุกวัน', C.bull, bt.always_bull))}
                ${riskTable([['Rules', C.rules, bt.rules], ['ซื้อทุกตัวทุกวัน', C.bull, bt.always_bull]])}
                ${r && b ? `<div class="grid grid-cols-3 gap-2 mt-3 text-center font-mono">
                    <div class="bg-slate-950 border border-slate-800 rounded p-2"><div class="text-[10px] text-slate-500">ทายทิศถูก</div><div class="text-sm text-white">${pctTxt(r.dir_rate)} <span class="text-[10px] text-slate-500">vs ${pctTxt(b.dir_rate)}</span></div></div>
                    <div class="bg-slate-950 border border-slate-800 rounded p-2"><div class="text-[10px] text-slate-500">เกิน SPY / call</div><div class="text-sm ${r.avg_excess_pct >= b.avg_excess_pct ? 'text-emerald-400' : 'text-red-400'}">${sgn(r.avg_excess_pct)} <span class="text-[10px] text-slate-500">vs ${sgn(b.avg_excess_pct)}</span></div></div>
                    <div class="bg-slate-950 border border-slate-800 rounded p-2"><div class="text-[10px] text-slate-500">ชนะ SPY</div><div class="text-sm text-white">${pctTxt(r.beat_spy_rate)} <span class="text-[10px] text-slate-500">vs ${pctTxt(b.beat_spy_rate)}</span></div></div>
                </div>` : ''}
                ${uncLine}
                ${rb && rb.rules_excl_top2 && rb.rules_excl_top2.n ? `<div class="mt-3 p-2 rounded border text-[11px] ${rb.rules_excl_top2.avg_excess_pct > rb.always_bull_excl_top2.avg_excess_pct + 0.1 ? 'border-emerald-500/40 bg-emerald-500/10 text-emerald-200' : 'border-amber-500/40 bg-amber-500/10 text-amber-200'}"><i class="ph-fill ph-scales mr-1"></i>ตัด ${rb.top2_by_rules_excess.map(esc).join(', ')} (2 ตัวที่ดีที่สุด) ออก: Rules เกิน SPY <b>${sgn(rb.rules_excl_top2.avg_excess_pct)}</b> vs ซื้อทุกตัว ${sgn(rb.always_bull_excl_top2.avg_excess_pct)} ต่อ call · กฎชนะ ${rb.tickers_where_rules_beat_bull}/${rb.tickers} ตัว${rb.rules_excl_top2.avg_excess_pct > rb.always_bull_excl_top2.avg_excess_pct + 0.1 ? '' : (r && b && r.avg_excess_pct > b.avg_excess_pct + 0.1 ? ' — ผลดีส่วนใหญ่มาจากไม่กี่ตัว ยังไม่ใช่ข้อได้เปรียบที่เชื่อถือได้' : ' — ไม่มีข้อได้เปรียบที่ชัดเจน')}</div>` : ''}
                ${tick.length ? `<details class="mt-3"><summary class="text-xs text-slate-400 cursor-pointer">ผลรายตัว (เกิน SPY เฉลี่ยต่อ call)</summary><p class="text-xs text-amber-300 mt-2">ผลเก่าของหุ้นตัวเดียวไม่บอกอนาคต: หุ้นที่กฎเคยถูก 65% ขึ้นไป ครั้งต่อมาถูกแค่ 50–54%</p><div class="grid grid-cols-2 sm:grid-cols-3 gap-1 mt-2 text-[11px] font-mono">${tick.map(([t, v]) => `<div class="flex justify-between bg-slate-950/60 rounded px-2 py-1"><span class="text-slate-300">${esc(t)}</span><span class="${v.avg_excess_pct >= 0 ? 'text-emerald-400' : 'text-red-400'}">${sgn(v.avg_excess_pct)}</span></div>`).join('')}</div><p class="text-[10px] text-slate-500 mt-2">ถ้าผลดีมาจากไม่กี่ตัว แปลว่ากฎยังไม่ได้ผลแบบทั่วไป</p></details>` : ''}
            </div>
        </div>`;
    o.querySelectorAll('button[data-bt]').forEach(b => b.onclick = () => { btSource = b.dataset.bt; renderPortfolio(); });
}


// P&L attribution (v4.10): return per call = market move in the called direction + stock selection (excess vs SPY).
function attributionPanel(fa, ex) {
    if (!fa || !fa.n || !isNum(fa.avgRet) || !isNum(fa.avgMkt) || !isNum(fa.avgExc)) return '';
    const mk = fa.avgMkt, sel = fa.avgExc;
    const tot = Math.abs(mk) + Math.abs(sel) || 1;
    const w = x => Math.round(Math.abs(x) / tot * 100);
    const timingLed = Math.abs(mk) > Math.abs(sel);
    const say = timingLed
        ? (mk >= 0 ? 'กำไรส่วนใหญ่มาจากการเดาทิศตลาด (เช่น ทาย bear ช่วงตลาดลง) ไม่ใช่การเลือกหุ้น — ถ้าตลาดกลับทิศ ส่วนนี้จะกลายเป็นขาดทุน และได้ผลเดียวกันถูกกว่าด้วยการซื้อ/ขาย SPY ตัวเดียว'
                   : 'ขาดทุนส่วนใหญ่มาจากการเดาทิศตลาดผิด ไม่ใช่การเลือกหุ้น')
        : (sel >= 0 ? 'ผลส่วนใหญ่มาจากการเลือกหุ้น (ชนะ SPY) ซึ่งเป็นฝีมือที่มีค่ากว่าการเดาทิศตลาด'
                    : 'ขาดทุนส่วนใหญ่มาจากการเลือกหุ้น (หุ้นที่เลือกแพ้ SPY)');
    const ci = ex && ex.ci ? ` · ส่วนเลือกหุ้น 95%: ${sgn(ex.ci[0])} ถึง ${sgn(ex.ci[1])}${ex.ci[0] <= 0 && ex.ci[1] >= 0 ? ' (ยังแยกจากดวงไม่ได้)' : ''}` : '';
    return `<div class="mb-5 p-3 rounded border ${timingLed ? 'border-amber-500/40 bg-amber-500/10' : 'border-slate-800 bg-slate-950'}">
        <div class="text-xs font-bold text-slate-300 mb-1 flex items-center gap-1"><i class="ph-fill ph-chart-pie-slice text-purple-400"></i> กำไร/ขาดทุนของ AI มาจากไหน (P&amp;L Attribution)</div>
        <div class="font-mono text-sm text-white">${sgn(fa.avgRet)} / call = <span class="${mk >= 0 ? 'text-emerald-400' : 'text-red-400'}">ทิศตลาด ${sgn(mk)}</span> + <span class="${sel >= 0 ? 'text-emerald-400' : 'text-red-400'}">เลือกหุ้น ${sgn(sel)}</span> <span class="text-[10px] text-slate-500">(${fa.n} calls)</span></div>
        <div class="flex h-2 rounded overflow-hidden mt-2 bg-slate-900"><div class="bg-amber-400" style="width:${w(mk)}%"></div><div class="bg-blue-400" style="width:${w(sel)}%"></div></div>
        <div class="flex justify-between text-[10px] text-slate-500 mt-1"><span><span class="inline-block w-2 h-2 rounded-sm bg-amber-400 mr-1"></span>ทิศตลาด (SPY × ทิศที่ทาย) ${w(mk)}%</span><span><span class="inline-block w-2 h-2 rounded-sm bg-blue-400 mr-1"></span>เลือกหุ้น (ผลเกิน SPY) ${w(sel)}%</span></div>
        <p class="text-[11px] mt-2 ${timingLed ? 'text-amber-200' : 'text-slate-400'}">${say}${ci}</p>
    </div>`;
}

// v4.27: "right often" vs "makes money": per direction, how often the call was right and how big the average win and loss were.
function payoffBox(P) {
    if (!P || (!P.bull && !P.bear)) return '';
    const f = x => isNum(x) ? (x > 0 ? '+' : '') + x.toFixed(2) + '%' : '—';
    const row = (k, label, cls) => {
        const v = P[k];
        if (!v) return `<tr class="border-t border-slate-800/60"><td class="py-1.5 pr-3 ${cls}">${label}</td><td colspan="5" class="text-slate-500">ยังไม่มี call ที่ครบกำหนด</td></tr>`;
        const trap = v.winRate > 0.5 && v.exp < 0;
        return `<tr class="border-t border-slate-800/60"><td class="py-1.5 pr-3 font-sans ${cls}">${label}</td><td class="text-right pr-3">${v.n}</td>
            <td class="text-right pr-3">${pctTxt(v.winRate)}</td><td class="text-right pr-3 text-emerald-400">${f(v.avgWin)}</td>
            <td class="text-right pr-3 text-red-400">${isNum(v.avgLoss) ? f(-v.avgLoss) : '—'}</td>
            <td class="text-right font-bold ${v.exp >= 0 ? 'text-emerald-400' : 'text-red-400'}">${f(v.exp)}${trap ? ' <i class="ph-fill ph-warning text-amber-400" title="ถูกบ่อยแต่ขาดทุนรวม"></i>' : ''}</td></tr>`;
    };
    const trapK = ['bull', 'bear'].filter(k => P[k] && P[k].winRate > 0.5 && P[k].exp < 0);
    const note = trapK.length
        ? `<p class="text-[11px] text-amber-300 mt-2"><i class="ph-fill ph-warning mr-1"></i>call ${trapK.map(k => k === 'bull' ? 'ขาขึ้น' : 'ขาลง').join(' และ ')} ทายถูกเกินครึ่ง แต่รวมแล้วขาดทุน: ชนะทีละน้อย แพ้ทีละมาก ตัวเลข "ทายถูก %" จึงหลอกตาได้</p>`
        : '<p class="text-[11px] text-slate-500 mt-2">ผลต่อครั้ง = ผลตอบแทนเฉลี่ยตามทิศที่ทาย (ทายลงแล้วราคาลง = บวก) ยังไม่หักค่าธรรมเนียม</p>';
    const g = appData.analysis && appData.analysis.meta && appData.analysis.meta.track_record && appData.analysis.meta.track_record.guarded_bear;
    const guardNote = g && g.n ? `<p class="text-[11px] text-sky-300 mt-1"><i class="ph-fill ph-shield-check mr-1"></i>call ขาลงที่ระบบเปลี่ยนเป็นยืนดู (ตั้งแต่ v4.29): ${g.n} ครั้ง ถ้าปล่อยไว้จะได้ ${f(g.expectancy_pct)} ต่อครั้ง (ทายถูก ${pctTxt(g.win_rate)}) ${g.expectancy_pct < 0 ? 'การกันไว้ช่วยได้' : 'การกันไว้ทำให้พลาดกำไร'}</p>` : '';
    const bc = (((appData.analysis || {}).meta || {}).track_record || {}).base_rates;
    const chk = bc && bc.bear_guard_check;
    const chkNote = chk ? `<p class="text-[11px] text-slate-400 mt-1"><i class="ph ph-clock-counter-clockwise mr-1"></i>ทดสอบตัวกันขาลงกับ call ขาลงเดิม ${chk.calls} ครั้ง: ระบบจะเปลี่ยนเป็นยืนดู ${chk.guarded} ครั้ง ซึ่งทายถูก ${pctTxt(chk.guarded_win_rate)} แต่เฉลี่ย ${f(chk.guarded_expectancy_pct)} ต่อครั้ง</p>` : '';
    return `<div class="mb-5">
        <div class="text-xs font-bold text-slate-300 mb-1 flex items-center gap-1"><i class="ph-fill ph-scales text-amber-400"></i> ทายถูกบ่อย ≠ ได้เงิน</div>
        <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap">
            <thead><tr class="text-slate-500 text-left font-sans"><th class="py-1 pr-3">ทิศที่ทาย</th><th class="pr-3 text-right">จำนวนครั้ง</th><th class="pr-3 text-right">ทายถูก</th>
            <th class="pr-3 text-right" title="ผลตอบแทนเฉลี่ยของครั้งที่ถูก">ถูกได้เฉลี่ย</th><th class="pr-3 text-right" title="ผลตอบแทนเฉลี่ยของครั้งที่ผิด">ผิดเสียเฉลี่ย</th>
            <th class="text-right" title="ผลตอบแทนเฉลี่ยต่อ call ตามทิศที่ทาย">ผลต่อครั้ง</th></tr></thead>
            <tbody>${row('bull', 'ขาขึ้น (bull)', 'text-emerald-400')}${row('bear', 'ขาลง (bear)', 'text-red-400')}</tbody></table></div>${note}${chkNote}${guardNote}
    </div>`;
}

function renderScore() {
    const sb = $('#score-brief');
    if (sb) { sb.innerHTML = scoreBrief(); bindJumps(sb); }
    const lb = $('#leaderboard');
    if (lb) { const h = leaderboard(); lb.innerHTML = h; lb.classList.toggle('hidden', !h); }
    const bv = $('#by-version');
    if (bv) { const h = versionTable(appData.history); bv.innerHTML = h; bv.classList.toggle('hidden', !h); }
    renderForward();
    renderPortfolio();
    initTrackFilters();
    const rev = appData.analysis && appData.analysis.market_review ? appData.analysis.market_review : {};
    $('#risk-output').innerHTML = `<h3 class="text-lg font-bold text-white flex items-center gap-2 mb-3"><i class="ph-fill ph-shield-warning text-red-400"></i> ความเสี่ยงของพอร์ต (Risk Manager)</h3>` +
        (rev.risk_md ? parseMdSafe(rev.risk_md) : '<p class="text-slate-500 text-center text-sm py-4">รอรายงานความเสี่ยงของพอร์ต</p>');

    const tr = trackRecord(true);
    const filtered = trackFilter.period !== 'all' || trackFilter.model !== 'all' || trackFilter.src !== 'all';
    $('#tf-count').textContent = `${tr.total} calls · ${tr.resolved} มีผลแล้ว`;
    if (!tr.total) {
        const msg = filtered ? 'ไม่มี call ที่ตรงกับตัวกรองนี้' : 'รอข้อมูลประเมินผลจาก data/history/';
        ['#score-output', '#calib-output', '#recent-output', '#ticker-output'].forEach(id => $(id).innerHTML = `<p class="text-slate-500 text-center py-10 text-sm">${msg}</p>`);
        return;
    }
    const ciTxt = ci => ci ? `<span class="text-[10px] text-slate-500 font-normal">95%: ${pctTxt(ci[0])}–${pctTxt(ci[1])}</span>` : '';
    const u = tr.unc, ed = u.edge, ex = u.exc;
    const verdictBox = ed ? (() => {
        const cls = ed.verdict === 'positive' ? 'border-emerald-500/40 bg-emerald-500/10 text-emerald-200' : ed.verdict === 'negative' ? 'border-red-500/40 bg-red-500/10 text-red-200' : 'border-amber-500/40 bg-amber-500/10 text-amber-200';
        const say = ed.verdict === 'positive' ? 'AI ชนะ "ซื้อทุกตัว" อย่างมีนัย (ช่วง 95% ไม่คร่อม 0)' : ed.verdict === 'negative' ? 'AI แพ้ "ซื้อทุกตัว" อย่างมีนัย (ช่วง 95% ไม่คร่อม 0)' : ed.ci ? 'ยังแยกฝีมือออกจากดวงไม่ได้ — ช่วง 95% คร่อม 0' : 'ข้อมูลยังน้อยเกินกว่าจะบอกได้ว่าเป็นฝีมือหรือดวง';
        return `<div class="p-3 rounded border text-xs mb-5 ${cls}"><i class="ph-fill ph-chart-bar mr-1"></i><b>${say}</b>
            <div class="mt-1 font-mono text-[11px] opacity-90">AI − ซื้อทุกตัว: ${sgn(ed.mean)} ต่อ call ${ed.ci ? `(95%: ${sgn(ed.ci[0])} ถึง ${sgn(ed.ci[1])})` : '(ข้อมูลยังไม่พอคำนวณช่วง)'}${ex ? ` · AI เกิน SPY: ${sgn(ex.mean)}${ex.ci ? ` (${sgn(ex.ci[0])} ถึง ${sgn(ex.ci[1])})` : ''}` : ''}</div>
            <div class="mt-1 text-[10px] opacity-70">นับเฉลี่ยรายวัน (หุ้นวันเดียวกันขึ้นลงพร้อมกัน) และหักผลที่ call 3 วันซ้อนกัน — เป็นค่าประมาณ</div></div>`;
    })() : '';
    const attrBox = attributionPanel(tr.fair.ai, ex);
    const eIn = tr.earn.in, eOut = tr.earn.out;
    const earnBox = (eIn || eOut) ? `<div class="mb-5"><div class="text-xs font-bold text-slate-300 mb-2 flex items-center gap-1"><i class="ph-fill ph-calendar-star text-amber-400"></i> มีงบออกในช่วงถือ vs ไม่มี</div>
        <div class="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs font-mono">${[['มีงบในช่วงถือ (เพดาน 60%)', eIn], ['ไม่มีงบ', eOut]].map(([l, e]) => `<div class="bg-slate-950 p-3 rounded border border-slate-800"><div class="text-[10px] text-slate-500 mb-1 font-sans">${l}</div>${e ? `<div class="text-white">ทิศถูก ${pctTxt(e.ok / e.n)} <span class="text-slate-500">(${e.ok}/${e.n})</span></div><div class="${e.exc / e.n >= 0 ? 'text-emerald-400' : 'text-red-400'}">เกิน SPY ${sgn(e.exc / e.n)} / call</div>${ciTxt(wilsonCi(e.ok, e.n))}` : '<span class="text-slate-500">ยังไม่มี</span>'}</div>`).join('')}</div>
        <p class="text-[10px] text-slate-500 mt-1">เริ่มบันทึกตั้งแต่ v4.5 — ใช้ดูว่าการลด confidence ช่วงงบช่วยจริงไหม</p></div>` : '';

    const rateCls = (r, base = 0.5) => !isNum(r) ? 'text-slate-500' : r >= base + 0.05 ? 'text-emerald-400' : r < base - 0.05 ? 'text-red-400' : 'text-amber-400';
    const bar = (r, cls) => `<div class="w-full bg-slate-950 rounded-full h-2 border border-slate-800"><div class="${cls} h-2 rounded-full progress-fill" style="width:${isNum(r) ? Math.round(r * 100) : 0}%"></div></div>`;
    const d = tr.dir;
    const beat = isNum(d.ai) && isNum(d.bull) ? d.ai - d.bull : null;
    const bb = tr.byBias;
    const biasBox = (k, label, cls, sub = '') => { const v = bb[k]; return `<div class="bg-slate-950 p-2 sm:p-3 rounded border border-slate-800"><div class="text-[10px] text-slate-500 uppercase mb-1">${label}</div><div class="${cls} font-bold text-base sm:text-lg font-mono">${v ? pctTxt(v.rate) : '—'} <span class="text-xs text-slate-500 font-normal">${v ? `(${v.hits}/${v.n})` : ''}</span></div>${sub ? `<div class="text-[10px] text-slate-500 mt-1">${sub}</div>` : ''}</div>`; };

    $('#score-output').innerHTML = `
        <h3 class="text-lg font-bold text-white flex items-center gap-2 mb-1"><i class="ph-fill ph-target text-emerald-500 text-xl"></i> คะแนน AI (Scorecard)</h3>
        <p class="text-xs text-slate-500 mb-5">วัดเทียบกับ baseline ง่ายๆ — ถ้า AI ไม่ชนะ "ทายขึ้นทุกตัว" แปลว่ายังไม่ได้เพิ่มคุณค่า</p>
        <div class="grid grid-cols-1 sm:grid-cols-3 gap-4 mb-5">
            <div class="bg-slate-950 p-4 rounded border border-slate-800">
                <div class="text-[10px] text-slate-500 uppercase mb-1">AI ทายทิศถูก (close-to-close)</div>
                <div class="text-3xl font-mono font-bold ${rateCls(d.ai, isNum(d.bull) ? d.bull : 0.5)}">${pctTxt(d.ai)}</div>
                <div class="text-[10px] text-slate-500 mt-1">${d.n} calls bull/bear</div>
                ${ciTxt(d.aiCi)}
            </div>
            <div class="bg-slate-950 p-4 rounded border border-slate-800">
                <div class="text-[10px] text-slate-500 uppercase mb-1">Baseline: ทายขึ้นทุกตัว</div>
                <div class="text-3xl font-mono font-bold text-slate-300">${pctTxt(d.bull)}</div>
                <div class="text-[10px] mt-1 ${isNum(beat) ? (beat >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-500'}">${isNum(beat) ? `AI ${beat >= 0 ? 'ชนะ' : 'แพ้'} ${Math.abs(beat * 100).toFixed(0)} จุด` : '—'}</div>
                ${ciTxt(d.bullCi)}
            </div>
            <div class="bg-slate-950 p-4 rounded border border-slate-800">
                <div class="text-[10px] text-slate-500 uppercase mb-1">Baseline: Rules (SMA/RSI)</div>
                <div class="text-3xl font-mono font-bold text-slate-300">${pctTxt(d.quant)}</div>
                <div class="text-[10px] text-slate-500 mt-1">${d.qn ? `${d.qn} calls` : 'เริ่มเก็บผลตั้งแต่ v4.3'}</div>
                ${ciTxt(d.quantCi)}
            </div>
        </div>
        ${verdictBox}
        ${earnBox}
        <div class="mb-5">
            <div class="text-xs font-bold text-slate-300 mb-1 flex items-center gap-1"><i class="ph-fill ph-scales text-blue-400"></i> คะแนนแบบยุติธรรม: เทียบกับถือ SPY เฉยๆ</div>
            <p class="text-[10px] text-slate-500 mb-2">วัดขนาดกำไร/ขาดทุนจริงต่อ call (ไม่ใช่แค่ถูกทิศ) และหักการเคลื่อนไหวของตลาดออก — ค่าเกิน SPY เป็นบวก = มีฝีมือจริง</p>
            <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap">
                <thead><tr class="text-slate-500 text-left"><th class="py-1 pr-3">กลยุทธ์</th><th class="pr-3 text-right">จำนวนครั้ง</th><th class="pr-3 text-right">ผลตอบแทนเฉลี่ย/call</th><th class="pr-3 text-right">เกิน SPY เฉลี่ย</th><th class="text-right">ชนะ SPY</th></tr></thead>
                <tbody>${[['AI', tr.fair.ai, 'text-white'], ['ทายขึ้นทุกตัว', tr.fair.bull, 'text-slate-400'], ['Rules (SMA/RSI)', tr.fair.quant, 'text-slate-400']].map(([l, f, c]) => `<tr class="border-t border-slate-800/60"><td class="py-1.5 pr-3 font-sans ${c}">${l}</td><td class="pr-3 text-right text-slate-400">${f.n || '—'}</td><td class="pr-3 text-right ${isNum(f.avgRet) ? (f.avgRet >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-500'}">${sgn(f.avgRet)}</td><td class="pr-3 text-right font-bold ${isNum(f.avgExc) ? (f.avgExc >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-500'}">${sgn(f.avgExc)}</td><td class="text-right ${rateCls(f.beat)}">${pctTxt(f.beat)}</td></tr>`).join('')}</tbody>
            </table></div>
            ${!tr.fair.quant.n ? '<p class="text-[10px] text-slate-500 mt-1">Rules เริ่มมีผลหลังรอบรายวันของ v4.3 ครบกำหนด (~3 วันทำการ)</p>' : ''}
        </div>
        ${attrBox}
        <div class="grid grid-cols-3 gap-2 sm:gap-3 mb-5">
            ${biasBox('bull', 'Bull calls', 'text-emerald-400')}${biasBox('bear', 'Bear calls', 'text-red-400')}${biasBox('neutral', 'Neutral calls', 'text-amber-400', `สุ่มเอาก็ถูกราว ${pctTxt(tr.neutralChance)}`)}
        </div>
        ${tr.range.n ? `<div class="p-3 rounded border border-slate-800 bg-slate-950 text-xs text-slate-400 mb-4" id="range-score"><i class="ph-fill ph-chart-bar text-blue-400 mr-1"></i> ช่วงราคา 3 วัน: ราคาจริงอยู่ในช่วง <b class="text-white">${pctTxt(tr.range.rate)}</b> จาก ${tr.range.n} ครั้ง ใน ${tr.range.days} วัน (เป้า ${pctTxt(RANGE_TARGET)})${tr.range.earn.n ? ` · เฉพาะช่วงประกาศงบ ${tr.range.earn.inside}/${tr.range.earn.n}` : ''}${tr.range.days < 60 ? ' · ยังน้อยวัน ตัวเลขแกว่งได้มาก' : ''}</div>` : ''}
        ${tr.prob.n + tr.prob.waiting ? `<div class="p-3 rounded border border-slate-800 bg-slate-950 text-xs text-slate-400 mb-4" id="prob-score"><i class="ph-fill ph-chart-bar text-blue-400 mr-1"></i> โอกาสขึ้นใน 3 วันที่ AI บอกทุกตัวทุกวัน: ${tr.prob.n
            ? `ค่าความคลาด <b class="text-white">${tr.prob.ai.toFixed(3)}</b> เทียบสถิติพื้นฐาน ${tr.prob.base.toFixed(3)} (ยิ่งต่ำยิ่งแม่น) จาก ${tr.prob.n} ครั้ง ใน ${tr.prob.days} วัน` : `ยังไม่มีผล รอครบกำหนด ${tr.prob.waiting} call`} · ${
            { wait: `ตัดสินเมื่อครบ ${PROB_MIN_DAYS} วัน`, better: 'AI แม่นกว่าสถิติพื้นฐาน', worse: 'AI แม่นน้อยกว่าสถิติพื้นฐาน', same: 'ยังแยกจากสถิติพื้นฐานไม่ได้' }[tr.prob.verdict]}</div>` : ''}
        ${tr.stops.n ? `<div class="p-3 rounded border border-slate-800 bg-slate-950 text-xs text-slate-400 mb-4" id="stop-score"><i class="ph-fill ph-target text-blue-400 mr-1"></i> จุดยอมแพ้: call ที่ราคาไปถึงจริง <b class="text-white">${pctTxt(tr.stops.rate)}</b> (${tr.stops.hit}/${tr.stops.n}) ใน ${tr.stops.days} วัน · สูตรคาดไว้ ${pctTxt(tr.stops.expected)}${tr.stops.days < 60 ? ' · ข้อมูลยังน้อย' : ''}</div>` : ''}
        ${payoffBox(tr.payoff)}
        ${isNum(tr.follows) ? `<div class="p-3 rounded border text-xs mb-4 ${tr.follows > 0.65 ? 'border-amber-500/40 bg-amber-500/10 text-amber-300' : 'border-slate-800 bg-slate-950 text-slate-400'}"><i class="ph-fill ph-footprints mr-1"></i> AI เลือกทิศตามแท่งเทียนวันล่าสุด <b>${pctTxt(tr.follows)}</b> ของ ${tr.followsN} calls${tr.follows > 0.65 ? ' — ไล่ตามราคาเกินไป (ระบบ v4.3 ส่งตัวเลขนี้กลับไปให้ AI ปรับตัว)' : ''}</div>` : ''}
        <div class="pt-4 border-t border-slate-800 flex flex-wrap gap-x-6 gap-y-1 text-xs text-slate-400 font-mono">
            <span>Hit rate ทั้งหมด (รวม neutral): <strong class="${rateCls(tr.hitRate)}">${pctTxt(tr.hitRate)}</strong> (${tr.hits}/${tr.resolved})</span>
            <span>รอผล: <strong class="text-white">${tr.pending}</strong></span>
            <span>ข้อมูลขาด (n/a): <strong class="text-white">${tr.na}</strong></span>
            <span>ทั้งหมด: <strong class="text-white">${tr.total}</strong></span>
        </div>
        ${tr.resolved < 100 ? `<p class="text-[10px] text-slate-500 mt-3"><i class="ph ph-info mr-1"></i>ตัวอย่างยังน้อย (${tr.resolved} ผล) ตัวเลขอาจแกว่งมาก ควรมีอย่างน้อย ~100 ผลก่อนสรุป</p>` : ''}`;

    $('#calib-output').innerHTML = `
        <h3 class="text-sm font-bold text-white flex items-center gap-2 mb-1"><i class="ph-fill ph-gauge text-blue-400"></i> ความมั่นใจตรงกับผลจริงไหม (Calibration)</h3>
        <p class="text-[10px] text-slate-500 mb-4">AI บอกมั่นใจเท่าไร เทียบกับถูกจริงเท่าไร — ระบบที่ดี ยิ่งมั่นใจต้องยิ่งถูก</p>
        <div class="space-y-3">${CONF_BUCKETS.map(([, , lbl]) => {
            const v = tr.byConf[lbl];
            return `<div><div class="flex justify-between text-xs font-mono mb-1"><span class="text-slate-400">มั่นใจ ${lbl}%</span><span class="${v ? rateCls(v.rate) : 'text-slate-500'}">${v ? `${pctTxt(v.rate)} (${v.hits}/${v.n})` : '—'}</span></div>${bar(v ? v.rate : null, v && v.rate >= 0.5 ? 'bg-emerald-500' : 'bg-red-500')}</div>`;
        }).join('')}</div>
        ${(appData.analysis && appData.analysis.meta && appData.analysis.meta.track_record && appData.analysis.meta.track_record.confidence_cap) ? `<p class="text-[10px] text-amber-400 mt-4"><i class="ph-fill ph-lock mr-1"></i>เพดาน confidence รอบล่าสุด: ${appData.analysis.meta.track_record.confidence_cap}% (ปรับอัตโนมัติตามผลงานจริง)</p>` : ''}
        ${baseRateBox()}
        ${calibrationTable()}`;

    const tick = Object.entries(tr.byTicker).sort((a, b) => (b[1].rate - a[1].rate) || (b[1].n - a[1].n));
    $('#ticker-output').innerHTML = `
        <h3 class="text-sm font-bold text-white flex items-center gap-2 mb-4"><i class="ph-fill ph-list-numbers text-purple-400"></i> แม่นยำรายตัว</h3>
        <div class="space-y-2">${tick.map(([t, v]) => `<button data-t="${esc(t)}" class="w-full text-left"><div class="flex justify-between text-xs font-mono mb-1"><span class="text-slate-300 font-bold">${esc(t)}</span><span class="${rateCls(v.rate)}">${pctTxt(v.rate)} <span class="text-slate-500">(${v.hits}/${v.n})${v.n < 20 ? ' · น้อยเกินสรุป' : ''}</span></span></div>${bar(v.rate, v.rate >= 0.5 ? 'bg-emerald-500' : 'bg-red-500')}</button>`).join('')}</div>`;
    $('#ticker-output').querySelectorAll('button[data-t]').forEach(btn => btn.onclick = () => { pick(btn.dataset.t); setTab('insight'); });

    const P = appData.prices || {};
    $('#recent-output').innerHTML = `
        <h3 class="text-sm font-bold text-white flex items-center gap-2 mb-4"><i class="ph-fill ph-clock-counter-clockwise text-slate-400"></i> ผลล่าสุด (${tr.recent.length})</h3>
        <div class="overflow-x-auto custom-scrollbar"><table class="w-full text-xs font-mono whitespace-nowrap">
            <thead><tr class="text-slate-500 text-left"><th class="py-1 pr-3">วันที่</th><th class="pr-3">หุ้น</th><th class="pr-3">มุมมอง</th><th class="pr-3 text-right">เข้า</th><th class="pr-3 text-right">ออก</th><th class="pr-3 text-right">เปลี่ยน</th><th class="pr-3 text-right" title="ผลต่างของหุ้นเทียบ SPY ช่วงเดียวกัน ในทิศที่ทาย (บวก = call นี้ดีกว่าถือ SPY)">vs SPY</th><th>ผล</th></tr></thead>
            <tbody>${tr.recent.map(r => {
                const out = isNum(r.outcome_close) ? r.outcome_close : null;
                const chg = isNum(out) && isNum(r.entry_close) ? (out / r.entry_close - 1) * 100 : null;
                const sign = r.bias === 'bull' ? 1 : r.bias === 'bear' ? -1 : 0;
                const x1 = P[r.target_date] && P[r.target_date][r.ticker] ? P[r.target_date][r.ticker][1] : null;
                const b0 = P[r.date] && P[r.date].SPY ? P[r.date].SPY[1] : null, b1 = P[r.target_date] && P[r.target_date].SPY ? P[r.target_date].SPY[1] : null;
                const vs = sign && isNum(x1) && isNum(b0) && isNum(b1) && isNum(r.entry_close) ? sign * (((x1 / r.entry_close) - (b1 / b0)) * 100) : null;
                return `<tr class="border-t border-slate-800/60"><td class="py-1.5 pr-3 text-slate-400">${esc(r.date)}</td><td class="pr-3 text-white font-bold">${esc(r.ticker)}</td><td class="pr-3">${chip(r.bias, ` ${r.confidence || 0}% ${esc(r.horizon || '')}`)}</td><td class="pr-3 text-right">${num(r.entry_close)}</td><td class="pr-3 text-right">${num(out)}</td><td class="pr-3 text-right ${isNum(chg) ? (chg >= 0 ? 'text-emerald-400' : 'text-red-400') : ''}">${sgn(chg)}</td><td class="pr-3 text-right ${isNum(vs) ? (vs >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-500'}">${sgn(vs)}</td><td>${r.outcome === 'hit' ? '<span class="text-emerald-400 font-bold">HIT</span>' : '<span class="text-red-400 font-bold">MISS</span>'}</td></tr>`;
            }).join('')}</tbody></table></div>`;

    setTimeout(() => {
        $$('#p-score .progress-fill').forEach(fill => {
            const w = fill.style.width; fill.style.width = '0%';
            setTimeout(() => fill.style.width = w, 50);
        });
    }, 100);
}
