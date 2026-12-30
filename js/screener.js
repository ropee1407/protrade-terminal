// ProTrade dashboard: Screener tab: data/screener.json (v4.66). Nasdaq-100 + S&P 100 on price rules only, no AI.
// Plain script: shares the global scope of the other js/ files (kpiTile and thaiDate come from brief.js).

const SECTOR_TH = {
    'Information Technology': 'เทคโนโลยี', 'Communication Services': 'สื่อสาร', 'Consumer Discretionary': 'สินค้าฟุ่มเฟือย',
    'Consumer Staples': 'สินค้าจำเป็น', 'Health Care': 'สุขภาพ', 'Financials': 'การเงิน', 'Industrials': 'อุตสาหกรรม',
    'Energy': 'พลังงาน', 'Utilities': 'สาธารณูปโภค', 'Materials': 'วัตถุดิบ', 'Real Estate': 'อสังหาฯ'
};
const SCR_TREND = { up: ['ขาขึ้น', 'text-emerald-400'], down: ['ขาลง', 'text-red-400'], mixed: ['ไม่ชัด', 'text-slate-400'], unknown: ['—', 'text-slate-400'] };
const SCR_RULE = { bull: ['ขึ้น', 'text-emerald-400'], neutral: ['รอ', 'text-slate-400'], bear: ['ลง', 'text-red-400'] };
const SCR_COLS = [
    ['s', 'หุ้น', 'text-left'], ['chg_1d', '1 วัน'], ['ret_1m', '1 เดือน'], ['mom_12_1', 'โมเมนตัม 12-1'],
    ['rs_3m', 'เทียบ SPY 3 ด.'], ['from_high', 'จากจุดสูง 1 ปี'], ['trend', 'เทรนด์'], ['rsi', 'RSI'],
    ['vol_1y', 'ผันผวน/ปี'], ['rule', 'กฎ']
];
let scr = { sort: 'mom_12_1', dir: -1, q: '', sector: '', idx: '', calm: true, up: false, watch: false, all: false };

// Filter and sort the rows the way the controls say (pure, so the smoke test can check it).
function screenRows(rows, f) {
    const q = (f.q || '').trim().toUpperCase();
    const out = (rows || []).filter(r => (!q || r.s.includes(q) || (r.name || '').toUpperCase().includes(q))
        && (!f.sector || r.sector === f.sector) && (!f.idx || (r.in || []).includes(f.idx))
        && (!f.calm || r.calm === true) && (!f.up || r.trend === 'up') && (!f.watch || r.w));
    const k = f.sort || 'mom_12_1', d = f.dir || -1;
    const val = r => k === 's' || k === 'trend' || k === 'rule' ? String(r[k] || '') : (isNum(r[k]) ? r[k] : null);
    return out.sort((a, b) => {
        const x = val(a), y = val(b);
        if (x === null || y === null) return x === null ? (y === null ? 0 : 1) : -1;  // blanks always last
        return (typeof x === 'string' ? x.localeCompare(y) : x - y) * d;
    });
}

function renderScreener() {
    const box = $('#screen-output');
    if (!box) return;
    const D = appData.screener;
    if (!D || !Array.isArray(D.rows)) {
        box.innerHTML = `<div class="card p-5"><h3 class="text-sm font-bold text-slate-300"><i class="ph ph-funnel mr-2 text-blue-400"></i>คัดกรอง Nasdaq-100 + S&P 100</h3>
            <p class="text-sm text-slate-400 mt-2">ยังไม่มีข้อมูล — ตารางนี้จะมาพร้อมรอบอัปเดตรายวันครั้งถัดไป (หลังตลาดสหรัฐฯ ปิด)</p></div>`;
        return;
    }
    const pct = (x, d = 1) => isNum(x) ? (x > 0 ? '+' : '') + x.toFixed(d) + '%' : '—';
    const tone = x => !isNum(x) ? 'text-slate-400' : x > 0 ? 'text-emerald-400' : x < 0 ? 'text-red-400' : 'text-slate-300';
    const R = D.rule || {}, B = D.breadth || {}, spy = D.spy || {};
    const picks = (R.picks || []).map(s => `<span class="px-2 py-0.5 rounded border border-blue-500/40 bg-blue-500/10 text-blue-300 font-mono text-xs">${esc(s)}</span>`).join(' ');
    const riskNote = R.risk_on === false
        ? `<p class="text-sm text-amber-300 mt-2"><i class="ph-fill ph-warning mr-1"></i>แต่ตอนนี้ SPY ต่ำกว่าค่าเฉลี่ย 10 เดือน กฎนี้จึงจะถือพันธบัตร (IEF) แทนหุ้นทั้งหมด จนกว่าตลาดจะกลับขึ้นเหนือเส้น</p>`
        : R.risk_on === true ? `<p class="text-sm text-slate-400 mt-2">SPY อยู่เหนือค่าเฉลี่ย 10 เดือน กฎนี้จึงถือหุ้นได้ตามปกติ</p>` : '';
    const tiles = [
        kpiTile('อยู่เหนือเส้น 200 วัน', isNum(B.above_200_pct) ? B.above_200_pct + '%' : '—', 'ของหุ้นทั้งหมด (ความกว้างตลาด)',
            !isNum(B.above_200_pct) ? 'neutral' : B.above_200_pct >= 60 ? 'good' : B.above_200_pct < 40 ? 'bad' : 'warn'),
        kpiTile('อยู่ในขาขึ้น', isNum(B.uptrend_pct) ? B.uptrend_pct + '%' : '—', 'ราคาและเส้น 20 วันเหนือเส้น 50 วัน'),
        kpiTile('SPY โมเมนตัม 12-1', pct(spy.mom_12_1), `3 เดือน ${pct(spy.ret_3m)}`, isNum(spy.mom_12_1) ? (spy.mom_12_1 > 0 ? 'good' : 'bad') : 'neutral'),
        kpiTile('ผันผวนเกิน ' + (D.vol_cap_pct || 45) + '%/ปี', `${R.excluded_volatile || 0} ตัว`, 'กฎตัดออก (หุ้นซิ่ง)', (R.excluded_volatile || 0) ? 'warn' : 'neutral')
    ].join('');
    const sectors = Object.keys(D.sectors || {}).sort();
    const opt = (v, label, cur) => `<option value="${esc(v)}"${v === cur ? ' selected' : ''}>${esc(label)}</option>`;
    const check = (id, label, on) => `<label class="flex items-center gap-1.5 text-xs text-slate-300 cursor-pointer whitespace-nowrap"><input type="checkbox" data-f="${id}"${on ? ' checked' : ''} class="accent-blue-500">${label}</label>`;
    const rows = screenRows(D.rows, scr);
    const shown = scr.all ? rows : rows.slice(0, 40);
    const head = SCR_COLS.map(([k, label, al]) => `<th class="${al || 'text-right'} font-normal px-2 py-2 ${k === 's' ? 'sticky left-0 bg-slate-900 z-10' : ''}"><button data-k="${k}" class="hover:text-white ${scr.sort === k ? 'text-blue-300 font-semibold' : ''}">${label}${scr.sort === k ? (scr.dir < 0 ? ' ▼' : ' ▲') : ''}</button></th>`).join('');
    const body = shown.map(r => {
        const tr = SCR_TREND[r.trend] || SCR_TREND.unknown, ru = SCR_RULE[r.rule] || SCR_RULE.neutral;
        const pick = (R.picks || []).includes(r.s);
        const ai = ((appData.analysis && appData.analysis.tickers) || {})[r.s];
        const aiChip = ai && ai.bias ? `<button data-go="${esc(r.s)}" class="ml-1 text-[10px] px-1.5 rounded border ${({ bull: 'border-emerald-500/40 text-emerald-300', bear: 'border-red-500/40 text-red-300' })[ai.bias] || 'border-slate-600 text-slate-300'}" title="ดูบทวิเคราะห์ AI">AI ${({ bull: 'ขึ้น', bear: 'ลง' })[ai.bias] || 'ยืนดู'}</button>` : '';
        return `<tr class="border-t border-slate-800 hover:bg-slate-800/40">
            <td class="px-2 py-1.5 sticky left-0 bg-slate-900 z-10"><div class="flex items-center gap-1.5"><span class="font-mono font-bold text-slate-100">${esc(r.s)}</span>${r.w ? '<i class="ph-fill ph-target text-blue-400" title="อยู่ในรายชื่อที่ AI วิเคราะห์"></i>' : ''}${pick ? '<i class="ph-fill ph-check-circle text-emerald-400" title="กฎโมเมนตัมเลือกวันนี้"></i>' : ''}${aiChip}</div>
                <div class="text-[11px] text-slate-400 max-w-[11rem] truncate font-sans">${esc(r.name || '')} · ${esc(SECTOR_TH[r.sector] || r.sector || '')}</div></td>
            <td class="px-2 text-right ${tone(r.chg_1d)}">${pct(r.chg_1d, 2)}</td>
            <td class="px-2 text-right ${tone(r.ret_1m)}">${pct(r.ret_1m)}</td>
            <td class="px-2 text-right ${tone(r.mom_12_1)}">${pct(r.mom_12_1, 0)}${isNum(r.mom_pct) ? `<div class="text-[10px] text-slate-400">อันดับ ${r.mom_pct}/100</div>` : ''}</td>
            <td class="px-2 text-right ${tone(r.rs_3m)}">${pct(r.rs_3m)}</td>
            <td class="px-2 text-right ${tone(r.from_high)}">${pct(r.from_high)}</td>
            <td class="px-2 text-right ${tr[1]} font-sans">${tr[0]}${r.above_200 === false ? '<div class="text-[10px] text-slate-400">ใต้เส้น 200</div>' : ''}</td>
            <td class="px-2 text-right ${isNum(r.rsi) && (r.rsi >= 70 || r.rsi <= 30) ? 'text-amber-400' : 'text-slate-300'}">${isNum(r.rsi) ? r.rsi.toFixed(0) : '—'}</td>
            <td class="px-2 text-right ${r.calm === false ? 'text-amber-400' : 'text-slate-300'}">${isNum(r.vol_1y) ? r.vol_1y.toFixed(0) + '%' : '—'}</td>
            <td class="px-2 text-right ${ru[1]} font-sans">${ru[0]}</td></tr>`;
    }).join('');
    const secRows = sectors.map(k => { const s = D.sectors[k]; return `<tr class="border-t border-slate-800"><td class="py-1 pr-3 text-slate-300 font-sans">${esc(SECTOR_TH[k] || k)}</td><td class="text-right px-2 text-slate-300">${s.n}</td><td class="text-right px-2 ${tone(s.avg_mom)}">${pct(s.avg_mom, 0)}</td><td class="text-right pl-2 text-slate-300">${s.above_200_pct}%</td></tr>`; }).join('');
    const issues = [(D.missing || []).length ? `ไม่มีราคา: ${D.missing.map(esc).join(', ')}` : '', (D.stale || []).length ? `ราคาเก่ากว่าวันอ้างอิง: ${D.stale.map(esc).join(', ')}` : ''].filter(Boolean).join(' · ');

    box.innerHTML = `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">คัดกรองด้วยกฎ ไม่ใช้ AI · ราคาถึง ${thaiDate(D.asof)} · ${D.priced}/${D.count} ตัว</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 text-white">Nasdaq-100 + S&amp;P 100 ในตารางเดียว</h2>
        <p class="text-sm text-slate-300 mt-1 max-w-3xl">ตัวเลขทุกช่องมาจากราคาปิดย้อนหลังเท่านั้น ใช้ดูภาพรวมและหาตัวที่น่าศึกษาต่อ ไม่ใช่คำแนะนำซื้อขาย</p>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        <div class="mt-4 p-3 rounded-lg border border-slate-800 bg-slate-950/70">
            <div class="text-sm text-slate-200 font-semibold"><i class="ph-fill ph-check-circle text-emerald-400 mr-1"></i>ถ้าใช้กฎ "โมเมนตัม 12-1 สูงสุด ${R.top_n || 10} ตัว ตัดหุ้นผันผวนเกิน ${D.vol_cap_pct || 45}%/ปี" จัดพอร์ตวันนี้ จะได้:</div>
            <div class="flex flex-wrap gap-1.5 mt-2">${picks || '<span class="text-sm text-slate-400">—</span>'}</div>${riskNote}
            <p class="text-xs text-slate-400 mt-2">กฎเดียวกับแผน STOCK_MOM_TREND ในหน้า "ผลงาน & ความเสี่ยง" ซึ่งทดสอบกับอนาคตจริง (แผนนั้นจัดพอร์ตเดือนละครั้งจากหุ้นใหญ่ 40 ตัว จึงอาจถือคนละชุด)</p>
        </div></div>
    <div class="card p-4 sm:p-5">
        <div class="flex flex-wrap items-center gap-2 mb-3">
            <div class="relative"><i class="ph ph-magnifying-glass absolute left-2 top-2 text-slate-400"></i><input data-f="q" value="${esc(scr.q)}" placeholder="ค้นหาชื่อ/สัญลักษณ์" autocomplete="off" class="bg-slate-950 border border-slate-700 rounded pl-7 pr-2 py-1 text-sm text-slate-200 w-44"></div>
            <select data-f="sector" class="bg-slate-950 border border-slate-700 rounded px-2 py-1 text-sm text-slate-200">${opt('', 'ทุกกลุ่ม', scr.sector)}${sectors.map(k => opt(k, SECTOR_TH[k] || k, scr.sector)).join('')}</select>
            <select data-f="idx" class="bg-slate-950 border border-slate-700 rounded px-2 py-1 text-sm text-slate-200">${opt('', 'ทั้งสองดัชนี', scr.idx)}${opt('NDX', 'Nasdaq-100', scr.idx)}${opt('SP100', 'S&P 100', scr.idx)}</select>
            ${check('calm', 'ตัดหุ้นผันผวนสูง', scr.calm)}${check('up', 'เฉพาะขาขึ้น', scr.up)}${check('watch', 'เฉพาะที่ AI วิเคราะห์', scr.watch)}
            <span class="text-xs text-slate-400 ml-auto">${rows.length} ตัว</span>
        </div>
        <div class="overflow-x-auto"><table class="w-full text-xs font-mono whitespace-nowrap"><thead class="text-slate-400 font-sans"><tr>${head}</tr></thead><tbody>${body || `<tr><td colspan="10" class="py-4 text-center text-slate-400 font-sans">ไม่มีหุ้นตรงเงื่อนไข</td></tr>`}</tbody></table></div>
        ${rows.length > 40 ? `<button data-f="all" class="btn2 mt-3 text-xs">${scr.all ? 'แสดง 40 ตัวแรก' : `แสดงทั้งหมด ${rows.length} ตัว`}</button>` : ''}
        <p class="text-xs text-slate-400 mt-3"><i class="ph-fill ph-target text-blue-400"></i> = อยู่ในรายชื่อที่ AI วิเคราะห์ (ปุ่ม AI = ดูบทวิเคราะห์ · ทุกวันระบบเพิ่ม ${(((appData.analysis || {}).meta || {}).screen_adds || []).length || 5} ตัวแรกที่กฎเลือกและไม่อยู่ใน watchlist ให้ AI วิเคราะห์ด้วย แยกผลงานได้ในหน้า "ผลงาน & ความเสี่ยง") · <i class="ph-fill ph-check-circle text-emerald-400"></i> = กฎโมเมนตัมเลือกวันนี้ · โมเมนตัม 12-1 = ผลตอบแทน 12 เดือนโดยไม่นับเดือนล่าสุด · กฎ = กฎเทคนิคชุดเดียวกับที่ใช้เทียบกับ AI (ไม่เคยทายลง) ${issues ? '· ' + issues : ''}</p>
    </div>
    <div class="card p-4 sm:p-5">
        <h3 class="text-sm font-bold text-slate-300 mb-2"><i class="ph ph-chart-bar mr-2 text-blue-400"></i>แยกตามกลุ่มอุตสาหกรรม</h3>
        <div class="overflow-x-auto"><table class="text-xs font-mono whitespace-nowrap"><thead class="text-slate-400 font-sans"><tr><th class="text-left font-normal pr-3">กลุ่ม</th><th class="text-right font-normal px-2">จำนวน</th><th class="text-right font-normal px-2">โมเมนตัมเฉลี่ย</th><th class="text-right font-normal pl-2">เหนือเส้น 200 วัน</th></tr></thead><tbody>${secRows}</tbody></table></div>
        <p class="text-xs text-slate-400 mt-3">อ่านอย่างไร: โมเมนตัม (หุ้นที่ขึ้นแรงช่วง 12 เดือนมักไปต่ออีกระยะ) มีหลักฐานในงานวิจัยมายาวนาน แต่ช่วงหลังอ่อนลง และเคยพังหนักตอนตลาดกลับตัวเร็ว เช่นปี 2009 · รายชื่อดัชนีคือผู้รอดชีวิตวันนี้ (สมาชิกดัชนีเปลี่ยนได้ ปรับรายชื่อปีละไม่กี่ครั้ง)</p>
    </div>`;
}

// One delegated handler for the whole panel: controls keep their state in `scr` and re-render the table.
function initScreener() {
    const box = $('#screen-output');
    if (!box || box.dataset.wired) return;
    box.dataset.wired = '1';
    box.addEventListener('click', e => {
        const k = e.target.closest('button[data-k]');
        if (k) { scr.dir = scr.sort === k.dataset.k ? -scr.dir : (k.dataset.k === 's' ? 1 : -1); scr.sort = k.dataset.k; renderScreener(); return; }
        if (e.target.closest('button[data-f="all"]')) { scr.all = !scr.all; renderScreener(); return; }
        const go = e.target.closest('button[data-go]');
        if (go) { pick(go.dataset.go); setTab('insight'); }
    });
    box.addEventListener('change', e => {
        const f = e.target.dataset && e.target.dataset.f;
        if (!f || f === 'q') return;
        scr[f] = e.target.type === 'checkbox' ? e.target.checked : e.target.value;
        renderScreener();
    });
    box.addEventListener('input', e => {
        if (!(e.target.dataset && e.target.dataset.f === 'q')) return;
        scr.q = e.target.value;
        const pos = e.target.selectionStart;
        renderScreener();
        const inp = box.querySelector('input[data-f="q"]');
        if (inp) { inp.focus(); inp.setSelectionRange(pos, pos); }
    });
}
