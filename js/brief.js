// v4.22: plain-language summaries at the top of Overview and Track Record, so a visitor gets the point in
// ten seconds before the detailed tables. Built only from data already loaded; it adds no new numbers.

const TH_MONTHS = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const thaiDate = iso => {
    const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || '');
    return m ? `${+m[3]} ${TH_MONTHS[+m[2] - 1]} ${m[1]}` : '—';
};
const TONE = { good: 'text-emerald-400', bad: 'text-red-400', warn: 'text-amber-400', neutral: 'text-white' };

function kpiTile(label, value, sub, tone = 'neutral', hint = '') {
    return `<div class="kpi"${hint ? ` title="${esc(hint)}"` : ''}><div class="kpi-label">${label}</div>
        <div class="kpi-value ${TONE[tone] || TONE.neutral}">${value}</div>${sub ? `<div class="kpi-sub">${sub}</div>` : ''}</div>`;
}

// One verdict sentence for "is the AI better than guessing up on everything", from the clustered interval.
function edgeVerdict(ed) {
    if (!ed || !ed.ci) return ['ข้อมูลยังน้อยเกินจะตัดสินว่าเป็นฝีมือหรือดวง', 'warn'];
    if (ed.verdict === 'positive') return ['AI ทำได้ดีกว่า "ทายขึ้นทุกตัว" อย่างมีนัย', 'good'];
    if (ed.verdict === 'negative') return ['AI ทำได้แย่กว่า "ทายขึ้นทุกตัว" อย่างมีนัย', 'bad'];
    return ['ยังแยกฝีมือออกจากดวงไม่ได้ (ช่วงความเชื่อมั่นคร่อม 0)', 'warn'];
}

function forwardLeader() {
    const fw = appData.forward;
    if (!fw || !fw.summary) return null;
    const s = fw.summary, days = (s.SPY && s.SPY.days) || 0;
    const best = Object.entries(s).filter(([k, v]) => k !== 'SPY' && isNum(v.vs_spy_pct))
        .sort((a, b) => b[1].vs_spy_pct - a[1].vs_spy_pct)[0];
    return { days, plans: Object.keys(s).length, key: best ? best[0] : null, vs: best ? best[1].vs_spy_pct : null,
             desc: best ? ((fw.plans || {})[best[0]] || {}).desc : '' };
}

function aiBook() {
    const ai = appData.portfolio && appData.portfolio.live && appData.portfolio.live.ai;
    return ai && isNum(ai.total_return_pct) ? ai : null;
}

function dailyBrief() {
    const meta = appData.analysis && appData.analysis.meta;
    if (!meta) return '';
    const rows = overviewRows().filter(r => r.ai);
    const cnt = k => rows.filter(r => r.ai === k).length;
    const bull = cnt('bull'), bear = cnt('bear'), neu = cnt('neutral'), tot = rows.length;
    const spy = overviewRows().find(r => r.ticker === 'SPY') || {};
    const all = overviewRows(), withRet = all.filter(r => isNum(r.ret_1d)), up = withRet.filter(r => r.ret_1d > 0).length;
    const tr = trackRecord(), d = tr.dir;

    let mood, tone;
    if (!tot) { mood = 'ยังไม่มีผลวิเคราะห์รอบล่าสุด'; tone = 'neutral'; }
    else if (bull > bear && bull * 3 >= tot) { mood = `AI มองบวก ${bull} จาก ${tot} ตัว`; tone = 'good'; }
    else if (bear > bull && bear * 3 >= tot) { mood = `AI ระวังขาลง ${bear} จาก ${tot} ตัว`; tone = 'bad'; }
    else { mood = `AI ยังไม่มีมุมมองชัด: เป็นกลาง ${neu} จาก ${tot} ตัว`; tone = 'warn'; }
    const why = spy.regime === 'down'
        ? 'SPY อยู่ในเทรนด์ขาลง สถิติ 15 ปีชี้ว่าการเดาทิศในช่วงแบบนี้ไม่คุ้ม ระบบจึงเลือกยืนดูมากกว่าเดา'
        : spy.regime === 'up' ? 'SPY อยู่ในเทรนด์ขาขึ้น ซึ่งระยะยาวเป็นช่วงที่ทายขึ้นได้ผลดีกว่า'
        : 'ตลาดยังไม่มีทิศทางชัดเจน';

    const book = aiBook();
    const tiles = [
        kpiTile('SPY วันล่าสุด', sgn(spy.ret_1d), `20 วัน ${sgn(spy.ret_20d)} · เทรนด์${(REGIME[spy.regime] || REGIME.unknown)[0]}`,
            isNum(spy.ret_1d) ? (spy.ret_1d >= 0 ? 'good' : 'bad') : 'neutral'),
        kpiTile('หุ้นที่ปิดบวก', withRet.length ? `${up}/${withRet.length}` : '—', 'ในรายการที่ติดตาม',
            withRet.length ? (up * 2 >= withRet.length ? 'good' : 'bad') : 'neutral'),
        kpiTile('AI ทายทิศถูก', pctTxt(d.ai), d.n ? `ทายขึ้นทุกตัว ${pctTxt(d.bull)} · ${d.n} ครั้ง` : 'ยังไม่มีผลครบกำหนด',
            isNum(d.ai) && isNum(d.bull) ? (d.ai >= d.bull ? 'good' : 'bad') : 'neutral',
            'นับเฉพาะ call ที่ทาย bull/bear และครบกำหนดแล้ว เทียบกับการทายว่าขึ้นทุกตัว'),
        kpiTile('พอร์ตจำลอง AI', book ? sgn(book.total_return_pct) : '—', book ? `SPY ช่วงเดียวกัน ${sgn(book.benchmark_return_pct)}` : 'รอข้อมูล',
            book ? (book.total_return_pct >= book.benchmark_return_pct ? 'good' : 'bad') : 'neutral',
            book ? `ตั้งแต่ ${book.from} ถึง ${book.to} หักค่าธรรมเนียมแล้ว` : '')
    ].join('');

    const earnSoon = all.filter(r => isNum(r.earn) && r.earn <= 10).sort((a, b) => a.earn - b.earn);
    const [vTxt, vTone] = edgeVerdict(tr.unc.edge);
    const fl = forwardLeader();
    const flTxt = !fl ? 'เริ่มบันทึกหลังบอทรันรอบถัดไป'
        : fl.days < 20 ? `เพิ่งเริ่ม ${fl.days} วันทำการ (${fl.plans} แผน) ผลช่วงสั้นยังเป็นดวง ต้องรอหลายเดือน`
        : fl.key ? `นำอยู่: ${esc(fl.desc || fl.key)} (${sgn(fl.vs)} เทียบ SPY, ${fl.days} วัน)` : '—';
    const li = (icon, cls, title, body) => `<li class="brief-item"><i class="ph-fill ${icon} ${cls}"></i><div><span class="text-slate-200 font-semibold">${title}</span> <span class="text-slate-400">${body}</span></div></li>`;
    const bullets = [
        li('ph-calendar-star', 'text-amber-400', 'งบใน 10 วัน:', earnSoon.length ? earnSoon.map(r => `${esc(r.ticker)} (อีก ${r.earn} วัน)`).join(' · ') + ' ช่วงงบราคาแกว่งแรง ระบบลดความมั่นใจให้อัตโนมัติ' : 'ไม่มีหุ้นในรายการที่ประกาศงบเร็วๆ นี้'),
        li('ph-target', TONE[vTone], 'ผลงาน AI:', vTxt),
        li('ph-chart-bar', 'text-blue-400', 'ทดสอบกับอนาคตจริง:', flTxt)
    ].join('');

    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">สรุปวันนี้ · ข้อมูลปิดตลาด ${thaiDate(meta.asof)}</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${TONE[tone]}">${mood}</h2>
        <p class="text-sm text-slate-300 mt-1 max-w-3xl">${why}</p>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        <ul class="mt-4 space-y-2">${bullets}</ul>
    </div>`;
}

const SCORE_JUMPS = [['score-output', 'ผลงาน AI'], ['forward-output', 'ทดสอบอนาคตจริง'], ['portfolio-output', 'พอร์ตจำลอง'],
    ['recent-output', 'ผลล่าสุด'], ['ticker-output', 'แม่นรายตัว'], ['risk-output', 'ความเสี่ยง']];

function scoreBrief() {
    const tr = trackRecord(), d = tr.dir, ex = tr.unc.exc;
    const [vTxt, vTone] = edgeVerdict(tr.unc.edge);
    const book = aiBook(), fl = forwardLeader();
    const tiles = [
        kpiTile('AI ทายทิศถูก', pctTxt(d.ai), d.aiCi ? `95%: ${pctTxt(d.aiCi[0])}–${pctTxt(d.aiCi[1])} · ${d.n} ครั้ง` : 'ยังไม่มีผล',
            isNum(d.ai) && isNum(d.bull) ? (d.ai >= d.bull ? 'good' : 'bad') : 'neutral'),
        kpiTile('ถ้าทายขึ้นทุกตัว', pctTxt(d.bull), 'ตัวเทียบพื้นฐาน', 'neutral', 'ถ้า AI ไม่ชนะตัวเลขนี้ แปลว่ายังไม่ได้เพิ่มคุณค่า'),
        kpiTile('AI เกิน SPY ต่อ call', ex ? sgn(ex.mean) : '—', ex && ex.ci ? `95%: ${sgn(ex.ci[0])} ถึง ${sgn(ex.ci[1])}` : 'ข้อมูลยังไม่พอ',
            ex && ex.verdict === 'positive' ? 'good' : ex && ex.verdict === 'negative' ? 'bad' : 'warn'),
        kpiTile('พอร์ตจำลอง AI', book ? sgn(book.total_return_pct) : '—', book ? `SPY ${sgn(book.benchmark_return_pct)} · ตั้งแต่ ${thaiDate(book.from)}` : 'รอข้อมูล',
            book ? (book.total_return_pct >= book.benchmark_return_pct ? 'good' : 'bad') : 'neutral')
    ].join('');
    const jumps = SCORE_JUMPS.map(([id, l]) => `<button type="button" class="jump" data-jump="${id}">${l}</button>`).join('');
    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">สรุปผลงาน</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${TONE[vTone]}">${vTxt}</h2>
        <p class="text-sm text-slate-300 mt-1 max-w-3xl">${fl && fl.days < 20 ? `แผนทดสอบกับอนาคตจริงเพิ่งเริ่ม ${fl.days} วันทำการ ` : ''}ตัวเลขช่วงสั้นแกว่งตามดวงได้มาก ดูช่วงความเชื่อมั่น 95% ก่อนสรุปเสมอ</p>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        <div class="flex flex-wrap gap-2 mt-4"><span class="text-xs text-slate-400 self-center mr-1">ไปที่:</span>${jumps}</div>
    </div>`;
}

function bindJumps(root) {
    root.querySelectorAll('[data-jump]').forEach(b => b.onclick = () => {
        const t = document.getElementById(b.dataset.jump);
        if (t) t.scrollIntoView({ behavior: 'smooth', block: 'start' });
    });
}

// v4.23: the per-stock page gets the same treatment: verdict first, four numbers, then the details.
const HORIZON_TH = { '1d': '1 วันทำการ', '3d': '3 วันทำการ', '5d': '5 วันทำการ' };

function insightHeadline(data) {
    const h = HORIZON_TH[data.horizon] || 'ช่วงสั้น';
    if (data.bias === 'bull') return [`AI มองขึ้นใน ${h}ข้างหน้า`, 'good'];
    if (data.bias === 'bear') return [`AI ระวังขาลงใน ${h}ข้างหน้า`, 'bad'];
    return ['AI ยังไม่ฟันธงทิศ: ยืนดู', 'warn'];
}

function insightBrief(data, f, tt) {
    const meta = (appData.analysis && appData.analysis.meta) || {};
    const sec = ((appData.watchlist && appData.watchlist.sectors) || {})[cur];
    const [head, tone] = insightHeadline(data);
    const first = (data.reasons || [])[0];
    const capped = isNum(data.confidence_raw) && data.confidence_raw !== data.confidence;
    const sb = data.state_base, q = data.quant, ev = data.events || {};
    const [rg, rgc] = REGIME[f.trend_regime] || REGIME.unknown;
    let sbVal = '—', sbTone = 'neutral';
    let sbSub = isNum(f.dist_sma200_atr) ? 'จะแสดงหลังระบบรันรอบถัดไป' : 'ต้องมีราคาย้อนหลัง 200 วัน';
    if (sb && Array.isArray(sb.p_up_3d)) {
        const lo = Math.round(Math.min(...sb.p_up_3d) * 100), hi = Math.round(Math.max(...sb.p_up_3d) * 100);
        const [t, z] = String(sb.state || '').split('/');
        sbVal = lo === hi ? `${lo}%` : `${lo}–${hi}%`;
        sbSub = `ขึ้นใน 3 วัน · ${STATE_TH[t] || t}, ${STATE_TH[z] || z}${sb.thin ? ' · ตัวอย่างน้อย' : ''}`;
        sbTone = sb.thin ? 'neutral' : lo >= 55 ? 'good' : hi < 50 ? 'bad' : 'neutral';
    }
    const tiles = [
        kpiTile('ราคาปิด', num(data.close), `วันนี้ ${sgn(data.pct_change)} · 20 วัน ${sgn(f.ret_20d)}`,
            isNum(data.pct_change) ? (data.pct_change >= 0 ? 'good' : 'bad') : 'neutral'),
        kpiTile('ความมั่นใจของ AI', `${data.confidence || 0}%`,
            capped ? `AI ให้ ${data.confidence_raw}% แต่ระบบจำกัดตามผลงานจริง`
                : isNum(data.confidence_calibrated) ? `ในอดีต ระดับนี้ทายถูกจริง ≈ ${data.confidence_calibrated}%`
                : data.bias === 'neutral' ? 'มุมมองเป็นกลาง ไม่นับในสถิติทายทิศ' : '',
            'neutral', 'ความมั่นใจที่ AI ให้ หลังระบบปรับเพดานตามผลงานจริงและช่วงประกาศงบ'),
        kpiTile('ฐานสถิติ 15 ปี', sbVal, sbSub, sbTone,
            'หุ้นใหญ่ 49 ตัวที่อยู่ในสภาพเดียวกัน (เหนือ/ใต้เส้น 200 วัน และระดับ RSI) ราคาขึ้นใน 3 วันข้างหน้ากี่ % ช่วง 2012–2020 และ 2021–2026'),
        kpiTile(`AI เคยทาย ${esc(cur)} ถูก`, tt ? `${tt.hits}/${tt.n}` : '—', tt ? `${pctTxt(tt.rate)}${tt.n < 10 ? ' · ตัวอย่างยังน้อย' : ''}` : 'ยังไม่มีผลที่ครบกำหนด',
            tt ? (tt.rate >= 0.5 ? 'good' : 'bad') : 'neutral')
    ].join('');
    const pill = (html, cls = 'text-slate-300', title = '') => `<span class="pill ${cls}"${title ? ` title="${esc(title)}"` : ''}>${html}</span>`;
    const pills = [
        q ? pill(`กฎพื้นฐาน: ${chip(q.bias)} ${q.bias === data.bias ? '<span class="text-emerald-400">AI เห็นตรงกัน</span>' : '<span class="text-amber-400">AI เห็นต่าง</span>'}`, 'text-slate-300', q.rule || '') : '',
        pill(`เทรนด์: <span class="${rgc}">${rg}</span>`),
        ev.earnings_date ? pill(`<i class="ph-fill ph-calendar-star"></i> งบ ${esc(thaiDate(ev.earnings_date))}${isNum(ev.trading_days_to_earnings) ? ` (อีก ${ev.trading_days_to_earnings} วันทำการ)` : ''}`,
            data.earnings_in_window ? 'text-amber-300 !border-amber-500/50' : 'text-slate-300') : ''
    ].join('');
    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">สรุป ${esc(cur)}${sec ? ` · ${esc(sec)}` : ''} · ข้อมูลปิดตลาด ${thaiDate(meta.asof)}</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${TONE[tone]}">${head}</h2>
        ${first ? `<p class="text-sm text-slate-300 mt-1 max-w-4xl">${formatArg(esc(first))}</p>` : ''}
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        <div class="flex flex-wrap gap-2 mt-4">${pills}</div>
        ${data.earnings_in_window ? '<p class="text-xs text-amber-300 mt-3"><i class="ph-fill ph-warning mr-1"></i>งบออกภายในช่วงของมุมมองนี้ ราคาอาจกระโดดแรง ระบบจึงจำกัดความมั่นใจไว้</p>' : ''}
    </div>`;
}

function priceLevels(data) {
    const L = data.levels || {}, c = data.close, s = L.support, r = L.resistance, inv = L.invalidation;
    const away = v => isNum(v) && isNum(c) && c ? `ห่างจากราคาปิด ${sgn((v / c - 1) * 100, 1)}` : '';
    const box = (label, v, cls, hint, none) => kpiTile(label, isNum(v) ? num(v) : '—', isNum(v) ? away(v) : none, 'neutral', hint)
        .replace('kpi-value text-white', `kpi-value !text-lg sm:!text-2xl ${cls}`).replace('class="kpi"', 'class="kpi !p-2.5 sm:!p-3"');
    let bar = '';
    if (isNum(s) && isNum(r) && r > s && isNum(c)) {
        const pos = Math.max(0, Math.min(100, (c - s) / (r - s) * 100));
        bar = `<div class="mt-5"><div class="relative h-2 rounded-full bg-gradient-to-r from-emerald-500/50 via-slate-700 to-red-500/50">
            <div class="absolute -top-1 w-1.5 h-4 bg-white rounded shadow" style="left:calc(${pos.toFixed(1)}% - 3px)"></div></div>
            <div class="flex justify-between text-xs font-mono mt-2"><span class="text-emerald-400">แนวรับ ${num(s)}</span><span class="text-slate-200">ราคาปิดอยู่ ${pos.toFixed(0)}% ของกรอบ</span><span class="text-red-400">แนวต้าน ${num(r)}</span></div></div>`;
    }
    return `<div class="card p-5 lg:p-6">
        <h3 class="section-h"><i class="ph-fill ph-chart-bar text-blue-400"></i> ระดับราคาที่ต้องดู</h3>
        <p class="text-xs text-slate-400 mb-4">แนวรับ = ระดับที่มักมีแรงซื้อ · แนวต้าน = ระดับที่มักมีแรงขาย · จุดยอมแพ้ = ถ้าราคาไปถึง ถือว่ามุมมองนี้ผิด</p>
        <div class="grid grid-cols-3 gap-3">
            ${box('แนวรับ', s, 'text-emerald-400', 'ระดับที่ราคาเคยหยุดลงและมีแรงซื้อ', '—')}
            ${box('แนวต้าน', r, 'text-red-400', 'ระดับที่ราคาเคยหยุดขึ้นและมีแรงขาย', '—')}
            ${box('จุดยอมแพ้', inv, 'text-amber-400', 'ถ้าราคาไปถึงระดับนี้ มุมมองของ AI ถือว่าผิด', data.bias === 'neutral' ? 'ไม่มี (มุมมองเป็นกลาง)' : '—')}
        </div>${bar}
    </div>`;
}

// v4.24: the Value (VI) tab gets the same treatment: what the screen found today, then the table and the detail.
const VALUE_JUMPS = [['value-output', 'ตารางทุกตัว'], ['value-detail', 'รายละเอียดรายตัว'], ['value-backtest', 'ย้อนหลังได้ผลไหม'], ['value-method', 'วิธีคำนวณ']];

function valueBrief(V) {
    const bar = V.mos_bar_pct || 30;
    const T = Object.entries(V.tickers || {});
    const stocks = T.filter(([, x]) => x.kind === 'stock' && isNum(x.margin_of_safety_pct));
    const cheap = stocks.filter(([, x]) => x.margin_of_safety_pct >= bar).sort((a, b) => b[1].margin_of_safety_pct - a[1].margin_of_safety_pct);
    const below = stocks.filter(([, x]) => x.margin_of_safety_pct >= 0);
    const qn = x => Object.values(x.checks || {}).filter(Boolean).length;
    const goodQ = stocks.filter(([, x]) => qn(x) >= 3);
    const best = stocks.slice().sort((a, b) => b[1].margin_of_safety_pct - a[1].margin_of_safety_pct)[0];
    const spy = (V.tickers || {}).SPY;
    const head = cheap.length
        ? [`${cheap.length} ตัวราคาต่ำกว่ามูลค่าเกิน ${bar}%: ${cheap.map(([s]) => esc(s)).join(', ')}`, 'good']
        : [`ยังไม่มีหุ้นที่ถูกพอตามเกณฑ์ VI (ต่ำกว่ามูลค่าเกิน ${bar}%)`, 'warn'];
    const cheapQ = cheap.filter(([, x]) => qn(x) < 3).map(([s]) => s);
    const sub = cheap.length
        ? `ราคาถูกยังไม่พอ ต้องดูคุณภาพธุรกิจด้วย${cheapQ.length ? ` · ${cheapQ.map(esc).join(', ')} ผ่านเกณฑ์คุณภาพไม่ถึง 3/4 ข้อ ระวังหุ้นที่ถูกเพราะมีเหตุผล` : ''}`
        : 'นักลงทุนแบบ VI จะรอจนราคาต่ำกว่ามูลค่ามากพอ เพื่อเผื่อความผิดพลาดของการประเมิน';
    const tiles = [
        kpiTile('ถูกพอตามเกณฑ์', `${cheap.length}/${stocks.length}`, `ราคาต่ำกว่ามูลค่ากลางเกิน ${bar}%`, cheap.length ? 'good' : 'neutral'),
        kpiTile('ราคาต่ำกว่ามูลค่า', `${below.length}/${stocks.length}`, 'มีส่วนลดบ้าง แต่ไม่ถึงเกณฑ์ก็นับ', 'neutral'),
        kpiTile('ส่วนลดมากที่สุด', best ? esc(best[0]) : '—', best ? `ต่ำกว่ามูลค่า ${sgn(best[1].margin_of_safety_pct, 0)} · คุณภาพ ${qn(best[1])}/4` : '—', best && best[1].margin_of_safety_pct >= bar ? 'good' : 'neutral'),
        spy && isNum(spy.spread_vs_10y_pct)
            ? kpiTile('SPY เทียบพันธบัตร', sgn(spy.spread_vs_10y_pct), `ผลตอบแทนจากกำไร ${isNum(spy.earnings_yield_pct) ? spy.earnings_yield_pct.toFixed(2) + '%' : '—'} เทียบพันธบัตร 10 ปี`,
                spy.spread_vs_10y_pct >= 0 ? 'good' : 'bad', 'ติดลบ = กำไรของตลาดให้ผลตอบแทนน้อยกว่าดอกเบี้ยไร้ความเสี่ยง (ตลาดแพงเมื่อเทียบกับดอกเบี้ย)')
            : kpiTile('คุณภาพผ่าน 3/4 ข้อขึ้นไป', `${goodQ.length}/${stocks.length}`, 'ROE, หนี้, กำไรสม่ำเสมอ, ไม่เพิ่มหุ้น', 'neutral')
    ].join('');
    const jumps = VALUE_JUMPS.map(([id, l]) => `<button type="button" class="jump" data-jump="${id}">${l}</button>`).join('');
    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">สรุปมูลค่า VI · ราคา ณ ${thaiDate(V.asof)} · คำนวณจากงบการเงินจริง ไม่ใช่ AI</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${TONE[head[1]]}">${head[0]}</h2>
        <p class="text-sm text-slate-300 mt-1 max-w-4xl">${sub}</p>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        <div class="flex flex-wrap gap-2 mt-4"><span class="text-xs text-slate-400 self-center mr-1">ไปที่:</span>${jumps}</div>
    </div>`;
}

// Four numbers at the top of one stock's valuation: price, fair value range, discount, and the buy-below price.
function valueStockTiles(x, bar) {
    const fv = x.fair_value || {}, m = x.margin_of_safety_pct, buy = isNum(fv.base) ? fv.base * (1 - bar / 100) : null;
    const qn = Object.values(x.checks || {}).filter(Boolean).length;
    return `<div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">
        ${kpiTile('ราคาวันนี้', money(x.price), `P/E ${isNum(x.pe) ? x.pe.toFixed(1) : '—'} · คุณภาพ ${qn}/4`, 'neutral')}
        ${kpiTile('มูลค่าที่แท้จริง', money(fv.base), `ช่วง ${money(fv.bear)} – ${money(fv.bull)} (กรณีแย่–ดี)`, 'neutral', 'DCF จากกระแสเงินสดของเจ้าของ 3 กรณีการเติบโต')}
        ${kpiTile('ส่วนลด (MoS)', isNum(m) ? sgn(m, 0) : '—', isNum(m) ? (m >= bar ? `ผ่านเกณฑ์ ${bar}%` : m >= 0 ? `ยังไม่ถึงเกณฑ์ ${bar}%` : 'ราคาสูงกว่ามูลค่า') : '',
            !isNum(m) ? 'neutral' : m >= bar ? 'good' : m >= 0 ? 'warn' : 'bad', 'margin of safety = (มูลค่ากลาง − ราคา) ÷ มูลค่ากลาง')}
        ${kpiTile('ซื้อได้ต่ำกว่า', money(buy), isNum(buy) && isNum(x.price) ? `ราคาต้องลงอีก ${x.price > buy ? sgn((buy / x.price - 1) * 100, 0) : '0% (ถึงแล้ว)'}` : '', isNum(buy) && x.price <= buy ? 'good' : 'neutral',
            `มูลค่ากลาง × (1 − ${bar}%) เผื่อความผิดพลาดของการประเมิน`)}
    </div>`;
}
