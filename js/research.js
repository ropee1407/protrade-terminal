// ProTrade dashboard: Research tab: data/research.json (long-history pattern tests).
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

// v4.8: data/research.json from scripts/long_research.py (monthly). Index/factor level, not per stock.
let researchShowAll = false;
function renderResearch() {
    const o = $('#research-output');
    const R = appData.research;
    const rb = $('#research-brief');
    if (rb) rb.innerHTML = researchBrief(R);
    const ev = $('#evidence-output');
    if (ev) { const h = evidenceTable(); ev.innerHTML = h; ev.classList.toggle('hidden', !h); }
    renderSavings();
    renderRebal();
    if (!R || !Array.isArray(R.tests)) {
        o.innerHTML = `<h3 class="text-sm font-bold text-slate-300 uppercase tracking-wider mb-2"><i class="ph ph-hourglass-medium mr-2 text-amber-400"></i>วิจัยข้อมูลระยะยาว</h3>
            <p class="text-sm text-slate-500">ยังไม่มีผล — รอ workflow "ProTrade Long-History Research" (รันเดือนละครั้ง)</p>`;
        return;
    }
    const V = {
        survived: ['ผ่าน', 'bg-emerald-500/15 text-emerald-300 border-emerald-500/40', 'เจอในข้อมูลเก่า และยังได้ผลหลังปี ' + R.split.slice(0, 4)],
        weakened: ['อ่อนลง', 'bg-amber-500/15 text-amber-300 border-amber-500/40', 'ทิศเดิม แต่หลังปี ' + R.split.slice(0, 4) + ' แยกจากดวงไม่ได้'],
        failed: ['หายไป', 'bg-red-500/15 text-red-300 border-red-500/40', 'เคยได้ผล แต่หลังปี ' + R.split.slice(0, 4) + ' กลับทิศ'],
        none: ['ไม่พบ', 'bg-slate-700/40 text-slate-400 border-slate-600', 'ไม่เคยเด่นพอจะแยกจากดวงตั้งแต่แรก'],
        untested: ['ไม่พอทดสอบ', 'bg-slate-700/40 text-slate-400 border-slate-600', 'ข้อมูลหลังแบ่งไม่พอ'],
    };
    const badge = v => { const x = V[v] || V.none; return `<span class="text-[10px] px-2 py-0.5 rounded border ${x[1]} whitespace-nowrap" title="${esc(x[2])}">${x[0]}</span>`; };
    const pct = (x, d = 2) => typeof x === 'number' ? (x > 0 ? '+' : '') + x.toFixed(d) + '%' : '—';
    const cell = st => {
        if (!st) return '<span class="text-slate-500">—</span>';
        const ci = Array.isArray(st.ci95) && st.ci95[0] != null ? `<div class="text-[10px] text-slate-500">${pct(st.ci95[0])} ถึง ${pct(st.ci95[1])}</div>` : '';
        const clear = Array.isArray(st.ci95) && (st.ci95[0] > 0 || st.ci95[1] < 0);
        return `<div class="${clear ? (st.diff > 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-300'}">${pct(st.diff, 3)}</div>${ci}`;
    };
    const order = { survived: 0, weakened: 1, failed: 2, untested: 3, none: 4 };
    const tests = [...R.tests].sort((a, b) => (order[a.verdict] - order[b.verdict]) || ((b.holdout_only ? 1 : 0) - (a.holdout_only ? 1 : 0)));
    const shown = researchShowAll ? tests : tests.filter(t => t.verdict !== 'none' || t.holdout_only);
    const today = t => t.today_on === true ? '<span class="text-blue-300">เปิด</span>' : t.today_on === false ? '<span class="text-slate-500">ปิด</span>'
        : Array.isArray(t.today_top) && t.today_top.length ? `<span class="text-blue-300">${t.today_top.map(esc).join(', ')}</span>` : '<span class="text-slate-500">—</span>';
    const decades = t => Object.entries(t.by_decade || {}).map(([d, v]) =>
        `<span class="inline-block mr-1 ${v > 0 ? 'text-emerald-500/80' : 'text-red-400/80'}">${esc(d)} ${pct(v, 2)}</span>`).join('');
    const rows = shown.map(t => `<tr class="border-t border-slate-800/70 align-top">
        <td class="py-2 pr-3 sticky left-0 z-10 bg-slate-900"><div class="font-bold text-slate-200 whitespace-normal max-w-[200px] sm:max-w-none">${esc(t.name)}</div><div class="text-[11px] text-slate-500 max-w-[280px] whitespace-normal">${esc(t.desc)}</div>
            <div class="text-[10px] text-slate-500 font-mono mt-1 whitespace-normal max-w-[320px]">${decades(t)}</div></td>
        <td class="py-2 pr-3 text-slate-400">${t.horizon_days} วัน</td>
        <td class="py-2 pr-3 font-mono">${cell(t.discovery)}</td>
        <td class="py-2 pr-3 font-mono">${cell(t.holdout)}</td>
        <td class="py-2 pr-3 font-mono">${cell(t.last10y)}</td>
        <td class="py-2 pr-3">${badge(t.verdict)}${t.holdout_only ? '<div class="text-[10px] text-sky-300 mt-1">เพิ่งเห็นหลังปี ' + R.split.slice(0, 4) + ' · ยังนับไม่ได้</div>' : ''}</td>
        <td class="py-2 text-xs">${today(t)}</td></tr>`).join('');
    const spans = R.data_spans || {};
    const spanTxt = [['ข้อมูล S&P 500', spans.spx], ['Factor', spans.factors], ['ETF รายกลุ่ม', spans.sectors]]
        .filter(([, s]) => s).map(([n, s]) => `${n} ${esc(s[0].slice(0, 4))}–${esc(s[1].slice(0, 4))}`).join(' · ');
    o.innerHTML = `<div class="section-h"><i class="ph-fill ph-hourglass-medium text-amber-400"></i> ผลทดสอบแต่ละรูปแบบ</div>
        <p class="text-xs text-slate-400 mb-1">ใช้ข้อมูลถึงปี ${esc(R.split.slice(0, 4))} หารูปแบบ แล้วเอาข้อมูลหลังจากนั้นมาทดสอบว่ายังได้ผลไหม ตัวเลข = ผลตอบแทนเฉลี่ยต่อช่วงถือ เทียบกับวันปกติ พร้อมช่วงความเชื่อมั่น 95% (เขียว/แดง = แยกจากดวงได้)</p>
        <p class="text-[11px] text-slate-500 font-mono mb-3">${spanTxt}</p>
        <div class="flex items-center justify-between mb-2">
            <span class="text-xs text-slate-500">${researchShowAll ? 'แสดงทั้งหมด' : 'แสดงเฉพาะที่เคยเด่นหรือเพิ่งปรากฏ'} (${shown.length}/${tests.length})</span>
            <button id="research-toggle" class="text-xs px-2 py-1 rounded border border-slate-700 text-slate-300 hover:bg-slate-800">${researchShowAll ? 'ซ่อนที่ไม่พบ' : 'แสดงทั้งหมด'}</button>
        </div>
        <div class="overflow-x-auto"><table class="w-full text-sm whitespace-nowrap">
            <thead><tr class="text-xs text-slate-400 text-left">
                <th class="pb-2 pr-3 sticky left-0 z-10 bg-slate-900">รูปแบบ</th><th class="pb-2 pr-3" title="ถือกี่วันทำการหลังสัญญาณ">ถือ</th><th class="pb-2 pr-3" title="ข้อมูลที่ใช้ค้นหารูปแบบ">ช่วงค้นพบ (ถึง ${esc(R.split.slice(0, 4))})</th>
                <th class="pb-2 pr-3" title="ข้อมูลที่ไม่ได้ใช้ตอนค้นหา ใช้ตัดสินว่ายังได้ผลไหม">ช่วงทดสอบ (หลัง ${esc(R.split.slice(0, 4))})</th><th class="pb-2 pr-3">10 ปีล่าสุด</th><th class="pb-2 pr-3">ผล</th><th class="pb-2" title="สัญญาณเปิดอยู่ ณ วันล่าสุดหรือไม่">วันนี้</th></tr></thead>
            <tbody>${rows}</tbody></table></div>
        <p class="text-[11px] text-slate-500 mt-4">${esc(R.method_note || '')}</p>`;
    $('#research-toggle').onclick = () => { researchShowAll = !researchShowAll; renderResearch(); };
}

// v4.33: long-term savings simulator. Resamples SPY's real monthly total returns (data/spy_monthly.json) in
// 12-month blocks; everything runs in the browser and nothing typed here is stored or sent anywhere.
let spyMonthly;  // undefined = not loaded yet, null = unavailable
function mulberry32(a) {
    return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
}
// One path: start with `init`, add `monthly` at each month end (raised by `raise` % once a year;
// from year `stepYear` on, the monthly amount becomes `stepAmt` before that year's raise).
function savePath(rets, init, monthly, raise, stepYear = 0, stepAmt = 0) {
    let v = init, put = init, peak = init, mdd = 0, m = monthly;
    const yv = [], yp = [];  // value and money put in at each year end
    rets.forEach((r, i) => {
        if (stepYear > 0 && i === stepYear * 12) m = stepAmt;
        if (i && i % 12 === 0) m *= 1 + raise / 100;
        v = v * (1 + r / 100) + m; put += m;
        if (v > peak) peak = v; else mdd = Math.max(mdd, 1 - v / peak);
        if ((i + 1) % 12 === 0) { yv.push(v); yp.push(put); }
    });
    return { v, put, mdd, yv, yp };
}
// v4.47: year-by-year band (10th to 90th percentile), middle line and money put in.
function fanChart(Y, fmt) {
    if (!Y || Y.length < 2) return '';
    const W = 600, H = 200, pl = 4, pr = 4, pt = 6, pb = 6, hi = Math.max(...Y.map(r => r.p90)) || 1;
    const x = k => pl + k / (Y.length - 1) * (W - pl - pr), y = v => pt + (1 - v / hi) * (H - pt - pb);
    const pts = key => Y.map((r, k) => `${x(k).toFixed(1)},${y(r[key]).toFixed(1)}`);
    const band = [...pts('p90'), ...pts('p10').reverse()].join(' ');
    const mid = Math.floor((Y.length - 1) / 2);
    return `<div class="flex flex-wrap gap-x-4 gap-y-1 text-[11px] text-slate-300 mt-4 mb-2">
            <span class="flex items-center gap-1"><span class="inline-block w-3 h-2" style="background:#10b98133"></span>กรณีแย่ถึงดี (10–90%)</span>
            <span class="flex items-center gap-1"><span class="inline-block w-3 h-0.5" style="background:#10b981"></span>กรณีกลาง</span>
            <span class="flex items-center gap-1"><span class="inline-block w-3 h-0.5" style="background:#94a3b8"></span>เงินที่ใส่</span></div>
        <svg viewBox="0 0 ${W} ${H}" class="w-full h-auto bg-slate-950/60 rounded border border-slate-800" preserveAspectRatio="none" role="img" aria-label="มูลค่าพอร์ตรายปี">
            <polygon points="${band}" fill="#10b98133"/>
            <polyline fill="none" stroke="#94a3b8" stroke-width="1.5" stroke-dasharray="4 3" points="${pts('put').join(' ')}"/>
            <polyline fill="none" stroke="#10b981" stroke-width="2" points="${pts('p50').join(' ')}"/>
        </svg>
        <div class="flex justify-between text-[10px] text-slate-500 font-mono mt-1"><span>ปีที่ 1: ${fmt(Y[0].p50)}</span><span>ปีที่ ${mid + 1}: ${fmt(Y[mid].p50)}</span><span>ปีที่ ${Y.length}: ${fmt(Y[Y.length - 1].p50)}</span></div>`;
}

// v4.46: an annual fund fee taken out every month.
function withFee(R, feePct) { const k = 1 - feePct / 100 / 12; return feePct > 0 ? R.map(r => ((1 + r / 100) * k - 1) * 100) : R; }
function savingsSim(R, init, monthly, years, raise, paths = 2000, stepYear = 0, stepAmt = 0, goal = 0) {
    const n = years * 12, rnd = mulberry32(20261219), out = [];
    for (let p = 0; p < paths; p++) {
        const seq = [];
        while (seq.length < n) { const s = Math.floor(rnd() * (R.length - 11)); for (let k = 0; k < 12 && seq.length < n; k++) seq.push(R[s + k]); }
        out.push(savePath(seq, init, monthly, raise, stepYear, stepAmt));
    }
    const q = (arr, x) => { const s = arr.slice().sort((a, b) => a - b); return s[Math.min(s.length - 1, Math.floor(x * s.length))]; };
    const vs = out.map(o => o.v), dd = out.map(o => o.mdd);
    const hist = [];  // every real historical window of this length
    for (let s = 0; s + n <= R.length; s += 1) hist.push(savePath(R.slice(s, s + n), init, monthly, raise, stepYear, stepAmt).v);
    const dep = savePath(Array(n).fill(1.5 / 12), init, monthly, raise, stepYear, stepAmt);  // a 1.5%/yr savings account
    const years_ = out[0].yv.map((_, k) => { const c = out.map(o => o.yv[k]); return { p10: q(c, 0.1), p50: q(c, 0.5), p90: q(c, 0.9), put: out[0].yp[k] }; });
    return { p10: q(vs, 0.1), p50: q(vs, 0.5), p90: q(vs, 0.9), put: out[0].put, byYear: years_, ddMed: q(dd, 0.5), ddBad: q(dd, 0.9),
             histMin: hist.length ? Math.min(...hist) : null, histN: hist.length, deposit: dep.v,
             pGoal: goal > 0 ? vs.filter(v => v >= goal).length / vs.length : null };
}
function renderSavings() {
    const o = $('#savings-sim');
    if (!o) return;
    if (spyMonthly === undefined) {
        o.innerHTML = '<p class="text-sm text-slate-500">กำลังโหลดข้อมูล SPY ย้อนหลัง…</p>';
        spyMonthly = null;
        fetchJsonSafe('data/spy_monthly.json', false).then(d => { spyMonthly = d && Array.isArray(d.monthly_ret_pct) ? d : null; o.dataset.ready = ''; renderSavings(); });
        return;
    }
    if (!spyMonthly) { if (o.dataset.ready !== undefined) o.classList.add('hidden'); return; }
    const D = spyMonthly;
    const fx = Array.isArray(D.usdthb_ret_pct) ? D.usdthb_ret_pct : [];
    const hasFx = fx.filter(v => isNum(v)).length >= 120;
    const bond = Array.isArray(D.ief_ret_pct) ? D.ief_ret_pct : [];
    const hasBond = bond.filter(v => isNum(v)).length >= 120;
    if (!o.querySelector('#sv-init')) {
        const inp = (id, label, val, step, unit) => `<label class="flex flex-col gap-1 text-xs text-slate-400">${label}
            <span class="flex items-center gap-1"><input id="${id}" type="number" inputmode="decimal" min="0" step="${step}" value="${val}" class="w-full bg-slate-950 border border-slate-700 rounded px-2 py-1.5 text-slate-100 font-mono text-sm">${unit ? `<span class="text-slate-500">${unit}</span>` : ''}</span></label>`;
        o.innerHTML = `<div class="section-h"><i class="ph-fill ph-calculator text-emerald-400"></i> จำลองออมระยะยาวด้วยผลตอบแทนจริงของ SPY</div>
            <p class="text-xs text-slate-400 mb-3">สุ่มผลตอบแทนรายเดือนจริงของ SPY (รวมปันผล) ทีละ 12 เดือนต่อกัน 2,000 รอบ ใส่ตัวเลขของคุณได้ ระบบคำนวณในเครื่องคุณ ไม่บันทึกและไม่ส่งไปไหน</p>
            ${hasFx ? `<div class="flex flex-wrap items-center gap-2 mb-3 text-xs"><span class="text-slate-400">คิดเป็น:</span>
                <button type="button" class="jump" data-cur="thb">เงินบาท (รวมผลค่าเงิน)</button><button type="button" class="jump" data-cur="usd">ไม่คิดค่าเงิน (ผล SPY ล้วน ตั้งแต่ 1993)</button></div>` : ''}
            ${hasBond ? `<div class="flex flex-wrap items-center gap-2 mb-3 text-xs"><span class="text-slate-400">หุ้น:พันธบัตร</span>
                ${[100, 80, 60].map(w => `<button type="button" class="jump" data-mix="${w}">${w}:${100 - w}</button>`).join('')}
                <span class="text-slate-500">(พันธบัตร = IEF ปรับสัดส่วนกลับทุกเดือน)</span></div>` : ''}
            <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mb-4">${inp('sv-init', 'เงินก้อนแรก', 10000, 1000, '฿')}${inp('sv-month', 'ออมต่อเดือน', 2000, 500, '฿')}${inp('sv-years', 'จำนวนปี', 20, 1, 'ปี')}${inp('sv-raise', 'เพิ่มเงินออมปีละ', 0, 1, '%')}</div>
            <details class="mb-4"><summary class="text-xs text-slate-400 cursor-pointer">ตัวเลือกเพิ่ม: เปลี่ยนยอดออมกลางทาง ตั้งเป้าหมาย และค่าธรรมเนียม</summary>
                <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-3">${inp('sv-step-year', 'ตั้งแต่ปีที่ (0 = ไม่เปลี่ยน)', 0, 1, '')}${inp('sv-step-amt', 'ออมเดือนละใหม่', 0, 500, '฿')}${inp('sv-goal', 'เป้าหมาย (0 = ไม่ตั้ง)', 0, 100000, '฿')}${inp('sv-fee', 'ค่าธรรมเนียมกองทุน %/ปี', 0.1, 0.05, '%')}</div></details>
            <div id="sv-out"></div>`;
        let t;
        o.querySelectorAll('input').forEach(i => i.oninput = () => { clearTimeout(t); t = setTimeout(renderSavings, 250); });
        o.querySelectorAll('[data-cur]').forEach(b => b.onclick = () => { o.dataset.cur = b.dataset.cur; renderSavings(); });
        o.querySelectorAll('[data-mix]').forEach(b => b.onclick = () => { o.dataset.mix = b.dataset.mix; renderSavings(); });
    }
    const cur = hasFx ? (o.dataset.cur || 'thb') : 'usd';
    o.querySelectorAll('[data-cur]').forEach(b => b.classList.toggle('!border-emerald-500', b.dataset.cur === cur));
    // In baht: (1 + SPY return in USD) x (1 + change in USD/THB) - 1, only for months with a rate.
    const months = D.months || [];
    const mix = hasBond ? +(o.dataset.mix || 100) : 100, w = mix / 100;
    o.querySelectorAll('[data-mix]').forEach(b => b.classList.toggle('!border-emerald-500', +b.dataset.mix === mix));
    const idx = D.monthly_ret_pct.map((r, i) => i).filter(i => (cur === 'usd' || isNum(fx[i])) && (mix === 100 || isNum(bond[i])));
    const usd = i => mix === 100 ? D.monthly_ret_pct[i] : w * D.monthly_ret_pct[i] + (1 - w) * bond[i];
    const R0 = idx.map(i => cur === 'usd' ? usd(i) : ((1 + usd(i) / 100) * (1 + fx[i] / 100) - 1) * 100);
    const fee = Math.min(5, Math.max(0, parseFloat(($('#sv-fee') || {}).value) || 0)), R = withFee(R0, fee);
    const span = `${esc(months[idx[0]] || D.from)} ถึง ${esc(months[idx[idx.length - 1]] || D.to)}`;
    const val = (id, lo, hi) => Math.min(hi, Math.max(lo, parseFloat($('#' + id).value) || 0));
    const init = val('sv-init', 0, 1e9), monthly = val('sv-month', 0, 1e8), years = Math.round(val('sv-years', 1, 50)), raise = val('sv-raise', 0, 20);
    const stepYear = Math.round(val('sv-step-year', 0, 50)), stepAmt = val('sv-step-amt', 0, 1e8), goal = val('sv-goal', 0, 1e12);
    const s = savingsSim(R, init, monthly, years, raise, 2000, stepYear > 0 && stepYear < years ? stepYear : 0, stepAmt, goal);
    // v4.50: the same plan started 5 years later, ending on the same date (a step-up keeps its calendar year)
    const sy = stepYear > 0 && stepYear < years ? stepYear : 0;
    const sLate = years >= 10 ? savingsSim(R, init, sy > 0 && sy <= 5 ? stepAmt : monthly, years - 5, raise, 2000, sy > 5 ? sy - 5 : 0, stepAmt, 0) : null;
    const sHi = fee < 1.5 ? savingsSim(withFee(R0, 1.5), init, monthly, years, raise, 2000, stepYear > 0 && stepYear < years ? stepYear : 0, stepAmt, 0) : null;
    const cagr = (R.reduce((a, r) => a * (1 + r / 100), 1) ** (12 / R.length) - 1) * 100;
    const baht = v => v >= 1e6 ? '฿' + (v / 1e6).toFixed(v >= 1e8 ? 0 : v >= 1e7 ? 1 : 2) + ' ล้าน' : '฿' + Math.round(v).toLocaleString('en-US');
    const x = v => (v / s.put).toFixed(1) + ' เท่าของเงินที่ใส่';
    $('#sv-out').innerHTML = `<p class="text-xs text-slate-400 mb-3">ข้อมูล ${span} (${R.length} เดือน${mix < 100 ? `, หุ้น ${mix}% พันธบัตร ${100 - mix}%` : ""}) เฉลี่ย ${cagr.toFixed(1)}% ต่อปี${cur === 'thb' ? ' คิดเป็นเงินบาทแล้ว ช่วงนี้บาทแข็งค่าขึ้น ผลในรูปบาทจึงต่ำกว่าดอลลาร์' : ' ไม่รวมผลค่าเงิน'}</p>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3">
            ${kpiTile('เงินที่ใส่ไปทั้งหมด', baht(s.put), `${years} ปี`)}
            ${kpiTile('กรณีกลาง', baht(s.p50), x(s.p50), 'good', 'ครึ่งหนึ่งของ 2,000 รอบจบสูงกว่านี้')}
            ${kpiTile('กรณีแย่ (10%)', baht(s.p10), x(s.p10), s.p10 < s.put ? 'bad' : 'warn', '10% ของรอบจบต่ำกว่านี้')}
            ${kpiTile('กรณีดี (90%)', baht(s.p90), x(s.p90), 'good', '10% ของรอบจบสูงกว่านี้')}</div>
        ${fanChart(s.byYear, baht)}
        <ul class="mt-4 space-y-2">
            ${s.pGoal != null ? `<li class="brief-item"><i class="ph-fill ph-target ${s.pGoal >= 0.7 ? 'text-emerald-400' : s.pGoal >= 0.4 ? 'text-amber-400' : 'text-red-400'}"></i><div><span class="text-slate-200 font-semibold">โอกาสถึงเป้า ${baht(goal)}:</span> <span class="text-slate-400">${Math.round(s.pGoal * 100)}% ของ 2,000 รอบ ${s.pGoal < 0.5 ? 'ถ้าอยากให้โอกาสสูงขึ้น ต้องออมมากขึ้น นานขึ้น หรือลดเป้า' : ''}</span></div></li>` : ''}
            <li class="brief-item"><i class="ph-fill ph-warning text-amber-400"></i><div><span class="text-slate-200 font-semibold">ระหว่างทาง:</span> <span class="text-slate-400">ครึ่งหนึ่งของรอบ พอร์ตเคยลดลงจากจุดสูงสุดเกิน ${(s.ddMed * 100).toFixed(0)}% และ 1 ใน 10 รอบเคยลดเกิน ${(s.ddBad * 100).toFixed(0)}% ต้องถือผ่านช่วงนั้นให้ได้ ผลข้างบนถึงจะเกิด</span></div></li>
            ${s.histMin != null && s.histN >= 120 ? `<li class="brief-item"><i class="ph-fill ph-clock-counter-clockwise text-blue-400"></i><div><span class="text-slate-200 font-semibold">ช่วงจริงที่แย่ที่สุด:</span> <span class="text-slate-400">ถ้าเริ่มในเดือนที่โชคร้ายที่สุดจาก ${s.histN} จุดเริ่มจริงในอดีต จะจบที่ ${baht(s.histMin)} (${x(s.histMin)})</span></div></li>` : ''}
            <li class="brief-item"><i class="ph-fill ph-calculator text-sky-400"></i><div><span class="text-slate-200 font-semibold">เทียบเป็นเงินวันนี้:</span> <span class="text-slate-400">ถ้าเงินเฟ้อเฉลี่ย 2% ต่อปี กรณีกลาง ${baht(s.p50)} มีค่าเท่ากับราว ${baht(s.p50 / 1.02 ** years)} ในวันนี้ ตั้งเป้าระยะยาวควรคิดเผื่อส่วนนี้ด้วย</span></div></li>
            ${sLate ? `<li class="brief-item"><i class="ph-fill ph-hourglass-medium text-amber-400"></i><div><span class="text-slate-200 font-semibold">ถ้าเริ่มช้าไป 5 ปี:</span> <span class="text-slate-400">ออมแบบเดียวกันแต่เหลือ ${years - 5} ปี กรณีกลางได้ ${baht(sLate.p50)} น้อยกว่า ${baht(s.p50 - sLate.p50)} (${Math.round((1 - sLate.p50 / s.p50) * 100)}%) ทั้งที่ใส่เงินน้อยกว่าแค่ ${baht(s.put - sLate.put)}</span></div></li>` : ''}
            ${sHi ? `<li class="brief-item"><i class="ph-fill ph-scales text-amber-400"></i><div><span class="text-slate-200 font-semibold">ค่าธรรมเนียม:</span> <span class="text-slate-400">คิดที่ ${fee.toFixed(2)}%/ปี ถ้าเป็นกองทุนที่เก็บ 1.5%/ปี กรณีกลางจะเหลือ ${baht(sHi.p50)} หายไป ${baht(s.p50 - sHi.p50)} (${Math.round((1 - sHi.p50 / s.p50) * 100)}%)</span></div></li>` : ''}
            <li class="brief-item"><i class="ph-fill ph-wallet text-slate-400"></i><div><span class="text-slate-200 font-semibold">เทียบเงินฝาก 1.5%/ปี:</span> <span class="text-slate-400">${baht(s.deposit)}</span></div></li>
        </ul>
        <p class="text-[11px] text-slate-500 mt-3">เป็นตัวเลขในอดีตของ SPY${cur === 'thb' ? ' แปลงเป็นบาทด้วยอัตราแลกเปลี่ยนสิ้นเดือน' : ' สกุลดอลลาร์ ไม่รวมผลค่าเงินบาท'} ไม่รวมภาษี ค่าธรรมเนียมนายหน้า และส่วนต่างค่าแลกเงิน อนาคตอาจแย่หรือดีกว่านี้ ใช้เพื่อเข้าใจความเสี่ยง ไม่ใช่คำแนะนำการลงทุน</p>`;
}

// v4.62: core/satellite split of new money. Steer each month's savings to the side below target instead of
// selling: no sale fees, and the mix drifts back on its own. Pure: amounts in, plan out.
function rebalanceNew(core, sat, targetPct, add) {
    core = Math.max(0, +core || 0); sat = Math.max(0, +sat || 0); add = Math.max(0, +add || 0);
    const w = Math.min(100, Math.max(0, +targetPct || 0)) / 100, tot = core + sat, after = tot + add;
    if (!after) return null;
    const toSat = Math.min(add, Math.max(0, w * after - sat)), toCore = add - toSat;
    // new money needed (all to one side) before the mix is back on target, then in months at this amount
    const need = sat > w * tot ? (w > 0 ? sat / w - tot : Infinity) : (w < 1 ? (w * tot - sat) / (1 - w) : Infinity);
    return { nowPct: tot ? sat / tot * 100 : null, afterPct: (sat + toSat) / after * 100, toCore, toSat,
        need, months: add > 0 && isFinite(need) ? Math.ceil(need / add - 1e-9) : null, moveNow: Math.abs(sat - w * tot), targetPct: w * 100 };
}
function renderRebal() {
    const o = $('#rebal-calc');
    if (!o) return;
    if (!o.querySelector('#rb-core')) {
        const inp = (id, label, val, step, unit) => `<label class="flex flex-col gap-1 text-xs text-slate-400">${label}
            <span class="flex items-center gap-1"><input id="${id}" type="number" inputmode="decimal" min="0" step="${step}" value="${val}" class="w-full bg-slate-950 border border-slate-700 rounded px-2 py-1.5 text-slate-100 font-mono text-sm">${unit ? `<span class="text-slate-500">${unit}</span>` : ''}</span></label>`;
        o.innerHTML = `<div class="section-h"><i class="ph-fill ph-scales text-sky-400"></i> แบ่งเงินออมใหม่ให้พอร์ตกลับมาตามสัดส่วน</div>
            <p class="text-xs text-slate-400 mb-3">พอร์ตแบบแกนหลัก + ส่วนเสริม: แกนหลักคือกองทุนดัชนีอย่าง SPY ส่วนเสริมคือหุ้นรายตัวหรือธีมที่เลือกเอง เมื่อส่วนเสริมขึ้นหรือลงแรง สัดส่วนจะเพี้ยนจากที่ตั้งใจ
                วิธีที่ไม่ต้องขายคือส่งเงินออมใหม่เข้าฝั่งที่ต่ำกว่าเป้า เครื่องคิดนี้บอกว่าเดือนนี้ควรแบ่งอย่างไร (ตัวเลขอยู่ในเบราว์เซอร์นี้เท่านั้น ไม่ถูกบันทึกหรือส่งไปไหน)</p>
            <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mb-4">${inp('rb-core', 'มูลค่าแกนหลักตอนนี้', 80000, 1000, '฿')}${inp('rb-sat', 'มูลค่าส่วนเสริมตอนนี้', 30000, 1000, '฿')}${inp('rb-target', 'เป้าส่วนเสริม', 20, 5, '%')}${inp('rb-add', 'เงินออมใหม่เดือนนี้', 2000, 500, '฿')}</div>
            <div id="rb-out"></div>`;
        let t;
        o.querySelectorAll('input').forEach(i => i.oninput = () => { clearTimeout(t); t = setTimeout(renderRebal, 250); });
    }
    const v = id => parseFloat(($('#' + id) || {}).value);
    const r = rebalanceNew(v('rb-core'), v('rb-sat'), v('rb-target'), v('rb-add'));
    const out = $('#rb-out');
    if (!r) { out.innerHTML = '<p class="text-sm text-slate-500">ใส่มูลค่าพอร์ตหรือเงินออมก่อน</p>'; return; }
    const baht = x => '฿' + Math.round(x).toLocaleString('en-US');
    const off = isNum(r.nowPct) ? r.nowPct - r.targetPct : 0;
    const tone = Math.abs(off) <= 5 ? 'good' : Math.abs(off) <= 10 ? 'warn' : 'bad';
    const reach = r.months === 0 || r.need < 1 ? 'ตรงเป้าอยู่แล้ว' : r.months ? `อีกราว ${r.months} เดือน` : r.toCore + r.toSat > 0 ? 'ปรับด้วยเงินใหม่อย่างเดียวไม่ได้' : 'ใส่เงินออมใหม่ก่อน';
    out.innerHTML = `<div class="grid grid-cols-2 lg:grid-cols-4 gap-3">
            ${kpiTile('ส่วนเสริมตอนนี้', isNum(r.nowPct) ? `${r.nowPct.toFixed(1)}%` : '—', `เป้า ${r.targetPct.toFixed(0)}% · ${off >= 0 ? 'เกิน' : 'ขาด'} ${Math.abs(off).toFixed(1)} จุด`, tone)}
            ${kpiTile('เดือนนี้ใส่แกนหลัก', baht(r.toCore), `ส่วนเสริม ${baht(r.toSat)}`, 'neutral')}
            ${kpiTile('หลังใส่เงิน ส่วนเสริมเหลือ', `${r.afterPct.toFixed(1)}%`, 'ของพอร์ตทั้งหมด', Math.abs(r.afterPct - r.targetPct) <= 5 ? 'good' : 'warn')}
            ${kpiTile('กลับถึงเป้าด้วยเงินใหม่', reach, r.months ? `ถ้าออมเดือนละ ${baht(v('rb-add'))} และราคาไม่เปลี่ยน` : '', r.months && r.months > 24 ? 'warn' : 'neutral')}
        </div>
        <ul class="mt-4 space-y-2">
            <li class="brief-item"><i class="ph-fill ph-info text-sky-400"></i><div><span class="text-slate-200 font-semibold">ถ้าจะปรับทันทีด้วยการขาย:</span> <span class="text-slate-400">ต้องโยก ${baht(r.moveNow)} จาก${off >= 0 ? 'ส่วนเสริมไปแกนหลัก' : 'แกนหลักไปส่วนเสริม'} มีค่าธรรมเนียมซื้อขาย และอาจมีภาษีเมื่อนำกำไรจากต่างประเทศกลับเข้าไทย</span></div></li>
            <li class="brief-item"><i class="ph-fill ph-info text-amber-400"></i><div><span class="text-slate-200 font-semibold">กติกาที่หลายคนใช้:</span> <span class="text-slate-400">ใช้เงินใหม่ปรับทุกเดือน และขายปรับเฉพาะตอนสัดส่วนห่างเป้าเกินที่ตั้งไว้ล่วงหน้า (เช่น 5–10 จุด) จะได้ไม่ซื้อขายตามอารมณ์ ไม่ใช่คำแนะนำการลงทุน</span></div></li>
        </ul>`;
}
