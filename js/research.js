// ProTrade dashboard: Research tab: data/research.json (long-history pattern tests).
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

// v4.8: data/research.json from scripts/long_research.py (monthly). Index/factor level, not per stock.
let researchShowAll = false;
function renderResearch() {
    const o = $('#research-output');
    const R = appData.research;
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
        if (!st) return '<span class="text-slate-600">—</span>';
        const ci = Array.isArray(st.ci95) && st.ci95[0] != null ? `<div class="text-[10px] text-slate-500">${pct(st.ci95[0])} ถึง ${pct(st.ci95[1])}</div>` : '';
        const clear = Array.isArray(st.ci95) && (st.ci95[0] > 0 || st.ci95[1] < 0);
        return `<div class="${clear ? (st.diff > 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-300'}">${pct(st.diff, 3)}</div>${ci}`;
    };
    const order = { survived: 0, weakened: 1, failed: 2, untested: 3, none: 4 };
    const tests = [...R.tests].sort((a, b) => (order[a.verdict] - order[b.verdict]) || ((b.holdout_only ? 1 : 0) - (a.holdout_only ? 1 : 0)));
    const shown = researchShowAll ? tests : tests.filter(t => t.verdict !== 'none' || t.holdout_only);
    const today = t => t.today_on === true ? '<span class="text-blue-300">เปิด</span>' : t.today_on === false ? '<span class="text-slate-500">ปิด</span>'
        : Array.isArray(t.today_top) && t.today_top.length ? `<span class="text-blue-300">${t.today_top.map(esc).join(', ')}</span>` : '<span class="text-slate-600">—</span>';
    const decades = t => Object.entries(t.by_decade || {}).map(([d, v]) =>
        `<span class="inline-block mr-1 ${v > 0 ? 'text-emerald-500/80' : 'text-red-400/80'}">${esc(d)} ${pct(v, 2)}</span>`).join('');
    const rows = shown.map(t => `<tr class="border-t border-slate-800/70 align-top">
        <td class="py-2 pr-3"><div class="font-bold text-slate-200">${esc(t.name)}</div><div class="text-[11px] text-slate-500 max-w-[280px] whitespace-normal">${esc(t.desc)}</div>
            <div class="text-[10px] text-slate-600 font-mono mt-1 whitespace-normal max-w-[320px]">${decades(t)}</div></td>
        <td class="py-2 pr-3 text-slate-400">${t.horizon_days} วัน</td>
        <td class="py-2 pr-3 font-mono">${cell(t.discovery)}</td>
        <td class="py-2 pr-3 font-mono">${cell(t.holdout)}</td>
        <td class="py-2 pr-3 font-mono">${cell(t.last10y)}</td>
        <td class="py-2 pr-3">${badge(t.verdict)}${t.holdout_only ? '<div class="text-[10px] text-sky-300 mt-1">เพิ่งเห็นหลังปี ' + R.split.slice(0, 4) + ' · ยังนับไม่ได้</div>' : ''}</td>
        <td class="py-2 text-xs">${today(t)}</td></tr>`).join('');
    const c = R.verdict_counts || {};
    const spans = R.data_spans || {};
    const spanTxt = [['S&P 500', spans.spx], ['Factors', spans.factors], ['Sector ETFs', spans.sectors]]
        .filter(([, s]) => s).map(([n, s]) => `${n} ${esc(s[0].slice(0, 4))}–${esc(s[1].slice(0, 4))}`).join(' · ');
    o.innerHTML = `<div class="flex flex-wrap items-baseline justify-between gap-2 mb-2">
            <h3 class="text-sm font-bold text-slate-300 uppercase tracking-wider"><i class="ph ph-hourglass-medium mr-2 text-amber-400"></i>วิจัยข้อมูลระยะยาว</h3>
            <span class="text-[11px] text-slate-500 font-mono">${spanTxt} · ข้อมูลถึง ${esc(R.asof)}</span></div>
        <p class="text-xs text-slate-400 mb-4">ทดสอบ pattern ที่รู้จักกัน ${R.tests_count} แบบ ที่กำหนดไว้ล่วงหน้า · ใช้ข้อมูลถึง ${esc(R.split.slice(0, 4))} หา pattern แล้วทดสอบกับข้อมูลหลังจากนั้น
            · ตัวเลข = ผลตอบแทนเฉลี่ยต่อช่วงถือ (วันที่สัญญาณเปิด − วันที่ปิด หรือส่วนต่าง long−short) พร้อมช่วง 95%</p>
        <div class="grid grid-cols-2 sm:grid-cols-4 gap-3 mb-4">
            ${['survived', 'weakened', 'failed', 'none'].map(v => `<div class="bg-slate-900/60 border border-slate-800 rounded p-3" title="${esc(V[v][2])}">
                <div class="text-[10px] text-slate-500 uppercase">${V[v][0]}</div><div class="text-2xl font-mono font-bold text-slate-200">${c[v] || 0}</div>
                <div class="text-[10px] text-slate-500">${esc(V[v][2])}</div></div>`).join('')}
        </div>
        <div class="bg-amber-950/20 border border-amber-500/20 rounded p-3 text-xs text-amber-200/90 mb-4">
            สรุป: จาก ${R.tests_count} แบบ มี ${c.survived || 0} แบบที่ผ่านการทดสอบหลังปี ${esc(R.split.slice(0, 4))}
            ${(R.tests.find(t => t.id === 'prem_mkt') || {}).verdict === 'survived' ? '— และที่ผ่านคือ "ตลาดหุ้นขึ้นในระยะยาว" ซึ่งก็คือเหตุผลที่การทายขึ้นทุกตัวชนะยาก' : ''}
            · pattern ที่ดังในอดีตหลายตัวอ่อนลงหรือหายไปหลังมีคนรู้ · ผลนี้เป็นระดับดัชนี ไม่ใช่สัญญาณรายหุ้น</div>
        <div class="flex items-center justify-between mb-2">
            <span class="text-xs text-slate-500">${researchShowAll ? 'แสดงทั้งหมด' : 'แสดงเฉพาะที่เคยเด่นหรือเพิ่งปรากฏ'} (${shown.length}/${tests.length})</span>
            <button id="research-toggle" class="text-xs px-2 py-1 rounded border border-slate-700 text-slate-300 hover:bg-slate-800">${researchShowAll ? 'ซ่อนที่ไม่พบ' : 'แสดงทั้งหมด'}</button>
        </div>
        <div class="overflow-x-auto"><table class="w-full text-sm whitespace-nowrap">
            <thead><tr class="text-[11px] text-slate-500 uppercase text-left">
                <th class="pb-2 pr-3">Pattern</th><th class="pb-2 pr-3">ถือ</th><th class="pb-2 pr-3">ช่วงหา (ถึง ${esc(R.split.slice(0, 4))})</th>
                <th class="pb-2 pr-3">ช่วงทดสอบ</th><th class="pb-2 pr-3">10 ปีล่าสุด</th><th class="pb-2 pr-3">ผล</th><th class="pb-2">วันนี้</th></tr></thead>
            <tbody>${rows}</tbody></table></div>
        <p class="text-[11px] text-slate-500 mt-4">${esc(R.method_note || '')}</p>`;
    $('#research-toggle').onclick = () => { researchShowAll = !researchShowAll; renderResearch(); };
}
