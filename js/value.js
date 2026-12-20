// ProTrade dashboard: Value (VI) tab: data/valuation.json and data/value_backtest.json.
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

// ---------- Value (VI), v4.12: data/valuation.json from scripts/valuation.py (statements, not AI) ----------
const VERDICT = {
    undervalued: ['ต่ำกว่ามูลค่า มี margin of safety', 'text-emerald-300 border-emerald-500/40 bg-emerald-500/10'],
    slightly_undervalued: ['ต่ำกว่ามูลค่าเล็กน้อย', 'text-emerald-200 border-emerald-500/30 bg-emerald-500/5'],
    fair: ['ใกล้มูลค่า', 'text-amber-200 border-amber-500/30 bg-amber-500/5'],
    overvalued: ['ราคาคาดหวังการเติบโตสูง', 'text-orange-300 border-orange-500/40 bg-orange-500/10'],  // v4.14: was "above value"; such prices rarely fell to it
};
const money = v => isNum(v) ? (Math.abs(v) >= 1000 ? num(v, 0) : num(v, 2)) : '—';

function valueRange(x, bar) {
    const fv = x.fair_value, p = x.price, buy = fv.base * (1 - bar / 100);
    const pts = [fv.bear, fv.bull, p, buy].filter(isNum);
    const lo = Math.min(...pts) * 0.9, hi = Math.max(...pts) * 1.05;
    const at = v => `${((v - lo) / (hi - lo) * 100).toFixed(1)}%`;
    return `<div class="relative h-12 mt-6 mb-2">
        <div class="absolute top-4 h-3 rounded bg-slate-800 w-full"></div>
        <div class="absolute top-4 h-3 rounded bg-emerald-500/30 border border-emerald-500/40" style="left:${at(fv.bear)};width:calc(${at(fv.bull)} - ${at(fv.bear)})"></div>
        <div class="absolute top-2 h-7 w-0.5 bg-emerald-300" style="left:${at(fv.base)}"></div>
        <div class="absolute -top-3 text-[10px] text-emerald-300 -translate-x-1/2 whitespace-nowrap" style="left:${at(fv.base)}">มูลค่า ${money(fv.base)}</div>
        <div class="absolute top-2 h-7 w-0.5 bg-sky-400 border-l border-dashed border-sky-400" style="left:${at(buy)}"></div>
        <div class="absolute top-9 text-[10px] text-sky-300 -translate-x-1/2 whitespace-nowrap" style="left:${at(buy)}">ซื้อได้ต่ำกว่า ${money(buy)}</div>
        <div class="absolute top-1 h-9 w-1 rounded bg-white" style="left:${at(p)}"></div>
        <div class="absolute -top-3 text-[10px] text-white font-bold -translate-x-1/2 whitespace-nowrap" style="left:${at(p)}">ราคา ${money(p)}</div>
    </div>
    <div class="flex justify-between text-[10px] text-slate-500 mt-4"><span>กรณีแย่ ${money(fv.bear)}</span><span>กรณีดี ${money(fv.bull)}</span></div>`;
}

function renderValue() {
    const o = $('#value-output'), dt = $('#value-detail');
    if (!o) return;
    const V = appData.valuation;
    const head = '<h3 class="section-h"><i class="ph-fill ph-scales text-emerald-400"></i> ตารางมูลค่าทุกตัว</h3>';
    renderValueBacktest();
    const vb = $('#value-brief');
    if (vb) {
        vb.innerHTML = V && V.tickers ? valueBrief(V) : '';
        bindJumps(vb);
        const mj = vb.querySelector('[data-jump="value-method"]');
        if (mj) mj.onclick = () => { const d = $('#value-method details'); d.open = true; d.scrollIntoView({ behavior: 'smooth', block: 'start' }); };
    }
    if (!V || !V.tickers) { o.innerHTML = head + '<p class="text-sm text-slate-500 py-4">จะมีข้อมูลหลัง workflow รายสัปดาห์ (ProTrade Weekly Fundamentals) รันครั้งแรก</p>'; dt.innerHTML = ''; return; }
    const bar = V.mos_bar_pct || 30;
    const T = Object.entries(V.tickers);
    const stocks = T.filter(([, x]) => x.kind === 'stock').sort((a, b) => (b[1].margin_of_safety_pct ?? -1e9) - (a[1].margin_of_safety_pct ?? -1e9));
    const na = T.filter(([, x]) => x.kind === 'na'), etfs = T.filter(([, x]) => x.kind === 'etf');
    const mosCls = m => !isNum(m) ? 'text-slate-500' : m >= bar ? 'text-emerald-400 font-bold' : m >= 0 ? 'text-emerald-300' : m >= -10 ? 'text-amber-300' : 'text-red-400';
    const checks = x => { const c = x.checks || {}; const n = ['roe_15', 'debt_3y', 'always_positive', 'no_dilution'].filter(k => c[k]).length; return `<span class="${n >= 3 ? 'text-emerald-400' : n === 2 ? 'text-amber-300' : 'text-red-400'}">${n}/4</span>`; };
    const yCls = y => !isNum(y) ? 'text-slate-500' : y >= 8 ? 'text-emerald-400 font-bold' : y >= 5 ? 'text-emerald-300' : y >= 3 ? 'text-slate-300' : y >= 0 ? 'text-amber-300' : 'text-red-400 font-bold';
    const yCell = x => `<td class="text-right ${yCls(x.owner_earnings_yield_pct)}">${isNum(x.owner_earnings_yield_pct) ? x.owner_earnings_yield_pct.toFixed(1) + '%' : '—'}</td>`;
    const growthCell = x => {
        const g = x.implied_growth_pct, h = x.assumptions.revenue_growth_3y_pct;
        const txt = isNum(g) ? `${x.implied_growth_edge === 'below' ? '< ' : x.implied_growth_edge === 'above' ? '> ' : ''}${g.toFixed(1)}%` : '—';
        const cls = isNum(g) && isNum(h) ? (g > h + 5 ? 'text-red-300' : g < h ? 'text-emerald-300' : 'text-slate-300') : 'text-slate-300';
        return `<td class="text-right ${cls}">${txt}</td><td class="text-right text-slate-400">${isNum(h) ? h.toFixed(1) + '%' : '—'}</td>`;
    };
    const rows = stocks.map(([s, x]) => `<tr data-v="${esc(s)}" class="border-t border-slate-800 hover:bg-slate-800/40 cursor-pointer ${s === cur ? 'bg-emerald-600/10' : ''}">
            <td class="py-2.5 pr-3 font-bold text-white sticky left-0 z-10 bg-slate-900">${esc(s)}${x.cyclical ? ' <i class="ph-fill ph-arrows-clockwise text-amber-400" title="กำไรเจ้าของเคยติดลบ: ธุรกิจวัฏจักร"></i>' : ''}</td>
            <td class="text-right text-slate-200">${money(x.price)}</td>
            ${yCell(x)}
            <td class="text-right text-slate-400">${money(x.fair_value.bear)} / <span class="text-emerald-300 font-bold">${money(x.fair_value.base)}</span> / ${money(x.fair_value.bull)}</td>
            <td class="text-right ${mosCls(x.margin_of_safety_pct)}">${isNum(x.margin_of_safety_pct) ? sgn(x.margin_of_safety_pct, 0) : '—'}</td>
            <td class="text-right text-sky-300">${money(x.fair_value.base * (1 - bar / 100))}</td>
            ${growthCell(x)}
            <td class="text-right text-slate-300">${isNum(x.epv) ? (x.epv > 0 ? money(x.epv) : 'ติดลบ') : '—'}</td>
            <td class="text-right text-slate-300">${money(x.graham)}</td>
            <td class="text-right text-slate-400">${isNum(x.pe) ? x.pe.toFixed(1) : '—'}</td>
            <td class="text-right">${checks(x)}</td></tr>`).join('');
    const naRows = na.map(([s, x]) => `<tr data-v="${esc(s)}" class="border-t border-slate-800 hover:bg-slate-800/40 cursor-pointer"><td class="py-2.5 pr-3 font-bold text-white sticky left-0 z-10 bg-slate-900">${esc(s)}</td><td class="text-right text-slate-200">${money(x.price)}</td>${yCell(x)}<td colspan="9" class="pl-3 text-amber-300/90 font-sans">${esc(x.reason)}${isNum(x.cash_runway_years) ? ` · เงินสดพอเผาได้อีก ~${x.cash_runway_years} ปี` : ''}${isNum(x.pb) ? ` · P/B ${x.pb}` : ''}</td></tr>`).join('');
    const etfRows = etfs.map(([s, x]) => `<tr class="border-t border-slate-800"><td class="py-1.5 pr-3 font-bold text-white">${esc(s)}</td><td class="text-right text-slate-300">${isNum(x.pe) ? x.pe.toFixed(1) : '—'}</td><td class="text-right text-slate-200">${isNum(x.earnings_yield_pct) ? x.earnings_yield_pct.toFixed(2) + '%' : '—'}</td><td class="text-right text-slate-400">${isNum(x.dividend_yield_pct) ? x.dividend_yield_pct.toFixed(2) + '%' : '—'}</td><td class="text-right ${isNum(x.spread_vs_10y_pct) ? (x.spread_vs_10y_pct >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-500'}">${isNum(x.spread_vs_10y_pct) ? sgn(x.spread_vs_10y_pct) : '—'}</td></tr>`).join('');
    const th = (l, t = '') => `<th class="text-right font-normal pl-3" title="${t}">${l}</th>`;
    o.innerHTML = head + `<p class="text-xs text-slate-500 mb-3">คำนวณจากงบการเงินจริง ไม่ใช่ AI · ราคา ณ ${esc(V.asof || '—')} · งบดึงเมื่อ ${esc((V.fundamentals_fetched_at || '').slice(0, 10) || '—')} · ${isNum(V.discount_pct) ? `อัตราคิดลด ${V.discount_pct}% เท่ากันทุกตัว (ผลตอบแทนที่ต้องการต่อปี)` : `อัตราคิดลด = พันธบัตรสหรัฐ 10 ปี ${isNum(V.risk_free_pct) ? V.risk_free_pct.toFixed(2) : '—'}% + beta × ${V.erp_pct}%`} · <button type="button" id="value-method-link" class="text-emerald-300 underline hover:text-emerald-200">วิธีคำนวณ</button></p>
        <p class="text-xs text-slate-400 mb-3">เรียงจากส่วนลดมากไปน้อย · ${stocks.length} ตัวที่ประเมินได้${na.length ? ` · ${na.length} ตัวประเมินไม่ได้` : ''} · คลิกแถวเพื่อดูรายละเอียด · ชี้ที่หัวคอลัมน์เพื่อดูความหมาย</p>
        <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap"><thead class="text-slate-400 font-sans"><tr>
            <th class="text-left font-normal pr-3 sticky left-0 z-10 bg-slate-900">หุ้น</th>${th('ราคา')}${th('Yield เงินสด', 'cash-flow yield = กำไรเจ้าของปีล่าสุด ÷ มูลค่าตลาด (ผลตอบแทนเป็นเงินสดถ้าธุรกิจไม่โตเลย)')}${th('มูลค่า แย่ / กลาง / ดี', 'DCF จากกระแสเงินสดของเจ้าของ 3 กรณีการเติบโต')}${th('ส่วนลด (MoS)', 'margin of safety = (มูลค่ากลาง − ราคา) ÷ มูลค่ากลาง')}${th('ซื้อได้ต่ำกว่า', 'มูลค่ากลาง × (1 − ' + bar + '%)')}${th('ราคาสะท้อนการเติบโต', 'reverse DCF: กำไรเจ้าของต้องโตปีละเท่าไรใน 5 ปีแรก ถ้าซื้อวันนี้แล้วจะได้ผลตอบแทนเท่าอัตราคิดลด')}${th('โตจริง 3 ปี', 'รายได้โตเฉลี่ยต่อปี 3 ปีล่าสุด')}${th('EPV ไม่โต', 'มูลค่าถ้าไม่โตเลย: กำไรเจ้าของเฉลี่ย 3 ปี ÷ อัตราคิดลด + เงินสด − หนี้')}${th('Graham', '√(22.5 × EPS × มูลค่าทางบัญชีต่อหุ้น)')}${th('P/E')}${th('คุณภาพ', 'ROE ≥ 15%, หนี้สุทธิ ≤ 3 ปีของกำไร, กำไรเจ้าของบวกทุกปี, ไม่เพิ่มหุ้นเกิน 2%')}
        </tr></thead><tbody>${rows}${naRows}</tbody></table></div>
        <p class="text-[10px] text-slate-500 mt-2">คลิกแถวเพื่อดูรายละเอียด · <i class="ph-fill ph-arrows-clockwise text-amber-400"></i> = ธุรกิจวัฏจักร (กำไรปีล่าสุดอาจเป็นจุดสูงสุด ดู EPV ประกอบ) · ราคาสะท้อนการเติบโตสีแดง = ต้องโตสูงกว่าที่บริษัทเคยทำได้เกิน 5 จุด · Yield = กำไรเจ้าของ ÷ มูลค่าตลาด${(() => { const fb = ((appData.valueBacktest || {}).fcf_bands || {})['5']; return fb && fb.length ? ` (ย้อนหลัง: yield ${esc(fb[0].bucket)} ชนะ SPY ใน 5 ปี ${fb[0].beat_spy_pct}% ของครั้ง · ติดลบ ${fb[fb.length - 1].beat_spy_pct}%)` : ''; })()}</p>
        ${etfRows ? `<h4 class="text-sm font-bold text-slate-200 mt-6 mb-1">ETF / ดัชนี: เทียบผลตอบแทนจากกำไรกับพันธบัตร</h4>
        <p class="text-[10px] text-slate-500 mb-2">ETF ไม่มีกระแสเงินสดของตัวเอง จึงดู earnings yield (1 ÷ P/E) เทียบพันธบัตร 10 ปี — ติดลบ = ได้ผลตอบแทนจากกำไรน้อยกว่าดอกเบี้ยไร้ความเสี่ยง (แพงเมื่อเทียบกับดอกเบี้ย)</p>
        <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap"><thead class="text-slate-500"><tr><th class="text-left font-normal pr-3">ETF</th>${th('P/E')}${th('ผลตอบแทนจากกำไร')}${th('ปันผล')}${th('เทียบพันธบัตร 10 ปี')}</tr></thead><tbody>${etfRows}</tbody></table></div>` : ''}
        <p class="text-[10px] text-amber-400/80 mt-4">มูลค่าที่แท้จริงขึ้นกับสมมติฐานทั้งหมด (การเติบโต อัตราคิดลด) เปลี่ยนการเติบโต 5 จุด มูลค่าเปลี่ยนได้มาก — ดูตาราง sensitivity ด้านล่าง · งบจาก Yahoo Finance อาจคลาดเคลื่อน · ไม่ใช่คำแนะนำการลงทุน</p>`;
    $('#value-method-link').onclick = () => { const d = $('#value-method details'); d.open = true; d.scrollIntoView({ behavior: 'smooth', block: 'start' }); };
    o.querySelectorAll('tr[data-v]').forEach(tr => tr.onclick = () => {
        const t = tr.dataset.v;
        if (!wl.includes(t)) { wl.push(t); try { localStorage.setItem('protrade_watchlist', JSON.stringify(wl)); } catch (e) {} }
        pick(t);
        dt.scrollIntoView({ behavior: 'smooth', block: 'start' });
    });
    dt.innerHTML = valueDetail(cur, V.tickers[cur], bar);
}

function valueDetail(sym, x, bar) {
    if (!x) return `<p class="text-sm text-slate-500">${esc(sym)} ไม่อยู่ในรายการประเมินมูลค่า (เฉพาะ watchlist หลัก)</p>`;
    const title = `<div class="eyebrow">รายละเอียดรายตัว · คลิกแถวในตารางด้านบนเพื่อเปลี่ยนหุ้น</div><h3 class="text-xl font-bold text-white mt-1 mb-2">${esc(sym)} <span class="text-sm font-normal text-slate-400">${esc(x.name || '')}</span></h3>`;
    if (x.kind === 'etf') return title + `<p class="text-sm text-slate-300">ETF: P/E ${isNum(x.pe) ? x.pe.toFixed(1) : '—'} · earnings yield ${isNum(x.earnings_yield_pct) ? x.earnings_yield_pct.toFixed(2) : '—'}% เทียบพันธบัตร 10 ปี ${isNum(x.spread_vs_10y_pct) ? sgn(x.spread_vs_10y_pct) : '—'} — ไม่คำนวณมูลค่าที่แท้จริงรายตัวสำหรับ ETF</p>`;
    if (x.kind === 'na') return title + `<p class="text-sm text-amber-300">${esc(x.reason)}</p>${altView(x)}${isNum(x.cash_runway_years) ? `<p class="text-xs text-slate-400 mt-1">เงินสดพอเผาได้อีก ~${x.cash_runway_years} ปีที่อัตราเผาปีล่าสุด${isNum(x.pb) ? ` · P/B ${x.pb}` : ''} — นักลงทุน VI มักรอจนกว่าจะมีกระแสเงินสดเป็นบวก</p>` : ''}`;
    const a = x.assumptions, q = x.quality, c = x.checks;
    const [vl, vc] = VERDICT[x.verdict] || ['—', 'text-slate-300 border-slate-700'];
    const g = x.implied_growth_pct, h = a.revenue_growth_3y_pct;
    const story = isNum(g) ? `ถ้าซื้อที่ราคา ${money(x.price)} จะได้ผลตอบแทน ${a.discount_pct}% ต่อปีก็ต่อเมื่อกำไรเจ้าของโต <b>${x.implied_growth_edge === 'above' ? 'มากกว่า ' : x.implied_growth_edge === 'below' ? 'น้อยกว่า ' : ''}${g.toFixed(1)}% ต่อปี</b> ใน 5 ปีข้างหน้า (รายได้ 3 ปีที่ผ่านมาโต ${isNum(h) ? h.toFixed(1) + '%' : '—'} ต่อปี)${isNum(h) ? (g > h + 5 ? ' — ต้องโตเร็วกว่าที่บริษัทเคยทำได้ ถ้าโตไม่ถึง ผลตอบแทนจะต่ำกว่านี้' : g < h ? (h > 20 ? ` — ต่ำกว่าอดีต แต่การโต ${h.toFixed(0)}% ต่อปีแทบไม่มีบริษัทไหนรักษาได้ คำถามจริงคือจะโตเกิน ${g.toFixed(0)}% ต่อปีได้อีก 5 ปีหรือไม่` : ' — ตลาดคาดหวังต่ำกว่าที่บริษัทเคยทำได้ ถ้ายังโตต่อได้ใกล้อดีต นี่คือจุดที่นักลงทุน VI มองหา') : ' — ตลาดคาดหวังใกล้เคียงกับอดีต') : ''}` : '';
    const sens = x.sensitivity;
    const grid = `<table class="text-xs font-mono mt-2"><thead><tr><th class="text-left text-slate-500 font-normal pr-3">อัตราคิดลด \\ การเติบโต</th>${sens.growth_pct.map(v => `<th class="text-right text-slate-400 font-normal px-3">${v}%</th>`).join('')}</tr></thead><tbody>${sens.values.map((row, i) => `<tr><td class="text-slate-400 pr-3">${sens.discount_pct[i]}%</td>${row.map((v, j) => `<td class="text-right px-3 py-1 ${isNum(v) && v >= x.price ? 'text-emerald-400' : 'text-red-400'} ${i === 1 && j === 1 ? 'font-bold underline' : ''}">${money(v)}</td>`).join('')}</tr>`).join('')}</tbody></table>`;
    const ck = (ok, txt) => `<li class="${ok ? 'text-emerald-300' : 'text-red-300'}"><i class="ph-bold ${ok ? 'ph-check' : 'ph-x'} mr-1"></i>${txt}</li>`;
    const fxNote = a.financial_currency && x.currency && a.financial_currency !== x.currency ? ` · งบเป็น ${esc(a.financial_currency)} แปลงเป็น ${esc(x.currency)} ที่ ${a.fx_to_trading}` : '';
    return title + `<div class="inline-block px-2.5 py-1 rounded-full border text-xs ${vc}">${vl}</div>
        ${valueStockTiles(x, bar)}
        <h4 class="section-h mt-6">ราคาอยู่ตรงไหนเทียบกับมูลค่า</h4>
        ${valueRange(x, bar)}
        ${valueHistory(x.margin_of_safety_pct)}
        ${altView(x)}
        ${story ? `<p class="text-sm text-slate-200 mt-4">${story}</p>` : ''}
        ${x.cyclical ? '<p class="text-xs text-amber-300 mt-2"><i class="ph-fill ph-arrows-clockwise mr-1"></i>กำไรเจ้าของเคยติดลบใน 4 ปีล่าสุด: ธุรกิจวัฏจักร ปีล่าสุดอาจเป็นจุดสูงสุด — มูลค่าแบบไม่โต (EPV) ' + (isNum(x.epv) ? money(x.epv) : '—') + ' ใกล้ความจริงกว่าในช่วงขาลง</p>' : ''}
        <div class="grid grid-cols-1 lg:grid-cols-3 gap-6 mt-5">
            <div><div class="text-xs font-bold text-slate-300 mb-1">ถ้าสมมติฐานเปลี่ยน (มูลค่าต่อหุ้น)</div>${grid}<p class="text-[10px] text-slate-500 mt-1">เขียว = สูงกว่าราคาวันนี้ · ตัวขีดเส้นใต้ = กรณีกลาง</p></div>
            <div><div class="text-xs font-bold text-slate-300 mb-1">สมมติฐาน</div><ul class="text-xs text-slate-400 space-y-1">
                <li>กำไรเจ้าของ (FCF − ค่าตอบแทนเป็นหุ้น) ปีล่าสุด ${money(a.owner_earnings_ps)} / หุ้น · เฉลี่ย 3 ปี ${money(a.owner_earnings_avg3_ps)}</li>
                <li>เติบโต 5 ปีแรก: แย่ ${a.growth_pct.bear}% · กลาง ${a.growth_pct.base}% · ดี ${a.growth_pct.bull}% ${a.growth_assumed ? '(ไม่มีข้อมูลรายได้ สมมติ 5%)' : `(จากรายได้ 3 ปี ${isNum(h) ? h.toFixed(1) : '—'}% จำกัดที่ −5% ถึง 20%)`}</li>
                <li>ปีที่ 6-10 ลดลงเป็น ${a.terminal_growth_pct}% แล้วโต ${a.terminal_growth_pct}% ตลอดไป</li>
                <li>อัตราคิดลด ${a.discount_pct}% ${a.discount_method === 'fixed' ? 'เท่ากันทุกตัว' : `(beta ${a.beta_used})`} · cash-flow yield ${isNum(x.owner_earnings_yield_pct) ? x.owner_earnings_yield_pct + '%' : '—'}</li>
                <li>หักหนี้ทั้งหมด บวกเงินสด · P/กำไรเจ้าของ ${isNum(x.p_owner_earnings) ? x.p_owner_earnings + ' เท่า' : '—'} · P/B ${isNum(x.pb) ? x.pb : '—'}</li>
                <li class="text-slate-500">งบปี ${(a.statement_years || []).slice(0, 4).map(esc).join(', ')}${fxNote}</li></ul></div>
            <div><div class="text-xs font-bold text-slate-300 mb-1">คุณภาพธุรกิจ</div><ul class="text-xs space-y-1">
                ${ck(c.roe_15, `ROE ${isNum(q.roe_pct) ? q.roe_pct + '%' : '—'} (เกณฑ์ ≥ 15%)`)}
                ${ck(c.debt_3y, `หนี้สุทธิ ${isNum(q.net_debt_years) ? (q.net_debt_years < 0 ? 'ไม่มี (เงินสดมากกว่าหนี้)' : q.net_debt_years + ' ปีของกำไรเจ้าของ') : '—'} (เกณฑ์ ≤ 3 ปี)`)}
                ${ck(c.always_positive, `กำไรเจ้าของเป็นบวก ${q.owner_earnings_positive_years}/${q.owner_earnings_years} ปี`)}
                ${ck(c.no_dilution, `จำนวนหุ้น 3 ปี ${isNum(q.share_change_3y_pct) ? sgn(q.share_change_3y_pct, 1) : '—'} (เกณฑ์ไม่เพิ่มเกิน 2%)`)}
                <li class="text-slate-400">เงินสดจริงต่อกำไรบัญชี ${isNum(q.cash_conversion) ? q.cash_conversion.toFixed(2) + ' เท่า' : '—'}${isNum(q.cash_conversion) && q.cash_conversion < 0.7 ? ' (ต่ำ: ลงทุนหนักหรือกำไรไม่เป็นเงินสด)' : ''}</li>
                <li class="text-slate-400">Graham number ${money(x.graham)} · EPV ไม่โต ${isNum(x.epv) ? (x.epv > 0 ? money(x.epv) : 'ติดลบ') : '—'}</li></ul></div>
        </div>
        ${valueWalkthrough(sym, x, bar)}`;
}

// v4.12.1: the same 10 steps as the method section, with this stock's own numbers (valuation.json "breakdown")
function valueWalkthrough(sym, x, bar) {
    const b = x.breakdown, a = x.assumptions;
    if (!b) return '';
    const cur = esc(x.currency || '');
    const f = v => `<span class="font-mono text-slate-100">${v}</span>`;
    const pct = v => isNum(v) ? `${v}%` : '—';
    const step = (n, title, body) => `<li class="flex gap-3"><span class="shrink-0 w-6 h-6 rounded-full bg-emerald-500/15 border border-emerald-500/40 text-emerald-300 text-[11px] flex items-center justify-center font-bold">${n}</span><div class="min-w-0"><div class="text-slate-200 font-bold">${title}</div><div class="text-slate-400 mt-0.5 leading-relaxed">${body}</div></div></li>`;
    const fv = x.fair_value, h = a.revenue_growth_3y_pct, g = x.implied_growth_pct;
    const buy = fv.base * (1 - bar / 100);
    const betaNote = isNum(b.beta_raw) && Math.abs(b.beta_raw - a.beta_used) > 0.005 ? ` (beta จริง ${b.beta_raw} ปรับเข้ากรอบ 0.8–1.6)` : '';
    const rateStep = a.discount_method === 'fixed'
        ? `ใช้ ${f(pct(a.discount_pct))} เท่ากันทุกตัว = ผลตอบแทนต่อปีที่ต้องการ (ใกล้ผลตอบแทนระยะยาวของหุ้นสหรัฐ) ไม่ผูกกับดอกเบี้ยพันธบัตรวันนี้ (${pct(b.risk_free_pct)}) หรือ beta (${b.beta_raw ?? '—'}) เพราะผลทดสอบ 2010–2025 พบว่าแบบเดิมทำให้ป้ายถูก/แพงขึ้นกับดอกเบี้ยมากกว่าตัวหุ้น และเรียงลำดับหุ้นได้แย่กว่า`
        : `พันธบัตรสหรัฐ 10 ปี ${f(pct(b.risk_free_pct))} + beta ${f(a.beta_used)} × ${b.erp_pct}% = ${f(pct(a.discount_pct))}${betaNote}`;
    const signed = v => `${v >= 0 ? '+' : '−'} ${money(Math.abs(v))}`;
    const growthStep = a.growth_assumed || !isNum(b.revenue_from_bn)
        ? `ไม่มีข้อมูลรายได้ย้อนหลัง จึงสมมติ ${f(pct(a.growth_pct.base))} ต่อปี`
        : `รายได้ ${f(num(b.revenue_from_bn, 2))} → ${f(num(b.revenue_to_bn, 2))} พันล้าน ${cur} ใน ${b.revenue_years} ปี = โต ${f(pct(h))} ต่อปี → ใช้ ${f(pct(a.growth_pct.base))}${h !== a.growth_pct.base ? ' (จำกัดไว้ที่ −5% ถึง 20%)' : ''}`;
    const epvStep = !isNum(x.epv) ? 'กำไรเจ้าของเฉลี่ย 3 ปีติดลบ จึงคำนวณไม่ได้'
        : `กำไรเจ้าของเฉลี่ย 3 ปี ${money(a.owner_earnings_avg3_ps)} ÷ ${pct(a.discount_pct)} ${signed(b.net_cash_ps)} (เงินสด − หนี้) = ${f(money(x.epv))}`
          + (x.epv <= 0 ? ' · ติดลบเพราะหนี้สุทธิมากกว่ามูลค่าของกำไรปัจจุบัน' : x.epv < x.price ? ` · จากราคา ${money(x.price)} มี ${f(money(x.price - x.epv))} ที่จ่ายเพื่อการเติบโต` : ' · ราคาต่ำกว่ามูลค่าแม้ไม่โตเลย');
    return `<details class="mt-6 border-t border-slate-800 pt-4"><summary class="cursor-pointer select-none text-sm font-bold text-emerald-300"><i class="ph-bold ph-calculator mr-1"></i>ดูการคำนวณทีละขั้นของ ${esc(sym)}</summary>
        <ol class="mt-4 space-y-4 text-xs">
            ${step(1, 'กำไรของเจ้าของ (owner earnings)', `กระแสเงินสดอิสระ ${f(money(b.fcf_ps))} − ค่าตอบแทนพนักงานที่จ่ายเป็นหุ้น ${f(money(b.sbc_ps))} = ${f(money(a.owner_earnings_ps))} ต่อหุ้น (งบปี ${esc((a.statement_years || [])[0] || '—')})`)}
            ${step(2, 'อัตราการเติบโต', growthStep)}
            ${step(3, 'การเติบโต 3 ช่วง', `ปีที่ 1–5 โต ${f(pct(a.growth_pct.base))} ต่อปี · ปีที่ 6–10 ค่อย ๆ ลดลงจนเหลือ ${f(pct(a.terminal_growth_pct))} · หลังปีที่ 10 โต ${f(pct(a.terminal_growth_pct))} ต่อปีตลอดไป`)}
            ${step(4, 'อัตราคิดลด', rateStep)}
            ${step(5, 'รวมเป็นมูลค่าต่อหุ้น', `<table class="font-mono mt-1"><tbody>
                <tr><td class="pr-6 py-0.5">มูลค่าปัจจุบันของเงินสดปีที่ 1–10</td><td class="text-right text-slate-200">${money(b.pv_years_1_10_ps)}</td></tr>
                <tr><td class="pr-6 py-0.5">มูลค่าปัจจุบันหลังปีที่ 10 (terminal value)</td><td class="text-right text-slate-200">${money(b.pv_terminal_ps)}</td></tr>
                <tr><td class="pr-6 py-0.5">เงินสด − หนี้ทั้งหมด</td><td class="text-right ${b.net_cash_ps < 0 ? 'text-red-300' : 'text-emerald-300'}">${signed(b.net_cash_ps)}</td></tr>
                <tr class="border-t border-slate-700"><td class="pr-6 pt-1 text-slate-200">มูลค่ากลางต่อหุ้น</td><td class="text-right pt-1 text-emerald-300 font-bold">${money(fv.base)}</td></tr></tbody></table>
                <div class="mt-1">${b.terminal_share_pct}% ของมูลค่าธุรกิจมาจากหลังปีที่ 10 จึงอ่อนไหวต่อสมมติฐานมาก (ดูตาราง sensitivity ด้านบน)</div>`)}
            ${step(6, '3 กรณี', `โต ${pct(a.growth_pct.bear)} → ${f(money(fv.bear))} · โต ${pct(a.growth_pct.base)} → ${f(money(fv.base))} · โต ${pct(a.growth_pct.bull)} → ${f(money(fv.bull))}`)}
            ${step(7, 'Margin of safety', `(${money(fv.base)} − ${money(x.price)}) ÷ ${money(fv.base)} = ${f(sgn(x.margin_of_safety_pct, 1))} · ราคาที่ให้ margin of safety ${bar}% = ${money(fv.base)} × ${(1 - bar / 100).toFixed(1)} = ${f(money(buy))}`)}
            ${step(8, 'Reverse DCF', isNum(g) ? `ถ้าซื้อที่ราคา ${money(x.price)} กำไรเจ้าของต้องโต ${f((x.implied_growth_edge === 'above' ? 'มากกว่า ' : x.implied_growth_edge === 'below' ? 'น้อยกว่า ' : '') + g.toFixed(1) + '%')} ต่อปีใน 5 ปีแรกจึงจะได้ผลตอบแทน ${pct(a.discount_pct)} ต่อปี เทียบกับที่เคยโตจริง ${f(pct(h))}` : 'คำนวณไม่ได้ (มูลค่าตลาดต่ำกว่าเงินสดสุทธิ)')}
            ${step(9, 'EPV: มูลค่าถ้าไม่โตเลย', epvStep)}
            ${step(10, 'Graham number', isNum(x.graham) ? `√(22.5 × กำไรต่อหุ้น ${money(b.eps)} × มูลค่าทางบัญชีต่อหุ้น ${money(b.bvps)}) = ${f(money(x.graham))}` : 'คำนวณไม่ได้ (กำไรต่อหุ้นหรือมูลค่าทางบัญชีติดลบ)')}
        </ol>
        <p class="text-[10px] text-slate-500 mt-3">ตัวเลขปัดเศษ ผลรวมอาจคลาดเคลื่อนเล็กน้อย · อ่านคำอธิบายแต่ละเทคนิคได้ที่ "วิธีคำนวณ" ด้านล่าง</p></details>`;
}


// v4.13: data/value_backtest.json from scripts/value_backtest.py - the same valuation every April 2010-2025,
// from SEC filings known at the time, checked against what the stocks did next.
// v4.14: also the old and other discount rates, and plain owner-earnings yield bands
const RATE_LABEL = {
    fixed9: '9% ทุกตัว (ใช้ตอนนี้)', rf_beta: 'ดอกเบี้ย 10 ปี + beta×5% (เดิม)',
    fixed10: '10% ทุกตัว', norm: '4.5% คงที่ + beta×5%',
};
const pcSigned = (v, d = 1) => isNum(v) ? `${v > 0 ? '+' : ''}${v.toFixed(d)}%` : '—';

// v4.64: a second view for companies that spend heavily to grow: Greenwald's split of capex, with future growth paying
// for its own capex. The backtest ranked stocks worse with it than with plain FCF, so it explains the main value only.
const OE_LABEL = { oe_fcf: 'FCF − SBC', oe_funded: 'แยกเงินลงทุนเพื่อโต + การเติบโตจ่ายเงินลงทุนเอง', oe_maint: 'แยกเงินลงทุนเพื่อโต (ไม่นับเป็นต้นทุนเลย)' };
function altView(x) {
    const v = x && x.alt_funded;
    if (!v || !isNum(v.base) || !isNum(v.growth_capex_ps) || v.growth_capex_ps <= 0) return '';
    const OV = (appData.valueBacktest || {}).oe_variants || {};
    const top = k => (((OV[k] || {}).buckets || {})['5'] || [])[0];
    const tm = top('oe_fcf'), tf = top('oe_funded');
    const ev = tm && tf && isNum(tm.excess_ann_pct) && isNum(tf.excess_ann_pct)
        ? ` (ย้อนหลัง 2010–2025 หุ้นที่วิธีนี้บอกว่าถูก ≥ 30% นำ SPY ${pcSigned(tf.excess_ann_pct)} ต่อปีใน 5 ปี เทียบวิธีหลัก ${pcSigned(tm.excess_ann_pct)})` : '';
    const m = isNum(v.mos) ? (v.mos >= 0 ? `ต่ำกว่ามูลค่า ${Math.round(v.mos)}%` : `แพงกว่ามูลค่า ${Math.round(-v.mos)}%`) : '—';
    return `<div class="mt-3 p-3 rounded border border-sky-500/30 bg-sky-500/5 text-xs text-slate-300 leading-relaxed">
        <div class="font-bold text-sky-300 mb-1"><i class="ph-fill ph-scales mr-1"></i>มุมมองที่สอง: แยกเงินลงทุนเพื่อการเติบโต (แบบ Greenwald)</div>
        ปีล่าสุดจ่ายลงทุนเพื่อโตราว ${money(v.growth_capex_ps)} ต่อหุ้น (สินทรัพย์ถาวร ${isNum(v.ppe_to_sales) ? v.ppe_to_sales.toFixed(2) : '—'} เท่าของรายได้ × รายได้ที่เพิ่มขึ้น)
        ถ้าไม่นับส่วนนี้เป็นต้นทุน กำไรเจ้าของ = ${money(v.owner_earnings_ps)} ต่อหุ้น และเมื่อให้การเติบโตข้างหน้าจ่ายเงินลงทุนของมันเอง มูลค่ากลาง = <b class="text-white">${money(v.base)}</b> (${m})
        <div class="text-slate-500 mt-1">ใช้ประกอบเท่านั้น ไม่ใช่ตัวหลัก เพราะทดสอบย้อนหลังแล้วจัดอันดับหุ้นได้แย่กว่าวิธีหลัก${ev}</div></div>`;
}

// what happened to stocks with this margin of safety in the backtest (same discount rate as today)
function valueHistory(m) {
    const B = appData.valueBacktest, V = appData.valuation;
    const bk = B && B.horizons && B.horizons['5'] && B.horizons['5'].buckets;
    if (!bk || !isNum(m) || !V || B.main_rate !== `fixed${Math.round(V.discount_pct)}`) return '';
    const k = bk[m >= 30 ? 0 : m >= 10 ? 1 : m >= -10 ? 2 : m >= -50 ? 3 : 4];
    if (!k || !k.n) return '';
    return `<p class="text-[11px] text-slate-400 mt-3"><i class="ph ph-clock-counter-clockwise mr-1 text-sky-400"></i>ย้อนหลัง ${B.first_year}–${B.last_year}: หุ้นที่ MoS อยู่ในช่วง ${esc(k.bucket)} ชนะ SPY ใน 5 ปีถัดมา <b class="text-slate-200">${k.beat_spy_pct}%</b> ของ ${k.n} ครั้ง (เฉลี่ย ${pcSigned(k.excess_ann_pct)} ต่อปีเทียบ SPY) · ดูผลทดสอบเต็มด้านล่าง</p>`;
}

function renderValueBacktest() {
    const o = $('#value-backtest');
    if (!o) return;
    const B = appData.valueBacktest;
    const head = '<h3 class="text-lg font-bold text-white flex items-center gap-2 mb-1"><i class="ph-fill ph-clock-counter-clockwise text-sky-400"></i> ผลทดสอบย้อนหลัง: วิธีนี้แม่นแค่ไหน</h3>';
    if (!B || !B.horizons || !B.horizons['5']) { o.innerHTML = head + '<p class="text-sm text-slate-500 py-2">ยังไม่มีผลทดสอบ (scripts/value_backtest.py)</p>'; return; }
    const H = B.horizons, h5 = H['5'], top5 = h5.buckets[0], low5 = h5.buckets[h5.buckets.length - 1];
    const q5 = h5.quintiles.margin_of_safety, ic5 = h5.ic.margin_of_safety;
    const RV = B.rate_variants || {}, oldV = RV.rf_beta, mainV = RV[B.main_rate];
    const r5 = B.reach['5'] || {}, ivp = B.implied_vs_past || {}, rd = B.reverse_dcf || {};
    const fb5 = (B.fcf_bands || {})['5'] || [], fNeg = fb5[fb5.length - 1], fTop = fb5[0];
    const pc = pcSigned;
    const cl = v => !isNum(v) ? 'text-slate-500' : v > 0.05 ? 'text-emerald-400' : v < -0.05 ? 'text-red-400' : 'text-slate-300';
    const spread = q => q && isNum(q[4]) && isNum(q[0]) ? q[4] - q[0] : null;
    const reliable = ic5 && isNum(ic5.t_stat) && ic5.t_stat >= 2;
    const tile = (label, big, sub) => `<div class="p-3 rounded border border-slate-800 bg-slate-950/60"><div class="text-[11px] text-slate-500">${label}</div><div class="text-lg font-bold text-white mt-0.5 font-mono">${big}</div><div class="text-[11px] text-slate-400 mt-0.5 leading-snug">${sub}</div></div>`;
    const oldTop = oldV && oldV.buckets['5'][0];
    const vsOld = oldTop ? ` ดีกว่าวิธีเดิมที่ผูกกับดอกเบี้ยพันธบัตร (ชนะ ${oldTop.beat_spy_pct}% · ห่าง ${pc(spread(oldV.quintiles_5y))} ต่อปี)` : '';
    const verdict = reliable
        ? `หุ้นที่วิธีนี้บอกว่าถูกชนะหุ้นที่บอกว่าแพงอย่างสม่ำเสมอ (t = ${ic5.t_stat})`
        : `ด้วยอัตราคิดลด ${(B.main_rate || '').replace('fixed', '')}% ทุกตัว หุ้นที่ MoS ≥ 30% ชนะ SPY ใน 5 ปี ${top5.beat_spy_pct}% ของครั้ง (เฉลี่ย ${pc(top5.excess_ann_pct)} ต่อปี)${top5.beat_spy_pct < 55 ? ' เหมือนโยนเหรียญ' : ''} และหุ้นถูกสุด 20% ทำได้ดีกว่าแพงสุด 20% ราว ${pc(spread(q5))} ต่อปี ทิศทางถูก ${ic5.positive_years} จาก ${ic5.years} ปี${vsOld} แต่ยังเป็นข้อได้เปรียบเล็ก ๆ ที่ทางสถิติแยกจากโชคไม่ได้ (t = ${ic5.t_stat} ต้องถึง 2)`;
    const hz = ['1', '3', '5'].filter(k => H[k]);
    const bandTable = (rows, first) => rows.map((b, i) => `<tr class="border-t border-slate-800"><td class="py-1.5 pr-3 text-slate-200">${esc(b.bucket)}</td>${hz.map(k => { const x = first(k)[i] || {}; return `<td class="text-right px-2 ${cl(x.excess_ann_pct)}">${pc(x.excess_ann_pct)}</td><td class="text-right pr-3 text-slate-400">${isNum(x.beat_spy_pct) ? x.beat_spy_pct + '%' : '—'}</td>`; }).join('')}<td class="text-right text-slate-500">${(first('5')[i] || {}).n || 0}</td></tr>`).join('');
    const bandHead = label => `<thead class="text-slate-500"><tr><th class="text-left font-normal pr-3">${label}</th>${hz.map(k => `<th class="text-right font-normal px-2">${k} ปี</th><th class="text-right font-normal pr-3">ชนะ</th>`).join('')}<th class="text-right font-normal">ครั้ง (5 ปี)</th></tr></thead>`;
    const icRow = (key, label) => `<tr class="border-t border-slate-800"><td class="py-1.5 pr-3 text-slate-200">${label}</td>${hz.map(k => { const x = H[k].ic[key]; return x ? `<td class="text-right px-3 ${x.mean >= 0.05 ? 'text-emerald-400' : x.mean <= -0.02 ? 'text-red-400' : 'text-slate-300'}">${x.mean.toFixed(3)} <span class="text-slate-500 text-[10px]">(${x.positive_years}/${x.years} ปี)</span></td>` : '<td class="text-right px-3 text-slate-500">—</td>'; }).join('')}</tr>`;
    const rateRows = Object.keys(RATE_LABEL).filter(k => RV[k]).map(k => {
        const v = RV[k], ic = v.ic['5'] || {}, t = v.buckets['5'][0] || {}, sh = Object.values(v.share_undervalued_by_year || {}).filter(isNum);
        return `<tr class="border-t border-slate-800 ${k === B.main_rate ? 'bg-emerald-500/5' : ''}"><td class="py-1.5 pr-3 ${k === B.main_rate ? 'text-emerald-300 font-bold' : 'text-slate-200'}">${RATE_LABEL[k]}</td>
            <td class="text-right px-3">${isNum(ic.mean) ? ic.mean.toFixed(3) : '—'} <span class="text-slate-500 text-[10px]">(${ic.positive_years}/${ic.years})</span></td>
            <td class="text-right px-3">${isNum(t.beat_spy_pct) ? t.beat_spy_pct + '%' : '—'} <span class="${cl(t.excess_ann_pct)} text-[10px]">${pc(t.excess_ann_pct)}</span></td>
            <td class="text-right px-3 ${cl(spread(v.quintiles_5y))}">${pc(spread(v.quintiles_5y))}</td>
            <td class="text-right px-3 text-slate-300">${sh.length ? `${Math.min(...sh)}–${Math.max(...sh)}%` : '—'}</td>
            <td class="text-right px-3 ${isNum(v.share_vs_rf_corr) && Math.abs(v.share_vs_rf_corr) >= 0.5 ? 'text-red-400' : 'text-emerald-300'}">${isNum(v.share_vs_rf_corr) ? v.share_vs_rf_corr.toFixed(2) : '—'}</td></tr>`;
    }).join('');
    const OV = B.oe_variants || {}, mainOe = 'oe_' + (B.oe_method || 'fcf');
    const oeRows = Object.keys(OE_LABEL).filter(k => OV[k]).map(k => {
        const v = OV[k], ic = v.ic['5'] || {}, t = v.buckets['5'][0] || {}, main = k === mainOe;
        return `<tr class="border-t border-slate-800 ${main ? 'bg-emerald-500/5' : ''}"><td class="py-1.5 pr-3 ${main ? 'text-emerald-300 font-bold' : 'text-slate-200'}">${OE_LABEL[k]}${main ? ' (ใช้อยู่)' : ''}</td>
            <td class="text-right px-3">${isNum(ic.mean) ? ic.mean.toFixed(3) : '—'} <span class="text-slate-500 text-[10px]">(${ic.positive_years}/${ic.years})</span></td>
            <td class="text-right px-3">${isNum(t.beat_spy_pct) ? t.beat_spy_pct + '%' : '—'} <span class="${cl(t.excess_ann_pct)} text-[10px]">${pc(t.excess_ann_pct)}</span></td>
            <td class="text-right px-3 ${cl(spread(v.quintiles_5y))}">${pc(spread(v.quintiles_5y))}</td></tr>`;
    }).join('');
    // share of stocks flagged undervalued each year: the old rate-linked method vs the one used now
    const years = Object.keys((mainV || {}).share_undervalued_by_year || B.share_undervalued_by_year || {});
    const shNew = years.map(y => ((mainV || {}).share_undervalued_by_year || B.share_undervalued_by_year)[y]);
    const shOld = years.map(y => oldV ? oldV.share_undervalued_by_year[y] : null);
    const rf = years.map(y => (B.rf_by_year || {})[y]);
    const maxSh = Math.max(...shNew.concat(shOld).filter(isNum), 1);
    const bar = (v, c) => isNum(v) ? `<div class="flex-1 rounded-t ${c}" style="height:${Math.max(2, v / maxSh * 64)}px" title="${v}%"></div>` : '';
    const bars = years.map((y, i) => `<div class="flex flex-col items-center gap-1 flex-1 min-w-[26px]"><div class="text-[9px] text-slate-500">${isNum(shOld[i]) ? shOld[i] : ''}<span class="text-emerald-300">/${shNew[i]}</span></div><div class="w-full flex items-end gap-px h-16">${bar(shOld[i], 'bg-slate-500/60')}${bar(shNew[i], 'bg-emerald-500/70')}</div><div class="text-[9px] text-slate-500">${String(y).slice(2)}</div><div class="text-[9px] text-sky-300">${isNum(rf[i]) ? rf[i].toFixed(1) : ''}</div></div>`).join('');
    const ql = (B.quality_5y || []).map(q => `คุณภาพ ${esc(q.score)}: ${pc(q.excess_ann_pct)} ต่อปี`).join(' · ');
    o.innerHTML = head + `<p class="text-xs text-slate-500 mb-3">ใช้สูตรเดียวกับแท็บนี้ทุกวันที่ 1 เมษายน ${B.first_year}–${B.last_year} กับหุ้น ${esc(B.universe)} ใช้เฉพาะงบที่ยื่น SEC แล้ว ณ วันนั้น (ไม่รู้อนาคต) แล้วดูว่าหุ้นทำผลตอบแทนเทียบ SPY อย่างไรใน 1, 3, 5 ปีถัดมา · ${B.n_valued.toLocaleString()} หุ้น-ปีที่ประเมินได้</p>
        <div class="p-3 rounded border text-sm mb-4 ${reliable ? 'border-emerald-500/40 bg-emerald-500/10 text-emerald-100' : 'border-amber-500/40 bg-amber-500/10 text-amber-100'}"><b>สรุป:</b> ${verdict}</div>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mb-5">
            ${tile('MoS ≥ 30% ชนะ SPY ใน 5 ปี', `${top5.beat_spy_pct}%`, `ของ ${top5.n} ครั้ง · เฉลี่ย ${pc(top5.excess_ann_pct)} ต่อปีเทียบ SPY${oldTop ? ` · วิธีเดิม ${oldTop.beat_spy_pct}%` : ''}`)}
            ${tile('ถูกสุด 20% / แพงสุด 20%', `${pc(q5[4])} / ${pc(q5[0])}`, `ต่อปีเทียบ SPY ใน 5 ปี · ทิศทางถูก ${ic5.positive_years}/${ic5.years} ปี`)}
            ${tile('ราคาขึ้นถึงมูลค่าภายใน 5 ปี', `${r5.undervalued_reached_value_pct ?? '—'}%`, `ของหุ้นที่ MoS ≥ 30% · หุ้นที่ MoS ต่ำกว่า −50% ลงมาถึงมูลค่าแค่ ${r5.overvalued_fell_to_value_pct ?? '—'}%`)}
            ${fNeg && fNeg.n ? tile('Cash-flow yield ติดลบ (ยังเผาเงินสด)', `ชนะ ${fNeg.beat_spy_pct}%`, `ใน 5 ปี (${pc(fNeg.excess_ann_pct)} ต่อปีเทียบ SPY) · yield ${esc(fTop.bucket)}: ชนะ ${fTop.beat_spy_pct}%`) : ''}
        </div>
        <div class="grid grid-cols-1 2xl:grid-cols-2 gap-6">
            <div><div class="text-xs font-bold text-slate-300 mb-1">ผลตอบแทนเทียบ SPY ต่อปี ตาม margin of safety ตอนซื้อ</div>
                <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap">${bandHead('MoS ตอนซื้อ')}<tbody>${bandTable(H['1'].buckets, k => H[k].buckets)}</tbody></table></div>
                <p class="text-[10px] text-slate-500 mt-1">เฉลี่ยรายปีแล้วเฉลี่ยข้ามปี · "ชนะ" = % ของครั้งที่ทำได้ดีกว่า SPY · ค่าเฉลี่ยถูกดึงขึ้นด้วยหุ้นไม่กี่ตัวที่ขึ้นแรงมาก จึงควรดูคอลัมน์ "ชนะ" ประกอบ · ถ้าวิธีนี้แม่น แถวบนควรเขียวและแถวล่างควรแดงชัดเจน</p></div>
            <div><div class="text-xs font-bold text-slate-300 mb-1">เทียบกับตัววัดง่าย ๆ: เรียงลำดับหุ้นได้ถูกแค่ไหน</div>
                <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap"><thead class="text-slate-500"><tr><th class="text-left font-normal pr-3">ตัววัด</th>${hz.map(k => `<th class="text-right font-normal px-3">${k} ปี</th>`).join('')}</tr></thead><tbody>
                    ${icRow('margin_of_safety', 'Margin of safety (DCF แท็บนี้)')}${icRow('fcf_yield', 'ผลตอบแทนจากเงินสด (Cash-flow yield, กำไรเจ้าของ ÷ มูลค่าตลาด)')}${icRow('earnings_yield', 'ผลตอบแทนจากกำไร (Earnings yield = 1 ÷ P/E)')}</tbody></table></div>
                <p class="text-[10px] text-slate-500 mt-1">ค่าสหสัมพันธ์อันดับ (rank IC) เฉลี่ยรายปี: 0 = ทำนายไม่ได้ · 1 = เรียงถูกทั้งหมด · ในวงการลงทุนเชิงปริมาณ ค่าราว 0.05 ขึ้นไปที่สม่ำเสมอถือว่ามีประโยชน์ · (ปีที่เป็นบวก/ทั้งหมด)</p></div>
        </div>
        ${rateRows ? `<div class="mt-6"><div class="text-xs font-bold text-slate-300 mb-1">ลองเปลี่ยนอัตราคิดลด (ทดสอบกับข้อมูลชุดเดียวกัน)</div>
            <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap"><thead class="text-slate-500"><tr><th class="text-left font-normal pr-3">อัตราคิดลด</th><th class="text-right font-normal px-3">Rank IC 5 ปี</th><th class="text-right font-normal px-3">MoS ≥ 30% ชนะ SPY 5 ปี</th><th class="text-right font-normal px-3">ถูกสุด − แพงสุด 20%</th><th class="text-right font-normal px-3">หุ้นที่ดูถูก รายปี</th><th class="text-right font-normal px-3">สัมพันธ์กับดอกเบี้ย</th></tr></thead><tbody>${rateRows}</tbody></table></div>
            <p class="text-[10px] text-slate-500 mt-1">"สัมพันธ์กับดอกเบี้ย" = ความสัมพันธ์ระหว่างสัดส่วนหุ้นที่ดูถูกแต่ละปีกับผลตอบแทนพันธบัตร 10 ปี ใกล้ −1 = ป้ายถูก/แพงขึ้นกับดอกเบี้ยมากกว่าตัวหุ้น · ทั้ง 3 แบบที่ไม่ผูกกับดอกเบี้ยวันนั้นดีขึ้นใกล้เคียงกัน ข้อดีจึงมาจากการเลิกผูกกับดอกเบี้ย ไม่ใช่ตัวเลข 9% พอดี · เลือก 9% เพราะใกล้ผลตอบแทนระยะยาวของหุ้นสหรัฐ ส่วน 10% ทำให้หุ้นเกือบทั้งตลาดดูแพง (MoS มัธยฐาน ${RV.fixed10 ? RV.fixed10.median_mos + '%' : '—'} เทียบ ${mainV ? mainV.median_mos + '%' : '—'})</p></div>` : ''}
        ${oeRows ? `<div class="mt-6"><div class="text-xs font-bold text-slate-300 mb-1">ลองเปลี่ยนนิยามกำไรเจ้าของ: แยกเงินลงทุนเพื่อโตช่วยไหม</div>
            <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap"><thead class="text-slate-500"><tr><th class="text-left font-normal pr-3">กำไรเจ้าของ</th><th class="text-right font-normal px-3">Rank IC 5 ปี</th><th class="text-right font-normal px-3">MoS ≥ 30% ชนะ SPY 5 ปี</th><th class="text-right font-normal px-3">ถูกสุด − แพงสุด 20%</th></tr></thead><tbody>${oeRows}</tbody></table></div>
            <p class="text-[10px] text-slate-500 mt-1">แยกเงินลงทุนเพื่อโต = ส่วนของรายจ่ายลงทุนที่เท่ากับ สินทรัพย์ถาวรต่อรายได้ × รายได้ที่เพิ่มขึ้น (Greenwald) ทำให้บริษัทที่ลงทุนหนักดูถูกลง แต่ข้อมูลย้อนหลังบอกว่าเรียงหุ้นได้แย่กว่า จึงยังใช้ FCF − SBC เป็นหลัก</p></div>` : ''}
        ${fb5.length ? `<div class="mt-6"><div class="text-xs font-bold text-slate-300 mb-1">ผลตอบแทนเทียบ SPY ต่อปี ตาม cash-flow yield ตอนซื้อ (กำไรเจ้าของ ÷ มูลค่าตลาด)</div>
            <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap">${bandHead('Cash-flow yield')}<tbody>${bandTable(fb5, k => B.fcf_bands[k] || [])}</tbody></table></div>
            <p class="text-[10px] text-slate-500 mt-1">ตัววัดที่ง่ายที่สุด ไม่ต้องสมมติการเติบโตหรืออัตราคิดลด (คอลัมน์ "Yield" ในตารางด้านบน) · รวมบริษัทที่ยังเผาเงินสดซึ่ง DCF ประเมินไม่ได้ · สัญญาณที่ชัดที่สุดในการทดสอบนี้คือ yield ติดลบ</p></div>` : ''}
        ${years.length > 3 ? `<div class="mt-6"><div class="text-xs font-bold text-slate-300 mb-1">สัดส่วนหุ้นที่ถูกจัดว่า "ต่ำกว่ามูลค่า" (MoS ≥ 30%) แต่ละปี: <span class="text-slate-400">วิธีเดิม (เทา)</span> / <span class="text-emerald-300">9% ทุกตัว (เขียว)</span> · ตัวเลขสีฟ้า = ดอกเบี้ยพันธบัตร 10 ปี</div>
            <div class="flex items-end gap-1 overflow-x-auto pb-1">${bars}</div>
            <p class="text-[11px] text-slate-400 mt-1">วิธีเดิมให้ป้าย "ถูก" ตามดอกเบี้ย: ปี 2020 ดอกเบี้ย ${isNum((B.rf_by_year || {})['2020']) ? B.rf_by_year['2020'].toFixed(2) + '%' : '—'} → ${oldV ? oldV.share_undervalued_by_year['2020'] : '—'}% ของหุ้นดูถูก · ปี 2025 → ${oldV ? oldV.share_undervalued_by_year['2025'] : '—'}% (ความสัมพันธ์ ${oldV && isNum(oldV.share_vs_rf_corr) ? oldV.share_vs_rf_corr.toFixed(2) : '—'}) · วิธีใหม่อยู่ในช่วง ${shNew.length ? `${Math.min(...shNew.filter(isNum))}–${Math.max(...shNew.filter(isNum))}%` : '—'} ทุกปี (ความสัมพันธ์ ${mainV && isNum(mainV.share_vs_rf_corr) ? mainV.share_vs_rf_corr.toFixed(2) : '—'})</p></div>` : ''}
        <div class="mt-5 text-sm text-slate-300"><div class="font-bold text-white mb-1">ควรใช้ผลนี้อย่างไร</div><ul class="list-disc pl-5 space-y-1 text-slate-400 text-xs leading-relaxed">
            <li><b class="text-slate-200">ใช้ MoS เป็นตัวกรองเบื้องต้น ไม่ใช่สัญญาณซื้อ</b>: หุ้นที่ MoS ≥ 30% ชนะ SPY ${top5.beat_spy_pct}% ของครั้ง ดีกว่าโยนเหรียญเล็กน้อย ต้องดูคุณภาพและหาเหตุผลว่าทำไมราคาถูกประกอบเสมอ</li>
            <li><b class="text-slate-200">"ราคาคาดหวังการเติบโตสูง"</b> (เดิมเรียก "สูงกว่ามูลค่า") <b class="text-slate-200">ไม่ได้แปลว่าราคาจะลง</b>: หุ้นที่ MoS ต่ำกว่า −50% ลงมาถึงมูลค่าเพียง ${r5.overvalued_fell_to_value_pct ?? '—'}% ใน 5 ปี แต่โดยเฉลี่ยแพ้ SPY ${pc(low5.excess_ann_pct)} ต่อปี (ชนะ ${low5.beat_spy_pct}%) จึงเป็นสัญญาณให้ระวัง ไม่ใช่สัญญาณขาย</li>
            <li><b class="text-slate-200">Reverse DCF</b>: หุ้นที่ราคาต้องการการเติบโตต่ำกว่าที่บริษัทเคยทำได้ ชนะ SPY ${ivp.below_past ? ivp.below_past.beat_spy_pct + '%' : '—'} ของครั้ง (${ivp.below_past ? pc(ivp.below_past.excess_ann_pct) : '—'} ต่อปี) ส่วนที่ต้องการสูงกว่าอดีตเกิน 5 จุด ชนะ ${ivp.far_above_past ? ivp.far_above_past.beat_spy_pct + '%' : '—'} (${ivp.far_above_past ? pc(ivp.far_above_past.excess_ann_pct) : '—'} ต่อปี)</li>
            <li><b class="text-slate-200">Cash-flow yield ติดลบคือสัญญาณเตือนที่ชัดที่สุด</b>: บริษัทที่ยังเผาเงินสดชนะ SPY ใน 5 ปีเพียง ${fNeg ? fNeg.beat_spy_pct + '%' : '—'} ของครั้ง · P/E ทำนายไม่ได้เลยในช่วงนี้</li>
            <li>${ql} — คุณภาพต่ำแพ้ตลาด แต่คุณภาพสูงสุดไม่ได้ชนะ</li>
        </ul></div>
        <div class="mt-4 p-3 rounded border border-slate-700 bg-slate-950/60 text-[11px] text-slate-400 leading-relaxed"><b class="text-slate-300">ข้อจำกัดของการทดสอบ:</b>
            งบแบบอ่านด้วยเครื่องของ SEC เริ่มปี 2009 จึงมีงบย้อนหลังราว 20 ปี (ตั้งแต่ปีงบ 2007) แต่ประเมินได้ ${B.last_year - B.first_year + 1} ครั้ง และผล 5 ปีมีเพียง ${ic5.years} ครั้ง ·
            ใช้รายชื่อ S&P 500 ปัจจุบัน บริษัทที่ล้มละลาย ถูกซื้อ หรือหลุดดัชนีไม่อยู่ในการทดสอบ ซึ่งเข้าข้างหุ้นราคาถูก ผลจริงอาจแย่กว่านี้ ·
            ทดสอบอัตราคิดลด ${Object.keys(RV).length || 1} แบบกับข้อมูลชุดเดียวกัน แบบที่ดีที่สุดอาจดีเพราะโชคบางส่วน ·
            ที่อัตรา 9% ราคามักต้องการการเติบโตสูงกว่าที่บริษัททำได้จริง (มัธยฐาน ${rd.median_implied_pct ?? '—'}% เทียบ ${rd.median_realised_pct ?? '—'}% ต่อปี) แต่หุ้นยังให้ผลตอบแทนดีเพราะ P/E ของทั้งตลาดสูงขึ้นในช่วงนี้ จึงไม่ได้แปลว่าตลาดคาดผิด ·
            ช่วง 2010–2025 เป็นช่วงที่การลงทุนแบบ value ทำได้แย่ที่สุดช่วงหนึ่งในประวัติศาสตร์ (หุ้นเติบโตชนะ) ผลในยุคอื่นอาจต่างออกไป ·
            ไม่รวมกลุ่มการเงินและอสังหา ข้ามหุ้น-ปีที่ข้อมูลไม่ครบ ไม่หักค่าธรรมเนียม · ราคาจาก Yahoo Finance · ทดสอบเมื่อ ${esc((B.generated_at || '').slice(0, 10))}</div>`;
}
