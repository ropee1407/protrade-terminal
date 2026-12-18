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
