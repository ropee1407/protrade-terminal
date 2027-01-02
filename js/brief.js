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

// v4.65: how long before skill can show. A plan that truly beats SPY by `edge` % a year, whose return gap to SPY
// swings te % a year (tracking error), needs (2 x te / edge)^2 years to reach t = 2; luckBand is the +/- gap from
// SPY that luck alone reaches (2 sigma) after `days` trading days.
function yearsToTell(te, edge = 2) { return isNum(te) && te > 0 && edge > 0 ? Math.round((2 * te / edge) ** 2) : null; }
function luckBand(te, days) { return isNum(te) && te > 0 && days > 0 ? 2 * te * Math.sqrt(days / 252) : null; }

function forwardLeader() {
    const fw = appData.forward;
    if (!fw || !fw.summary) return null;
    const s = fw.summary, days = (s.SPY && s.SPY.days) || 0;
    const best = Object.entries(s).filter(([k, v]) => k !== 'SPY' && isNum(v.vs_spy_pct))
        .sort((a, b) => b[1].vs_spy_pct - a[1].vs_spy_pct)[0];
    return { days, plans: Object.keys(s).length, key: best ? best[0] : null, vs: best ? best[1].vs_spy_pct : null,
             desc: best ? ((fw.plans || {})[best[0]] || {}).desc : '' };
}

// v4.83: green only when the AI also beats a coin flip; above "always up" but under half is amber
const dirTone = d => !isNum(d.ai) || !isNum(d.bull) ? 'neutral' : d.ai < d.bull ? 'bad' : d.ai > 0.5 ? 'good' : 'warn';

function aiBook() {
    const ai = appData.portfolio && appData.portfolio.live && appData.portfolio.live.ai;
    return ai && isNum(ai.total_return_pct) ? ai : null;
}

const thaiDay = iso => thaiDate(iso).split(' ').slice(0, 2).join(' ');
const nextDay = iso => new Date(Date.parse(`${iso}T00:00:00Z`) + 864e5).toISOString().slice(0, 10);

// v4.83: the two things a daily visitor asks first. Which calls came due in the newest round, and when is the next one?
function latestRound(hist) {
    const done = (hist || []).filter(r => ['hit', 'miss'].includes(r.outcome) && r.outcome_date && isNum(r.outcome_close) && isNum(r.entry_close));
    if (!done.length) return null;
    const date = done.reduce((m, r) => r.outcome_date > m ? r.outcome_date : m, ''), rows = done.filter(r => r.outcome_date === date);
    const dir = rows.filter(r => r.bias === 'bull' || r.bias === 'bear'), neu = rows.filter(r => r.bias === 'neutral'), rg = rangeCoverage(rows);
    return { date, from: [...new Set(rows.map(r => r.date))].sort(), n: rows.length, dirN: dir.length, dirHit: dir.filter(r => r.outcome === 'hit').length,
        dir: dir.map(r => ({ t: r.ticker, bias: r.bias, ok: r.outcome === 'hit', move: (r.outcome_close / r.entry_close - 1) * 100 })),
        neuN: neu.length, neuIn: neu.filter(r => r.outcome === 'hit').length, rangeN: rg.n, rangeIn: rg.inside };
}
function nextRound(hist, asof) {
    const open = (hist || []).filter(r => !r.outcome && r.target_date && asof && r.target_date > asof);
    if (!open.length) return null;
    const target = open.reduce((m, r) => r.target_date < m ? r.target_date : m, open[0].target_date), rows = open.filter(r => r.target_date === target);
    return { target, from: [...new Set(rows.map(r => r.date))].sort(), n: rows.length };
}

// The 3-day range of one stock with everything that changes it: a report inside the window, Christmas week, a fund
function range3d(t, data) {
    const em = (data.events || {}).earnings_moves || {}, inE = !!data.earnings_in_window, inR = inE && !data.report_after_window;  // inR: the news reaches the price inside the 3 days
    const move = inE && em.n >= EARN_MIN_N && isNum(em.avg_abs_move_pct) ? em.avg_abs_move_pct : null;
    const xmas = quietWeek(((appData.analysis || {}).meta || {}).asof), narrow = xmas && !inR && !isFund(t);  // v4.73
    return { inE, inR, move, xmas, narrow, g: expRange(data.close, data.atr14, inR ? { move } : null, narrow) };
}

// v4.83: one card per stock the AI takes a side on, strongest lean first
const CALLS_SHOWN = 6;
// v4.84: how much the reasons of a bull call are worth: each piece of evidence it cites, and how often stocks with it rose.
function evidenceCheck(d) {
    const cited = citedEvidence(d), E = appData.evidence;
    if (!cited.length) return '';
    const last = E.periods.length - 1, pc = x => `${Math.round(x * 100)}%`, good = cited.filter(i => i.works).length;
    return `<div class="mt-5 p-3 rounded-lg border border-slate-800 bg-slate-950/40" id="evidence-check">
        <h4 class="text-sm font-bold text-white mb-1">เหตุผลพวกนี้เคยบอกทิศ 3 วันได้จริงไหม</h4>
        <p class="text-xs ${good ? 'text-slate-400' : 'text-amber-300'} mb-3">${good ? `${good} จาก ${cited.length} ข้อที่ AI อ้างผ่านการทดสอบ` : `ยังไม่มีข้อไหนเพิ่มโอกาสขึ้นได้จริง จาก ${cited.length} ข้อที่ AI อ้าง`} (ทดสอบกับหุ้น ${E.stocks} ตัว ${esc(E.periods[0].slice(0, 4))}–${esc(E.periods[last].slice(-4))})</p>
        <ul class="space-y-2 text-xs">${cited.map(i => `<li class="flex justify-between gap-3"><span class="text-slate-300">${esc(i.name)}</span><span class="text-slate-400 text-right shrink-0">ขึ้น <b class="text-slate-200">${pc(i.p_up[last])}</b> · หุ้นทั่วไป ${pc(i.p_up_all[last])}</span></li>`).join('')}</ul>
    </div>`;
}

// v4.84: the whole table of tested evidence, on the research tab.
function evidenceTable() {
    const E = appData.evidence;
    if (!E || !Array.isArray(E.items) || !E.items.length) return '';
    const p1 = x => (x * 100).toFixed(1) + '%', ok = E.items.filter(i => i.works).length;
    const cell = (i, k) => `<td class="py-2 pr-3 font-mono"><span class="text-slate-200">${p1(i.p_up[k])}</span> <span class="text-slate-500">/ ${p1(i.p_up_all[k])}</span></td>`;
    return `<div class="section-h"><i class="ph-fill ph-scales text-blue-400"></i> เหตุผลที่ใช้บ่อย บอกทิศ 3 วันได้ไหม</div>
        <p class="text-xs text-slate-400 mb-3">${ok ? `${ok} จาก ${E.items.length} ข้อผ่านการทดสอบ` : `ทดสอบ ${E.items.length} ข้อ ไม่มีข้อไหนผ่าน`} · ตัวเลขคือสัดส่วนที่ราคาขึ้นใน ${E.horizon_days} วันทำการ ของหุ้นที่เข้าเงื่อนไข / หุ้นทั้งหมด (${E.stocks} ตัว)</p>
        <div class="overflow-x-auto"><table class="w-full text-sm"><thead><tr class="text-xs text-slate-400 text-left"><th class="pb-2 pr-3">หลักฐาน</th>${E.periods.map(x => `<th class="pb-2 pr-3 whitespace-nowrap">${esc(x)}</th>`).join('')}<th class="pb-2">ผล</th></tr></thead>
        <tbody>${E.items.map(i => `<tr class="border-t border-slate-800/70 align-top"><td class="py-2 pr-3 text-slate-200">${esc(i.name)}</td>${E.periods.map((_, k) => cell(i, k)).join('')}<td class="py-2 whitespace-nowrap ${i.works ? 'text-emerald-400' : 'text-slate-400'}">${i.works ? 'ผ่าน' : 'ไม่ช่วย'}</td></tr>`).join('')}</tbody></table></div>
        <p class="text-xs text-slate-400 mt-3">หลักฐานพวกนี้ยังใช้บอกสภาพหุ้นตอนนี้ได้ แต่ไม่ได้บอกว่าอีก 3 วันจะขึ้นหรือลง ใช้รายชื่อหุ้นใหญ่ของวันนี้ ตัวเลขจึงดูดีกว่าความจริงเล็กน้อย</p>`;
}

function callCards(T) {
    const lean = d => isNum(d.prob_up_ai) && isNum(d.prob_up_base) ? (d.prob_up_ai - d.prob_up_base) * (d.bias === 'bear' ? -1 : 1) : -99;
    const calls = Object.keys(T).filter(t => T[t] && (T[t].bias === 'bull' || T[t].bias === 'bear')).sort((a, b) => lean(T[b]) - lean(T[a]));
    if (!calls.length) return '';
    const cards = calls.slice(0, CALLS_SHOWN).map(t => {
        const d = T[t], up = d.bias === 'bull', g = range3d(t, d).g, inv = (d.levels || {}).invalidation;
        const row = (l, v) => `<div class="flex justify-between gap-3"><span class="text-slate-400">${l}</span><span class="text-slate-200 font-mono text-right">${v}</span></div>`;
        return `<button type="button" data-call="${esc(t)}" class="kpi w-full text-left hover:border-blue-500 transition-colors">
            <div class="flex items-baseline justify-between gap-2 mb-2"><span class="text-lg font-bold font-mono text-white">${esc(t)}</span><span class="text-sm font-bold ${up ? 'text-emerald-400' : 'text-red-400'}">${up ? 'มองขึ้น' : 'มองลง'}</span></div>
            <div class="space-y-1 text-xs">${row('ราคาปิด', num(d.close))}
            ${isNum(d.prob_up_ai) ? row('AI ให้โอกาสขึ้น', `${d.prob_up_ai}%${isNum(d.prob_up_base) ? ` <span class="text-slate-400">(ปกติ ${Math.round(d.prob_up_base)}%)</span>` : ''}`) : ''}
            ${isNum(d.confidence_calibrated) ? row('มั่นใจระดับนี้เคยถูก', `${d.confidence_calibrated}%`) : ''}
            ${(c => c.length ? row('เหตุผลที่ทดสอบแล้วได้ผล', `${c.filter(i => i.works).length} จาก ${c.length} ข้อ`) : '')(citedEvidence(d))}
            ${g ? row('ช่วงราคาใน 3 วัน', `${num(g[0])} – ${num(g[1])}`) : ''}
            ${isNum(inv) ? row('จุดยอมแพ้', num(inv)) : ''}</div></button>`;
    }).join('');
    return `<div class="mt-5" id="today-calls"><h3 class="text-sm font-bold text-white mb-2">ตัวที่ AI เลือกทิศ</h3>
        <div class="grid sm:grid-cols-2 lg:grid-cols-3 gap-3">${cards}</div>
        <p class="text-xs text-slate-400 mt-2">${calls.length > CALLS_SHOWN ? `อีก ${calls.length - CALLS_SHOWN} ตัวอยู่ในตารางด้านล่าง · ` : ''}มุมมอง 3 วันทำการ แตะเพื่อดูเหตุผล · โอกาสขึ้นที่ AI ให้ยังไม่พิสูจน์ว่าแม่นกว่าค่าปกติ · ใช้ศึกษา ไม่ใช่คำแนะนำซื้อขาย</p></div>`;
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
    else if (!bull && !bear) { mood = `AI ยืนดูทั้ง ${tot} ตัว`; tone = 'warn'; }
    else { mood = `AI ${[bull ? `มองขึ้น ${bull} ตัว` : '', bear ? `มองลง ${bear} ตัว` : ''].filter(Boolean).join(' ')} ยืนดู ${neu} ตัว`; tone = 'warn'; }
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
            dirTone(d),
            'นับเฉพาะ call ที่ทาย bull/bear และครบกำหนดแล้ว เทียบกับการทายว่าขึ้นทุกตัว'),
        kpiTile('พอร์ตจำลอง AI', book ? sgn(book.total_return_pct) : '—', book ? `SPY ช่วงเดียวกัน ${sgn(book.benchmark_return_pct)}` : 'รอข้อมูล',
            book ? (book.total_return_pct >= book.benchmark_return_pct ? 'good' : 'bad') : 'neutral',
            book ? `ตั้งแต่ ${book.from} ถึง ${book.to} หักค่าธรรมเนียมแล้ว` : '')
    ].join('');

    const earnSoon = all.filter(r => isNum(r.earn) && r.earn <= 10).sort((a, b) => a.earn - b.earn);
    const [vTxt, vTone] = edgeVerdict(tr.unc.edge);
    const lr = latestRound(appData.history), nx = nextRound(appData.history, meta.asof), days = a => a.map(thaiDay).join(', ');
    const lrTxt = lr ? [
        lr.dirN ? `ทายทิศถูก ${lr.dirHit} จาก ${lr.dirN} (${lr.dir.map(x => `<span class="${x.ok ? 'text-emerald-400' : 'text-red-400'}">${esc(x.t)} ${sgn(x.move, 1)}</span>`).join(', ')})` : 'ไม่มีตัวที่เลือกทิศ',
        lr.neuN ? `ยืนดู ${lr.neuN} ตัว ราคาอยู่ในกรอบ ${lr.neuIn}` : '',
        lr.rangeN ? `ช่วงราคา 3 วันถูก ${lr.rangeIn} จาก ${lr.rangeN}` : ''].filter(Boolean).join(' · ') : '';
    const li = (icon, cls, title, body) => `<li class="brief-item"><i class="ph-fill ${icon} ${cls}"></i><div><span class="text-slate-200 font-semibold">${title}</span> <span class="text-slate-400">${body}</span></div></li>`;
    const bullets = [
        lr ? li('ph-check-circle', 'text-emerald-400', `ผลที่เพิ่งออก (คำทาย ${days(lr.from)}):`, lrTxt) : '',
        nx ? li('ph-calendar-star', 'text-blue-400', 'ผลรอบถัดไป:', `คำทาย ${days(nx.from)} (${nx.n} ตัว) ครบกำหนดหลังตลาดปิด ${thaiDay(nx.target)} น่าจะขึ้นเว็บช่วงเช้า ${thaiDay(nextDay(nx.target))} เวลาไทย`) : '',
        li('ph-target', TONE[vTone], 'ผลงานรวม:', vTxt),
        earnSoon.length ? li('ph-calendar-star', 'text-amber-400', 'งบใน 10 วัน:', earnSoon.map(r => `${esc(r.ticker)} (อีก ${r.earn} วัน)`).join(' · ') + ' ช่วงงบราคาแกว่งแรง ระบบลดความมั่นใจให้อัตโนมัติ') : '',
        (() => {
            const T = (appData.analysis && appData.analysis.tickers) || {};
            const g = Object.keys(T).filter(k => T[k] && T[k].guard);
            const f = biasFlips(T);
            return (f ? li('ph-arrows-clockwise', 'text-amber-400', 'เปลี่ยนมุมมองจากรอบก่อน:', f) : '') + (g.length ? li('ph-shield-check', 'text-sky-400', 'ตัวกันขาลง:', `AI เสนอขาลง ${g.length} ตัว (${g.map(esc).join(', ')}) ระบบปรับเป็นยืนดู เพราะสถิติ 15 ปีของหุ้นในสภาพนี้ขึ้นมากกว่าลง`) : '');
        })()
    ].join('');

    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">สรุปวันนี้ · ข้อมูลปิดตลาด ${thaiDate(meta.asof)}${/\+07:00$/.test(meta.generated_at || '') ? ` · อัปเดต ${thaiDay(meta.generated_at)} ${meta.generated_at.slice(11, 16)} น.` : ''}</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${TONE[tone]}">${mood}</h2>
        <p class="text-sm text-slate-300 mt-1 max-w-3xl">${why}</p>
        ${callCards((appData.analysis && appData.analysis.tickers) || {})}
        <ul class="mt-5 space-y-2">${bullets}</ul>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-5">${tiles}</div>
    </div>`;
}

const SCORE_JUMPS = [['leaderboard', 'ตารางชนะ SPY'], ['by-version', 'ผลตามรุ่น'], ['score-output', 'ผลงาน AI'], ['forward-output', 'ทดสอบอนาคตจริง'], ['portfolio-output', 'พอร์ตจำลอง'],
    ['recent-output', 'ผลล่าสุด'], ['ticker-output', 'แม่นรายตัว'], ['risk-output', 'ความเสี่ยง']];

function scoreBrief() {
    const tr = trackRecord(), d = tr.dir, ex = tr.unc.exc;
    const [vTxt, vTone] = edgeVerdict(tr.unc.edge);
    const book = aiBook(), fl = forwardLeader();
    const tiles = [
        kpiTile('AI ทายทิศถูก', pctTxt(d.ai), d.aiCi ? `95%: ${pctTxt(d.aiCi[0])}–${pctTxt(d.aiCi[1])} · ${d.n} ครั้ง` : 'ยังไม่มีผล', dirTone(d)),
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
    if (sb && isFund(cur) && /\/mid$/.test(sb.state || '')) sbSub += ' · ตัวเลขนี้มาจากหุ้นรายตัว กองทุนสูงกว่าราว 2–7 จุด';  // v4.75, base_rate_study.py --funds
    if (bounceNote(sb)) sbSub += ` · ${bounceNote(sb)}`;  // v4.79
    if (isNum(data.prob_up_ai)) sbSub += ` · AI ประเมิน ${data.prob_up_ai}% (ยังไม่พิสูจน์)`;  // v4.74
    const tiles = [
        kpiTile('ราคาปิด', num(data.close), `วันนี้ ${sgn(data.pct_change)} · 20 วัน ${sgn(f.ret_20d)}`,
            isNum(data.pct_change) ? (data.pct_change >= 0 ? 'good' : 'bad') : 'neutral'),
        data.bias === 'neutral' ? kpiTile('ความมั่นใจของ AI', 'ยืนดู', 'AI ไม่ฟันธงทิศ ดูช่วงราคา 3 วันด้านล่างแทน', 'neutral',
            `AI ให้คะแนนมุมมองนี้ ${data.confidence || 0}% แต่ตัวเลขของมุมมองเป็นกลางไม่ใช่โอกาสถูก จึงไม่แสดง`)
        : kpiTile('ความมั่นใจของ AI', `${data.confidence || 0}%`,
            capped ? `AI ให้ ${data.confidence_raw}% แต่ระบบจำกัดตามผลงานจริง`
                : isNum(data.confidence_calibrated) ? `ในอดีต ระดับนี้ทายถูกจริง ≈ ${data.confidence_calibrated}%`
                : '',
            'neutral', 'ความมั่นใจที่ AI ให้ หลังระบบปรับเพดานตามผลงานจริงและช่วงประกาศงบ'),
        kpiTile('ฐานสถิติ 15 ปี', sbVal, sbSub, sbTone,
            `หุ้นรายตัว ${(sb && sb.stocks) || 44} ตัวที่อยู่ในสภาพเดียวกัน (เหนือ/ใต้เส้น 200 วัน และระดับ RSI) ราคาขึ้นใน 3 วันข้างหน้ากี่ % ช่วง 2012–2020 และ 2021–2026`),
        kpiTile(`AI เคยทาย ${esc(cur)} ถูก`, tt ? `${tt.hits}/${tt.n}` : '—', tt ? `${pctTxt(tt.rate)}${tt.n < 10 ? ' · ตัวอย่างยังน้อย' : ''}` : 'ยังไม่มีผลที่ครบกำหนด',
            tt ? (tt.rate >= 0.5 ? 'good' : 'bad') : 'neutral')
    ].join('');
    const pill = (html, cls = 'text-slate-300', title = '') => `<span class="pill ${cls}"${title ? ` title="${esc(title)}"` : ''}>${html}</span>`;
    const pills = [
        q ? pill(`กฎพื้นฐาน: ${chip(q.bias)} ${q.bias === data.bias ? '<span class="text-emerald-400">AI เห็นตรงกัน</span>' : '<span class="text-amber-400">AI เห็นต่าง</span>'}`, 'text-slate-300', q.rule || '') : '',
        pill(`เทรนด์: <span class="${rgc}">${rg}</span>`),
        (() => {  // v4.48: the value view next to the short-term view
            const V = appData.valuation, x = V && V.tickers && V.tickers[cur], bar = (V && V.mos_bar_pct) || 30;
            if (x && x.kind === 'etf' && isNum(x.earnings_yield_pct)) {  // v4.53: ETFs and unvaluable stocks get a pill too
                const sp = x.spread_vs_10y_pct, c = !isNum(sp) ? 'text-slate-300' : sp >= 0 ? 'text-emerald-300' : 'text-amber-300';
                return pill(`มูลค่า: P/E ${isNum(x.pe) ? x.pe.toFixed(1) : '—'} · ผลตอบแทนจากกำไร ${x.earnings_yield_pct.toFixed(2)}%${isNum(sp) ? ` <span class="${c}">(${sp >= 0 ? 'สูงกว่า' : 'ต่ำกว่า'}พันธบัตร 10 ปี ${Math.abs(sp).toFixed(2)}%)</span>` : ''}`, 'text-slate-300', 'ผลตอบแทนจากกำไร = 1 ÷ P/E · ต่ำกว่าพันธบัตร = ตลาดแพงเมื่อเทียบกับเงินฝากไร้ความเสี่ยง');
            }
            if (x && x.kind === 'na') return pill(`มูลค่า VI: <span class="text-amber-300">ประเมินไม่ได้</span>${x.reason ? ` · ${esc(x.reason.split(' (')[0])}` : ''}${isNum(x.cash_runway_years) ? ` · เงินสดพอใช้ ~${x.cash_runway_years.toFixed(1)} ปี` : ''}`);
            if (!x || x.kind !== 'stock' || !isNum(x.margin_of_safety_pct) || !x.fair_value || !isNum(x.fair_value.base)) return '';
            const m = x.margin_of_safety_pct, c = m >= bar ? 'text-emerald-400' : m >= 0 ? 'text-emerald-300' : 'text-red-400';
            return pill(`มูลค่า VI: <span class="${c}">${m >= 0 ? `ต่ำกว่ามูลค่า ${Math.round(m)}%` : `แพงกว่ามูลค่า ${Math.round(-m)}%`}</span> (มูลค่ากลาง ${num(x.fair_value.base)})`, 'text-slate-300', 'จากงบการเงินจริง ไม่ใช่ AI · ดูวิธีคิดในแท็บมูลค่า (VI)');
        })(),
        ev.reported_today ? pill('<i class="ph-fill ph-calendar-star"></i> งบออกแล้ววันนี้ก่อนตลาดเปิด ราคาปิดสะท้อนแล้ว', 'text-sky-300') : '',
        ev.earnings_date ? pill(`<i class="ph-fill ph-calendar-star"></i> งบ ${esc(thaiDate(ev.earnings_date))}${isNum(ev.trading_days_to_earnings) ? ` (อีก ${ev.trading_days_to_earnings} วันทำการ)` : ''}`,
            data.earnings_in_window ? 'text-amber-300 !border-amber-500/50' : 'text-slate-300') : '',
        (() => { const e = earnMoves(ev.earnings_moves); return e ? pill(e.html, e.cls, e.title) : ''; })(),
        (() => { const ms = missStreak(appData.history, cur); return ms && ms.n >= 3
            ? pill(`<i class="ph-fill ph-warning"></i> AI ทาย${esc(ms.label)}พลาดติดกัน ${ms.n} ครั้ง`, 'text-amber-300 !border-amber-500/50',
                'นับเฉพาะ call ที่รู้ผลแล้ว เรียงจากล่าสุด ดูรายการเต็มในการ์ด "AI เคยทาย" ด้านล่าง') : ''; })()
    ].join('');
    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">สรุป ${esc(cur)}${sec ? ` · ${esc(sec)}` : ''} · ข้อมูลปิดตลาด ${thaiDate(meta.asof)}</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${TONE[tone]}">${head}</h2>
        ${first ? `<p class="text-sm text-slate-300 mt-1 max-w-4xl">${formatArg(esc(plainTerms(first)))}</p>` : ''}
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        <div class="flex flex-wrap gap-2 mt-4">${pills}</div>
        ${data.guard === 'bear_vs_base_rate' ? `<p class="text-xs text-sky-300 mt-3"><i class="ph-fill ph-shield-check mr-1"></i>AI เสนอขาลง แต่ระบบปรับเป็นยืนดู: สถิติ 15 ปีของหุ้นในสภาพนี้ขึ้นใน 3 วันเกินครึ่ง และ call ขาลงที่ผ่านมาขาดทุนรวม เหตุผลด้านลบของ AI ยังแสดงด้านล่างให้อ่านเป็นความเสี่ยง</p>` : ''}
        ${data.earnings_in_window ? '<p class="text-xs text-amber-300 mt-3"><i class="ph-fill ph-warning mr-1"></i>งบออกภายในช่วงของมุมมองนี้ ราคาอาจกระโดดแรง ระบบจึงจำกัดความมั่นใจไว้</p>' : ''}
    </div>`;
}

function priceLevels(data) {
    const L = data.levels || {}, c = data.close, s = L.support, r = L.resistance, inv = L.invalidation;
    const away = v => isNum(v) && isNum(c) && c ? `ห่างจากราคาปิด ${sgn((v / c - 1) * 100, 1)}` : '';
    const { inE, inR, move, xmas, narrow, g } = range3d(cur, data);
    // v4.70: rounded to 5%, because that is how exact the formula proved to be
    const chance = (kind, v) => { const p = touchChance(kind, c, v, data.atr14, inE ? { move } : null, isFund(cur));
        return p === null ? '' : `<div class="kpi-sub !text-slate-200">โอกาสไปถึงใน 3 วัน ${p < 0.05 ? 'ไม่ถึง 5%' : `ราว ${Math.round(p * 20) * 5}%`}</div>`; };
    const box = (label, v, cls, hint, none, kind) => kpiTile(label, isNum(v) ? num(v) : '—', isNum(v) ? away(v) + chance(kind, v) : none, 'neutral', hint)
        .replace('kpi-value text-white', `kpi-value !text-lg sm:!text-2xl ${cls}`).replace('class="kpi"', 'class="kpi !p-2.5 sm:!p-3"');
    let bar = '';
    if (isNum(s) && isNum(r) && r > s && isNum(c)) {
        const pos = Math.max(0, Math.min(100, (c - s) / (r - s) * 100));
        bar = `<div class="mt-5"><div class="relative h-2 rounded-full bg-gradient-to-r from-emerald-500/50 via-slate-700 to-red-500/50">
            <div class="absolute -top-1 w-1.5 h-4 bg-white rounded shadow" style="left:calc(${pos.toFixed(1)}% - 3px)"></div></div>
            <div class="flex justify-between text-xs font-mono mt-2"><span class="text-emerald-400">แนวรับ ${num(s)}</span><span class="text-slate-200">ราคาปิดอยู่ ${pos.toFixed(0)}% ของกรอบ</span><span class="text-red-400">แนวต้าน ${num(r)}</span></div></div>`;
    }
    // v4.68: the 80% range of the close 3 trading days out, with how often it really held
    const live = rangeCoverage(appData.history);
    const range = g ? `<div class="kpi mb-5" id="range-3d">
            <div class="kpi-label">อีก 3 วันทำการ ราคาปิดน่าจะอยู่ในช่วง</div>
            <div class="kpi-value text-white">${num(g[0])} – ${num(g[1])}</div>
            <div class="kpi-sub">${sgn((g[0] / c - 1) * 100, 1)} ถึง ${sgn((g[1] / c - 1) * 100, 1)} จากราคาปิด · ตั้งเป้าให้ถูก 8 ใน 10 ครั้ง (${narrow ? `คริสต์มาส 5 ปีล่าสุดอยู่ในช่วงจริง ${pctTxt(RANGE_STUDY_XMAS)}` : `ย้อนหลังปี 2021–2026 อยู่ในช่วงจริง ${pctTxt(inR ? RANGE_STUDY_EARN : isFund(cur) ? RANGE_STUDY_FUND : RANGE_STUDY)}`}${live.n ? `, ในระบบนี้ ${pctTxt(live.rate)} จาก ${live.n} ครั้ง` : ''})</div>
            <div class="kpi-sub">บอกว่าราคามักแกว่งแค่ไหน ไม่ได้บอกว่าจะขึ้นหรือลง${narrow ? ' · <span class="text-sky-300">สัปดาห์คริสต์มาสตลาดมักเงียบ ช่วงจึงแคบกว่าปกติ</span>' : ''}${inE && !inR ? ' · <span class="text-amber-300">งบน่าจะออกหลังตลาดปิดของวันที่ 3 ราคาปิดในช่วงนี้จึงยังไม่รับข่าว แต่วันถัดไปอาจกระโดด</span>' : ''}${inR ? ` · <span class="text-amber-300">งบออกในช่วงนี้ ช่วงจึงกว้างกว่าปกติ${isNum(move) ? ` (หลังงบ ${em.n} ครั้งก่อน ขยับเฉลี่ย ±${move.toFixed(1)}%)` : ''}</span>` : ''}</div>
        </div>` : '';
    // v4.76: the 80% range one month out, computed by the pipeline (it needs a year of prices)
    const mr = data.month_range, month = Array.isArray(mr) && mr.length === 2 && mr.every(isNum) && isNum(c) && c > 0 ? `<div class="kpi mb-5" id="range-1m">
            <div class="kpi-label">อีก 1 เดือน (20 วันทำการ) ราคาปิดน่าจะอยู่ในช่วง</div>
            <div class="kpi-value text-white">${num(mr[0])} – ${num(mr[1])}</div>
            <div class="kpi-sub">${sgn((mr[0] / c - 1) * 100, 1)} ถึง ${sgn((mr[1] / c - 1) * 100, 1)} จากราคาปิด · ตั้งเป้าให้ถูก 8 ใน 10 ครั้ง (ย้อนหลังปี 2000–2011 อยู่ในช่วงจริง 82% ปี 2021–2026 ได้ 77%)</div>
            <div class="kpi-sub">อีก 2 ใน 10 ครั้งหลุดช่วงนี้ได้ ใช้ดูว่ารับความผันผวนไหวไหม</div>
            <div class="kpi-sub">ตั้งแต่ปี 2000 ${isFund(cur) ? 'กองทุนหุ้นสหรัฐ' : 'หุ้นใหญ่'}สูงขึ้นหลัง 1 เดือนราว ${monthUp(cur)}% ของครั้ง เป็นค่าเฉลี่ยของทั้งกลุ่ม ไม่ใช่คำทาย${isFund(cur) ? '' : 'ของหุ้นตัวนี้ และนับเฉพาะบริษัทที่ยังอยู่ถึงวันนี้ ของจริงอาจต่ำกว่า'}</div>
        </div>` : '';
    return `<div class="card p-5 lg:p-6">
        <h3 class="section-h"><i class="ph-fill ph-chart-bar text-blue-400"></i> ระดับราคาที่ต้องดู</h3>
        ${range}${month}
        <p class="text-xs text-slate-400 mb-4">แนวรับ = ระดับที่มักมีแรงซื้อ · แนวต้าน = ระดับที่มักมีแรงขาย · จุดยอมแพ้ = ถ้าราคาไปถึง ถือว่ามุมมองนี้ผิด</p>
        <div class="grid grid-cols-3 gap-3">
            ${box('แนวรับ', s, 'text-emerald-400', 'ระดับที่ราคาเคยหยุดลงและมีแรงซื้อ', '—', 'support')}
            ${box('แนวต้าน', r, 'text-red-400', 'ระดับที่ราคาเคยหยุดขึ้นและมีแรงขาย', '—', 'resistance')}
            ${box('จุดยอมแพ้', inv, 'text-amber-400', 'ถ้าราคาไปถึงระดับนี้ มุมมองของ AI ถือว่าผิด', data.bias === 'neutral' ? 'ไม่มี (มุมมองเป็นกลาง)' : '—', `stop_${data.bias}`)}
        </div>
        <p class="text-xs text-slate-400 mt-3" id="touch-note">โอกาสไปถึง คิดจากระยะห่างเทียบกับความผันผวนของหุ้น ทดสอบกับปี 2000–2011, 2021–2026 และหุ้นอีก 121 ตัวที่ไม่ได้ใช้ตั้งสูตร คลาดไม่เกินราว 5 จุด · จุดยอมแพ้นับจากราคาเปิดหรือปิด ไม่นับที่แตะระหว่างวัน · แนวรับและแนวต้านนับเมื่อราคาแตะระหว่างวัน${inE ? ' · <span class="text-amber-300">ใกล้วันงบไม่แสดงโอกาสถึงแนวต้าน เพราะทดสอบแล้วคลาดได้ถึง 11 จุด</span>' : ''}${isFund(cur) ? ` · กองทุนใช้สูตรแนวรับของกองทุนเอง${data.bias === 'bull' ? ' และไม่แสดงโอกาสถึงจุดยอมแพ้ เพราะทดสอบแล้วคลาดได้ถึง 10 จุด' : ''}` : ''}${xmas ? ' · <span class="text-sky-300">สัปดาห์คริสต์มาส ที่ผ่านมาไปถึงแนวต้านและจุดยอมแพ้น้อยกว่าตัวเลขนี้</span>' : ''}</p>${bar}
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
    const watch = buyBelowList(V);
    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">สรุปมูลค่า VI · ราคา ณ ${thaiDate(V.asof)} · คำนวณจากงบการเงินจริง ไม่ใช่ AI</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${TONE[head[1]]}">${head[0]}</h2>
        <p class="text-sm text-slate-300 mt-1 max-w-4xl">${sub}</p>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        ${watch.length ? `<div class="mt-4"><div class="text-xs text-slate-400 mb-2">ราคาที่ต้องลงถึงจึงผ่านเกณฑ์ ${bar}% (เรียงจากใกล้ที่สุด)</div>
            <div class="flex flex-wrap gap-2">${watch.slice(0, 8).map(w => `<span class="pill">${esc(w.t)} ${money(w.buy)} <span class="${w.fall <= 0 ? 'text-emerald-400' : 'text-slate-400'}">${w.fall <= 0 ? 'ผ่านแล้ว' : `ต้องลง ${w.fall.toFixed(0)}%`}</span></span>`).join('')}</div></div>` : ''}
        <div class="flex flex-wrap gap-2 mt-4"><span class="text-xs text-slate-400 self-center mr-1">ไปที่:</span>${jumps}</div>
    </div>`;
}

// v4.44: for every valued stock, the price that would pass the margin-of-safety bar and how far it is from today.
function buyBelowList(V) {
    const bar = V.mos_bar_pct || 30;
    return Object.entries(V.tickers || {})
        .filter(([, x]) => x.kind === 'stock' && isNum(x.price) && x.price > 0 && x.fair_value && isNum(x.fair_value.base) && x.fair_value.base > 0)
        .map(([t, x]) => { const buy = x.fair_value.base * (1 - bar / 100); return { t, buy, fall: (1 - buy / x.price) * 100 }; })
        .sort((a, b) => a.fall - b.fall);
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

// v4.25: the Market Today tab gets the same treatment: what the market did, the medium-term picture,
// then a trend table and the AI's written reports under plain headings.
const REVIEW_JUMPS = [['week-recap', 'สรุปสัปดาห์'], ['review-trend', 'เทรนด์รายตัว'], ['macro-output', 'ภาพเศรษฐกิจ'],
    ['daily-review-output', 'ฝั่งขึ้น vs ฝั่งระวัง'], ['critic-output', 'AI ตรวจการบ้าน']];

function marketRows() {
    const A = (appData.analysis && appData.analysis.tickers) || {};
    return overviewRows().filter(r => isNum(r.ret_1d)).map(r => {
        const f = featuresFor(r.ticker), d = A[r.ticker] || {};
        return { ...r, dist200: f.dist_sma200_atr, sb: d.state_base };
    });
}

function reviewBrief() {
    const meta = appData.analysis && appData.analysis.meta;
    const rows = marketRows();
    if (!meta || !rows.length) return '';
    const get = t => rows.find(r => r.ticker === t) || {};
    const spy = get('SPY'), qqq = get('QQQ');
    const up = rows.filter(r => r.ret_1d > 0).length;
    const w200 = rows.filter(r => isNum(r.dist200)), above = w200.filter(r => r.dist200 > 0).length;
    const dayUp = isNum(spy.ret_1d) && spy.ret_1d >= 0;
    const head = isNum(spy.ret_1d) ? `ตลาด${dayUp ? 'บวก' : 'ลบ'}: SPY ${sgn(spy.ret_1d)}${isNum(qqq.ret_1d) ? ` · QQQ ${sgn(qqq.ret_1d)}` : ''}` : 'ยังไม่มีราคาปิดล่าสุด';
    const below = isNum(spy.dist200) && spy.dist200 < 0;
    const why = !isNum(spy.dist200) ? ''
        : below ? `${dayUp ? 'แต่' : 'และ'} SPY ยังอยู่ใต้เส้นค่าเฉลี่ย 200 วัน ภาพระยะกลางจึงยังเป็นขาลง${dayUp ? ' การเด้งวันเดียวยังไม่เปลี่ยนเทรนด์' : ''}`
        : `SPY อยู่เหนือเส้นค่าเฉลี่ย 200 วัน ภาพระยะกลางยังเป็นขาขึ้น${dayUp ? '' : ' วันลบวันเดียวยังไม่เปลี่ยนเทรนด์'}`;
    const tone = r => isNum(r) ? (r >= 0 ? 'good' : 'bad') : 'neutral';
    const tiles = [
        kpiTile('SPY วันล่าสุด', sgn(spy.ret_1d), `5 วัน ${sgn(spy.ret_5d)} · 20 วัน ${sgn(spy.ret_20d)}`, tone(spy.ret_1d)),
        kpiTile('QQQ (หุ้นเทค)', sgn(qqq.ret_1d), `5 วัน ${sgn(qqq.ret_5d)} · 20 วัน ${sgn(qqq.ret_20d)}`, tone(qqq.ret_1d)),
        kpiTile('ปิดบวกวันนี้', `${up}/${rows.length}`, 'ในรายการที่ติดตาม', up * 2 >= rows.length ? 'good' : 'bad'),
        kpiTile('เหนือเส้น 200 วัน', w200.length ? `${above}/${w200.length}` : '—', 'จำนวนที่เทรนด์ระยะกลางเป็นขาขึ้น',
            w200.length ? (above * 2 >= w200.length ? 'good' : 'bad') : 'neutral', 'ราคาปิดอยู่เหนือค่าเฉลี่ย 200 วันทำการ')
    ].join('');
    const byMove = [...rows].sort((a, b) => b.ret_1d - a.ret_1d);
    const mv = r => `${esc(r.ticker)} ${sgn(r.ret_1d)}`;
    const li = (icon, cls, title, body) => `<li class="brief-item"><i class="ph-fill ${icon} ${cls}"></i><div><span class="text-slate-200 font-semibold">${title}</span> <span class="text-slate-400">${body}</span></div></li>`;
    const bullets = [
        byMove.length ? li('ph-chart-line-up', 'text-emerald-400', 'ขึ้นแรงสุด:', byMove.slice(0, 3).filter(r => r.ret_1d > 0).map(mv).join(' · ') || 'ไม่มี') : '',
        byMove.length ? li('ph-warning-circle', 'text-red-400', 'ลงแรงสุด:', byMove.slice(-3).reverse().filter(r => r.ret_1d < 0).map(mv).join(' · ') || 'ไม่มี') : '',
        (() => {  // v4.59: reports coming up, with how hard each stock moved on its last ones
            const U = upcomingEarnings(appData.analysis.tickers);
            return U.length ? li('ph-calendar-star', 'text-amber-400', 'งบใกล้ออก:', U.map(u => `${esc(u.t)} ${thaiDate(u.date)} (อีก ${u.days} วันทำการ${isNum(u.avg) ? ` · เคยขยับ ±${u.avg.toFixed(1)}%` : ''})`).join(' · ')) : '';
        })(),
        li('ph-info', 'text-amber-400', 'จำไว้:', 'สถิติหุ้นใหญ่ 15 ปี ทิศของวันนี้ทายทิศวันพรุ่งนี้ถูกแค่ราว 50% เท่ากับโยนเหรียญ อย่าไล่ราคาตามวันเดียว')
    ].join('');
    const jumps = REVIEW_JUMPS.map(([id, l]) => `<button type="button" class="jump" data-jump="${id}">${l}</button>`).join('');
    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">ตลาดวันนี้ · ข้อมูลปิดตลาด ${thaiDate(meta.asof)}</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${TONE[tone(spy.ret_1d)]}">${head}</h2>
        ${why ? `<p class="text-sm text-slate-300 mt-1 max-w-3xl">${why}</p>` : ''}
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        ${vixLine(meta.vix)}
        <ul class="mt-4 space-y-2">${bullets}</ul>
        <div class="flex flex-wrap gap-2 mt-4"><span class="text-xs text-slate-400 self-center mr-1">ไปที่:</span>${jumps}</div>
    </div>`;
}

function trendTable() {
    const rows = marketRows().sort((a, b) => (isNum(b.dist200) ? b.dist200 : -1e9) - (isNum(a.dist200) ? a.dist200 : -1e9));
    if (!rows.length) return '';
    const c = v => isNum(v) ? (v >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-500';
    const th = (l, h, al = 'right') => `<th class="text-${al} font-normal px-2 py-2" title="${esc(h)}">${l}</th>`;
    const trendLbl = d => !isNum(d) ? ['ข้อมูลไม่ถึง 200 วัน', 'text-slate-500']
        : d >= 2 ? ['ขาขึ้นชัด', 'text-emerald-400'] : d > 0 ? ['ขาขึ้นอ่อน', 'text-emerald-300']
        : d > -2 ? ['ขาลงอ่อน', 'text-amber-400'] : ['ขาลงชัด', 'text-red-400'];
    const pUp = sb => {
        if (!sb || !Array.isArray(sb.p_up_3d)) return '<span class="text-slate-500">—</span>';
        const m = Math.round((sb.p_up_3d[0] + sb.p_up_3d[1]) * 50);
        const cls = sb.thin ? 'text-slate-500' : m >= 55 ? 'text-emerald-400' : m < 50 ? 'text-red-400' : 'text-slate-300';
        return `<span class="${cls}" title="2012–2020: ${Math.round(sb.p_up_3d[0] * 100)}% · 2021–2026: ${Math.round(sb.p_up_3d[1] * 100)}%${sb.thin ? ' · ตัวอย่างน้อย' : ''}">${m}%</span>`;
    };
    const body = rows.map(r => {
        const [tl, tc] = trendLbl(r.dist200);
        return `<tr class="border-t border-slate-800 hover:bg-slate-800/40">
            <td class="py-2 px-2 font-bold text-white sticky left-0 z-10 bg-slate-900">${esc(r.ticker)}</td>
            <td class="text-right px-2 font-mono ${c(r.ret_1d)}">${sgn(r.ret_1d)}</td>
            <td class="text-right px-2 font-mono ${c(r.ret_5d)}">${sgn(r.ret_5d)}</td>
            <td class="text-right px-2 font-mono ${c(r.ret_20d)}">${sgn(r.ret_20d)}</td>
            <td class="text-right px-2 font-mono ${c(r.dist200)}">${isNum(r.dist200) ? (r.dist200 >= 0 ? '+' : '') + r.dist200.toFixed(1) : '—'}</td>
            <td class="text-left px-2 ${tc} whitespace-nowrap">${tl}</td>
            <td class="text-right px-2 font-mono">${isNum(r.rsi) ? Math.round(r.rsi) : '—'}</td>
            <td class="text-right px-2 font-mono">${pUp(r.sb)}</td></tr>`;
    }).join('');
    return `<div class="section-h"><i class="ph-fill ph-chart-line-up text-blue-400"></i> เทรนด์รายตัว</div>
        <p class="text-xs text-slate-400 mb-3">เรียงจากเทรนด์แข็งสุดไปอ่อนสุด วัดจากระยะห่างเส้น 200 วัน (หน่วย ATR = ความแกว่งปกติต่อวัน) ชี้หัวตารางเพื่อดูความหมาย</p>
        <div class="overflow-x-auto"><table class="w-full text-sm whitespace-nowrap"><thead class="text-xs text-slate-400"><tr>
            <th class="text-left font-normal px-2 py-2 sticky left-0 z-10 bg-slate-900">หุ้น</th>${th('1 วัน', 'ผลตอบแทน 1 วันทำการ')}${th('5 วัน', 'ผลตอบแทน 5 วันทำการ')}${th('20 วัน', 'ผลตอบแทน 20 วันทำการ')}
            ${th('ห่างเส้น 200 วัน', 'ระยะจากค่าเฉลี่ย 200 วัน หน่วย ATR บวก = อยู่เหนือเส้น')}${th('เทรนด์', 'ขาขึ้น/ขาลงระยะกลาง จากระยะห่างเส้น 200 วัน', 'left')}
            ${th('RSI', 'RSI 14 วัน: ≤30 ขายมากเกิน, ≥70 ซื้อมากเกิน')}${th('ฐาน 15 ปี', 'หุ้นใหญ่ที่อยู่ในสภาพเดียวกัน (เทรนด์ + RSI) ราคาขึ้นใน 3 วันกี่ % ของครั้ง (เฉลี่ยสองช่วงเวลา) ไม่ใช่คำทำนาย')}
        </tr></thead><tbody>${body}</tbody></table></div>`;
}

// v4.26: the Long-term Research tab: what ~100 years of data say, in one sentence, before the pattern table.
function researchBrief(R) {
    if (!R || !Array.isArray(R.tests)) return '';
    const c = R.verdict_counts || {}, yr = String(R.split || '').slice(0, 4), n = R.tests_count || R.tests.length;
    const surv = R.tests.filter(t => t.verdict === 'survived');
    const mkt = surv.find(t => t.id === 'prem_mkt');
    const head = !surv.length ? `จาก ${n} รูปแบบที่ทดสอบ ยังไม่มีอันไหนผ่านการทดสอบหลังปี ${yr}`
        : surv.length === 1 && mkt ? `จาก ${n} รูปแบบที่ทดสอบ มีแค่ 1 อย่างที่ยังได้ผล: หุ้นทั้งตลาดชนะดอกเบี้ยพันธบัตรระยะสั้นในระยะยาว`
        : `จาก ${n} รูปแบบที่ทดสอบ มี ${surv.length} แบบที่ยังได้ผลหลังปี ${yr}`;
    const why = mkt ? 'นี่คือเหตุผลที่การถือกองทุนดัชนียาวๆ ชนะเทคนิคจับจังหวะส่วนใหญ่ รูปแบบที่ดังในอดีตหลายตัวอ่อนลงหรือหายไปหลังมีคนรู้'
        : 'รูปแบบที่ดังในอดีตหลายตัวอ่อนลงหรือหายไปหลังมีคนรู้';
    const tiles = [
        kpiTile('ยังได้ผล', `${c.survived || 0}`, `เจอในข้อมูลเก่า และยังได้ผลหลังปี ${yr}`, (c.survived || 0) ? 'good' : 'neutral'),
        kpiTile('อ่อนลง', `${c.weakened || 0}`, 'ทิศเดิม แต่แยกจากดวงไม่ได้แล้ว', (c.weakened || 0) ? 'warn' : 'neutral'),
        kpiTile('หายไป', `${c.failed || 0}`, 'เคยได้ผล แต่ตอนนี้กลับทิศ', (c.failed || 0) ? 'bad' : 'neutral'),
        kpiTile('ไม่เคยได้ผลจริง', `${c.none || 0}`, 'ไม่เด่นพอจะแยกจากดวงตั้งแต่แรก')
    ].join('');
    const li = (icon, cls, title, body) => `<li class="brief-item"><i class="ph-fill ${icon} ${cls}"></i><div><span class="text-slate-200 font-semibold">${title}</span> <span class="text-slate-400">${body}</span></div></li>`;
    const pct = x => isNum(x) ? (x > 0 ? '+' : '') + x.toFixed(2) + '%' : '—';
    const onNow = R.tests.filter(t => (t.today_on === true || (Array.isArray(t.today_top) && t.today_top.length)) && (t.verdict !== 'none' || t.holdout_only));
    const bullets = [
        mkt ? li('ph-check-circle', 'text-emerald-400', 'ที่ยังได้ผล:', `ส่วนเกินของหุ้นทั้งตลาดเหนือดอกเบี้ย เฉลี่ย ${pct((mkt.holdout || {}).diff)} ต่อเดือนหลังปี ${yr} และ ${pct((mkt.last10y || {}).diff)} ใน 10 ปีล่าสุด`) : '',
        li('ph-lightning', 'text-blue-400', 'สัญญาณที่เปิดวันนี้:', onNow.length ? onNow.map(t => esc(t.name) + (t.holdout_only ? ' (เพิ่งเห็นหลังปี ' + yr + ' ยังนับไม่ได้)' : t.verdict === 'weakened' ? ' (อ่อนลงแล้ว)' : '')).join(' · ') : 'ไม่มีสัญญาณที่ผ่านเกณฑ์เปิดอยู่'),
        li('ph-info', 'text-amber-400', 'อ่านอย่างไร:', 'ผลนี้เป็นระดับดัชนีและ factor ไม่ใช่สัญญาณซื้อขายรายหุ้น ไม่รวมค่าธรรมเนียมและภาษี')
    ].join('');
    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">วิจัยระยะยาว · ข้อมูลถึง ${thaiDate(R.asof)} · อัปเดตเดือนละครั้ง</div>
        <h2 class="text-xl lg:text-2xl font-bold mt-1 ${surv.length ? 'text-emerald-400' : 'text-amber-400'}">${head}</h2>
        <p class="text-sm text-slate-300 mt-1 max-w-3xl">${why}</p>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        <ul class="mt-4 space-y-2">${bullets}</ul>
    </div>`;
}

// v4.31: one ranked board of everything tracked against SPY, so "what is beating SPY" has one answer.
function leaderboard() {
    const lv = (appData.portfolio && appData.portfolio.live) || {};
    const fw = appData.forward || {}, fs = fw.summary || {}, fp = fw.plans || {};
    const days = (a, b) => a && b ? Math.max(1, Math.round((new Date(b) - new Date(a)) / 864e5 * 5 / 7)) : null;
    const rows = [];
    [['ai', 'AI ทั้งพอร์ต (long + short)'], ['ai_long', 'AI เฉพาะ call ขาขึ้น'], ['ai_short', 'AI เฉพาะ call ขาลง'],
     ['rules', 'กฎพื้นฐาน SMA/RSI'], ['always_bull', 'ซื้อทุกตัวในวันเดียวกับ AI']].forEach(([k, name]) => {
        const x = lv[k];
        if (x && isNum(x.total_return_pct) && isNum(x.benchmark_return_pct))
            rows.push({ name, kind: 'สั้น 3 วัน', from: x.from, d: days(x.from, x.to), vs: x.total_return_pct - x.benchmark_return_pct, ret: x.total_return_pct });
    });
    Object.entries(fs).forEach(([k, s]) => {
        if (k === 'SPY' || !isNum(s.vs_spy_pct)) return;
        rows.push({ name: (fp[k] && fp[k].desc) || k, kind: 'ระยะยาว', from: s.from, d: s.days, vs: s.vs_spy_pct, ret: s.return_pct,
                    band: luckBand((fp[k] || {}).te_pct, s.days) });
    });
    if (!rows.length) return '';
    rows.sort((a, b) => b.vs - a.vs);
    const beat = rows.filter(r => r.vs > 0).length;
    const body = rows.map((r, i) => `<tr class="border-t border-slate-800">
        <td class="py-2 pr-2 text-slate-500 font-mono">${i + 1}</td>
        <td class="py-2 pr-3 text-slate-200 whitespace-normal min-w-[180px]">${esc(r.name)}</td>
        <td class="pr-3 text-xs text-slate-400 whitespace-nowrap">${r.kind}</td>
        <td class="pr-3 text-right font-mono ${r.ret >= 0 ? 'text-emerald-400' : 'text-red-400'}">${sgn(r.ret)}</td>
        <td class="pr-3 text-right font-mono font-bold ${r.vs >= 0 ? 'text-emerald-400' : 'text-red-400'}">${sgn(r.vs)}</td>
        <td class="text-right text-xs whitespace-nowrap ${(isNum(r.band) ? Math.abs(r.vs) > r.band : r.d >= 120) ? 'text-slate-300' : 'text-slate-500'}">${r.d ?? '—'} วัน${isNum(r.band)
            ? (Math.abs(r.vs) > r.band ? ' · เกินระดับโชคแล้ว' : ` · โชคแกว่งได้ ±${r.band.toFixed(1)}%`) : r.d < 120 ? ' · ยังเร็วไป' : ''}</td></tr>`).join('');
    return `<div class="section-h"><i class="ph-fill ph-list-numbers text-amber-400"></i> ตารางชนะ SPY: ทุกวิธีที่ระบบติดตาม</div>
        <p class="text-xs text-slate-400 mb-3">ตอนนี้ ${beat} จาก ${rows.length} วิธีนำ SPY ช่วงเดียวกัน · เรียงจากนำมากไปน้อย · ต่ำกว่า ~120 วันทำการ (ราว 6 เดือน) ผลยังเป็นดวงเป็นส่วนใหญ่ อย่าเพิ่งสรุป · แผนระยะยาวดูคอลัมน์สุดท้าย: ผลต่างต้องเกินช่วงที่โชคแกว่งได้ก่อนจึงจะเริ่มมีความหมาย</p>
        <div class="overflow-x-auto"><table class="w-full text-sm"><thead class="text-xs text-slate-400"><tr>
            <th class="text-left font-normal pr-2">#</th><th class="text-left font-normal pr-3">วิธี</th><th class="text-left font-normal pr-3">แบบ</th>
            <th class="text-right font-normal pr-3" title="ผลตอบแทนรวมตั้งแต่เริ่ม หักค่าธรรมเนียมแล้ว">ผลตอบแทน</th>
            <th class="text-right font-normal pr-3" title="ผลตอบแทนลบ SPY ช่วงเดียวกัน">เทียบ SPY</th><th class="text-right font-normal" title="จำนวนวันทำการที่ติดตามมา">ติดตามมา</th>
        </tr></thead><tbody>${body}</tbody></table></div>`;
}

// v4.63: the current run of same-direction misses on one ticker (resolved calls only, newest first). The pipeline
// feeds the AI the same count (ticker_recent.miss_streak) so it must bring new evidence before repeating the call.
const STREAK_BIAS = { bull: 'ขึ้น', bear: 'ลง', neutral: 'ยืนดู' };
function missStreak(H, t) {
    const done = (Array.isArray(H) ? H : []).filter(r => r.ticker === t && (r.outcome === 'hit' || r.outcome === 'miss'))
        .sort((a, b) => b.date.localeCompare(a.date));
    let n = 0;
    for (const r of done) { if (r.outcome !== 'miss' || r.bias !== done[0].bias) break; n++; }
    return n ? { bias: done[0].bias, n, label: STREAK_BIAS[done[0].bias] || done[0].bias } : null;
}

// v4.38: the AI's last calls on this ticker, with what happened, so its record here is visible, not just a rate.
function tickerCalls(t, n = 8) {
    const H = (Array.isArray(appData.history) ? appData.history : []).filter(r => r.ticker === t).sort((a, b) => b.date.localeCompare(a.date)).slice(0, n);
    if (!H.length) return '';
    const BI = { bull: ['ขึ้น', 'text-emerald-400'], bear: ['ลง', 'text-red-400'], neutral: ['ยืนดู', 'text-slate-300'] };
    const rows = H.map(r => {
        const [b, bc] = BI[r.bias] || [esc(r.bias || '—'), 'text-slate-400'];
        const ret = isNum(r.outcome_close) && isNum(r.entry_close) ? (r.outcome_close / r.entry_close - 1) * 100 : null;
        const res = r.outcome == null ? '<span class="text-slate-500">รอผล</span>'
            : r.outcome === 'n/a' ? '<span class="text-slate-500">n/a</span>'
            : r.bias === 'neutral' ? `<span class="text-slate-400">${r.outcome === 'hit' ? 'อยู่ในกรอบ' : 'ขยับเกินกรอบ'}</span>`
            : r.outcome === 'hit' ? '<span class="text-emerald-400">ถูก</span>' : '<span class="text-red-400">ผิด</span>';
        const guard = r.guard ? ' <i class="ph-fill ph-shield-check text-sky-400" title="AI เสนอขาลง ระบบปรับเป็นยืนดู"></i>' : '';
        return `<tr class="border-t border-slate-800"><td class="py-1.5 pr-3 font-mono text-slate-400">${esc(thaiDate(r.date))}</td>
            <td class="pr-3 ${bc}">${b}${guard}</td><td class="pr-3 text-right font-mono text-slate-400">${isNum(r.confidence) ? r.confidence + '%' : '—'}</td>
            <td class="pr-3 text-right font-mono ${isNum(ret) ? (ret >= 0 ? 'text-emerald-400' : 'text-red-400') : 'text-slate-500'}">${isNum(ret) ? sgn(ret) : '—'}</td><td>${res}</td></tr>`;
    }).join('');
    return `<div class="card p-5 lg:p-6"><h3 class="section-h"><i class="ph-fill ph-clock-counter-clockwise text-amber-400"></i> AI เคยทาย ${esc(t)} อย่างไร</h3>
        <p class="text-xs text-slate-400 mb-3">${H.length} ครั้งล่าสุด · ราคาเปลี่ยน = จากวันที่ทายถึงวันครบกำหนด</p>
        ${(() => { const ms = missStreak(appData.history, t); if (!ms || ms.n < 3) return '';
            return `<p class="text-xs text-amber-300 mb-3"><i class="ph-fill ph-warning mr-1"></i>ทาย${esc(ms.label)}พลาดติดกัน ${ms.n} ครั้งล่าสุด · ตั้งแต่ v4.63 AI เห็นสถิตินี้ก่อนทาย และต้องมีหลักฐานใหม่ถ้าจะทายทิศเดิมซ้ำ</p>`; })()}
        ${(() => { const st = viewStability(appData.history, t); if (!st) return '';
            const often = st.changes * 2 > st.gaps;
            return `<p class="text-xs ${often ? 'text-amber-300' : 'text-slate-400'} mb-3">เปลี่ยนมุมมอง ${st.changes} ครั้งใน ${st.n} รอบล่าสุด${often ? ' · เปลี่ยนบ่อย มุมมองรายวันของตัวนี้จึงควรให้น้ำหนักน้อย' : ''}</p>`; })()}
        <div class="overflow-x-auto"><table class="w-full text-sm whitespace-nowrap"><thead class="text-xs text-slate-400"><tr>
            <th class="text-left font-normal pr-3">วันที่</th><th class="text-left font-normal pr-3">ทาย</th><th class="text-right font-normal pr-3">มั่นใจ</th>
            <th class="text-right font-normal pr-3">ราคาเปลี่ยน</th><th class="text-left font-normal">ผล</th></tr></thead><tbody>${rows}</tbody></table></div></div>`;
}

// v4.55: did each change to the AI's instructions help? Resolved calls grouped by prompt_version.
function versionStats(history) {
    const G = {};
    (Array.isArray(history) ? history : []).forEach(r => {
        if (!r.prompt_version || r.outcome == null || r.outcome === 'n/a') return;
        const v = String(r.prompt_version).replace(/-.*$/, ''), g = G[v] = G[v] || { v, n: 0, neutral: 0, dir: 0, hits: 0, rets: [] };
        g.n++;
        if (r.bias === 'neutral') { g.neutral++; return; }
        if (r.bias !== 'bull' && r.bias !== 'bear') return;
        g.dir++; if (r.outcome === 'hit') g.hits++;
        if (isNum(r.outcome_close) && isNum(r.entry_close) && r.entry_close) g.rets.push((r.outcome_close / r.entry_close - 1) * 100 * (r.bias === 'bear' ? -1 : 1));
    });
    const key = v => v.replace(/^v/, '').split('.').map(Number);
    return Object.values(G).sort((a, b) => { const x = key(a.v), y = key(b.v); return (x[0] - y[0]) || ((x[1] || 0) - (y[1] || 0)); })
        .map(g => ({ v: g.v, n: g.n, neutralShare: g.neutral / g.n, dir: g.dir, rate: g.dir ? g.hits / g.dir : null, avg: g.rets.length ? g.rets.reduce((a, b) => a + b, 0) / g.rets.length : null }));
}
function versionTable(history) {
    const S = versionStats(history);
    if (S.length < 2) return '';
    const rows = S.map(s => `<tr class="border-t border-slate-800"><td class="py-1.5 pr-3 font-mono text-slate-300">${esc(s.v)}</td>
        <td class="pr-3 text-right font-mono">${s.n}</td><td class="pr-3 text-right font-mono">${Math.round(s.neutralShare * 100)}%</td>
        <td class="pr-3 text-right font-mono">${s.dir ? `${pctTxt(s.rate)} <span class="text-slate-500">(${s.dir})</span>` : '—'}</td>
        <td class="text-right font-mono ${!isNum(s.avg) ? 'text-slate-500' : s.avg >= 0 ? 'text-emerald-400' : 'text-red-400'}">${isNum(s.avg) ? sgn(s.avg) : '—'}${s.dir && s.dir < 20 ? ' <span class="text-slate-500">· น้อยเกินสรุป</span>' : ''}</td></tr>`).join('');
    return `<h3 class="section-h"><i class="ph-fill ph-list-numbers text-blue-400"></i> ผลตามรุ่นคำสั่ง AI</h3>
        <p class="text-xs text-slate-400 mb-3">ทุกครั้งที่ปรับคำสั่ง (prompt) ระบบบันทึกรุ่นไว้ ตารางนี้ดูว่าการปรับแต่ละครั้งช่วยจริงไหม นับเฉพาะ call ที่ครบกำหนดแล้ว</p>
        <div class="overflow-x-auto"><table class="w-full text-sm whitespace-nowrap"><thead class="text-xs text-slate-400"><tr>
            <th class="text-left font-normal pr-3">รุ่น</th><th class="text-right font-normal pr-3">ครบกำหนด</th><th class="text-right font-normal pr-3">ยืนดู</th>
            <th class="text-right font-normal pr-3">ทายทิศถูก (ครั้ง)</th><th class="text-right font-normal">ได้เสียเฉลี่ยต่อ call</th></tr></thead><tbody>${rows}</tbody></table></div>`;
}

// v4.56: the VIX (expected S&P 500 swing over the next 30 days, annualised) against its own last year.
// v4.61: the last 5 trading days in one place: SPY, the biggest movers, and the AI calls that came due
function weekRecap(H, P, asof) {
    const days = Object.keys(P || {}).filter(d => d <= asof).sort();
    if (days.length < 6) return null;
    const wk = days.slice(-5), base = days[days.length - 6], last = wk[4];
    const ret = t => { const a = P[base] && P[base][t], b = P[last] && P[last][t]; return a && b && a[1] ? (b[1] / a[1] - 1) * 100 : null; };
    const movers = Object.keys(P[last] || {}).map(t => ({ t, r: ret(t) })).filter(m => isNum(m.r)).sort((a, b) => b.r - a.r);
    const due = (H || []).filter(r => (r.outcome === 'hit' || r.outcome === 'miss') && r.outcome_date >= wk[0] && r.outcome_date <= last);
    const dir = r => r.bias === 'bull' ? 1 : r.bias === 'bear' ? -1 : 0;
    const scored = due.filter(r => dir(r) && isNum(r.ret_pct)).map(r => Object.assign({}, r, { s: dir(r) * r.ret_pct })).sort((a, b) => b.s - a.s);
    const by = k => { const x = due.filter(r => r.bias === k); return { n: x.length, hits: x.filter(r => r.outcome === 'hit').length }; };
    return { from: wk[0], to: last, spy: ret('SPY'), movers, n: due.length, hits: due.filter(r => r.outcome === 'hit').length,
        bull: by('bull'), bear: by('bear'), neutral: by('neutral'),
        best: scored[0] || null, worst: scored.length > 1 ? scored[scored.length - 1] : null };
}
function weekRecapCard() {
    const meta = appData.analysis && appData.analysis.meta;
    const w = meta && weekRecap(appData.history, appData.prices, meta.asof);
    if (!w) return '';
    const mv = m => `${esc(m.t)} ${sgn(m.r)}`;
    const up = w.movers.filter(m => m.r > 0).slice(0, 3), dn = w.movers.filter(m => m.r < 0).slice(-3).reverse();
    const rate = w.n ? w.hits / w.n : null;
    const split = ['bull', 'bear', 'neutral'].filter(k => w[k].n).map(k => `${BIAS_TH[k]} ${w[k].hits}/${w[k].n}`).join(' · ');
    const call = r => `${esc(r.ticker)} ทาย${BIAS_TH[r.bias]} (${thaiDate(r.date)}) ราคาไป ${sgn(r.ret_pct)} ${r.outcome === 'hit' ? 'ถูก' : 'พลาด'}`;
    const tiles = [
        kpiTile('SPY 5 วันทำการ', sgn(w.spy), `${thaiDate(w.from)} ถึง ${thaiDate(w.to)}`, isNum(w.spy) ? (w.spy >= 0 ? 'good' : 'bad') : 'neutral'),
        kpiTile('AI ทายถูก (ครบกำหนดในช่วงนี้)', w.n ? `${w.hits}/${w.n}` : '—', w.n ? `${pctTxt(rate)}${split ? ` · ${split}` : ''}` : 'ยังไม่มี call ครบกำหนด',
            rate === null ? 'neutral' : rate >= 0.5 ? 'good' : 'bad', 'นับ call ที่ครบกำหนดภายใน 5 วันทำการล่าสุด')
    ].join('');
    const li = (icon, cls, title, body) => `<li class="brief-item"><i class="ph-fill ${icon} ${cls}"></i><div><span class="text-slate-200 font-semibold">${title}</span> <span class="text-slate-400">${body}</span></div></li>`;
    const items = [
        li('ph-chart-line-up', 'text-emerald-400', 'ขึ้นแรงสุด:', up.map(mv).join(' · ') || 'ไม่มี'),
        li('ph-warning-circle', 'text-red-400', 'ลงแรงสุด:', dn.map(mv).join(' · ') || 'ไม่มี'),
        w.best ? li('ph-target', 'text-emerald-400', 'call ที่ได้ผลดีสุด:', call(w.best)) : '',
        w.worst ? li('ph-target', 'text-red-400', 'call ที่พลาดแรงสุด:', call(w.worst)) : '',
        w.n ? li('ph-info', 'text-amber-400', 'อย่าเพิ่งสรุป:', 'call ในสัปดาห์เดียวกันมักถูกหรือผิดไปพร้อมกันตามทิศตลาด จึงเท่ากับมีตัวอย่างอิสระแค่ไม่กี่ตัว ใช้สรุปฝีมือไม่ได้ ดูผลรวมที่แท็บผลงาน') : ''
    ].join('');
    return `<div class="section-h"><i class="ph-fill ph-clock-counter-clockwise text-sky-400"></i> สรุป 5 วันทำการล่าสุด</div>
        <div class="grid grid-cols-1 sm:grid-cols-2 gap-3 mt-3">${tiles}</div>
        <ul class="mt-4 space-y-2">${items}</ul>`;
}

// v4.59: earnings due within maxDays trading days, soonest first
function upcomingEarnings(T, maxDays = 10) {
    return Object.entries(T || {}).map(([t, d]) => ({ t, e: (d && d.events) || {} }))
        .filter(x => x.e.earnings_date && isNum(x.e.trading_days_to_earnings) && x.e.trading_days_to_earnings >= 0 && x.e.trading_days_to_earnings <= maxDays)
        .map(x => ({ t: x.t, date: x.e.earnings_date, days: x.e.trading_days_to_earnings, avg: x.e.earnings_moves ? x.e.earnings_moves.avg_abs_move_pct : null }))
        .sort((a, b) => a.days - b.days || a.t.localeCompare(b.t));
}

// v4.58: how hard the stock moved on the first day after its last reports, vs an ordinary day
function earnMoves(m) {
    if (!m || !m.n || !isNum(m.avg_abs_move_pct)) return null;
    const x = isNum(m.typical_day_pct) && m.typical_day_pct > 0 ? m.avg_abs_move_pct / m.typical_day_pct : null;
    const html = `<i class="ph-fill ph-calendar-star"></i> งบ ${m.n} ครั้งก่อน: วันแรกขยับเฉลี่ย ±${m.avg_abs_move_pct.toFixed(1)}%`
        + (x ? ` (${x.toFixed(1)} เท่าของวันปกติ ±${m.typical_day_pct.toFixed(1)}%)` : '') + ` · ขึ้น ${m.up}/${m.n} ครั้ง`;
    const title = (m.moves || []).map(v => `${v.date}: ${v.move_pct > 0 ? '+' : ''}${v.move_pct.toFixed(1)}%${isNum(v.surprise_pct) ? ` (กำไรต่างจากคาด ${v.surprise_pct > 0 ? '+' : ''}${v.surprise_pct}%)` : ''}`).join('\n');
    return { html, cls: x && x >= 2 ? 'text-amber-300' : 'text-slate-300', title, ratio: x };
}

function vixLine(v) {
    if (!v || !isNum(v.close)) return '';
    const B = { calm: ['สงบ', 'text-emerald-400'], normal: ['ปกติ', 'text-slate-200'], elevated: ['ตึงเครียด', 'text-amber-300'], stress: ['ตื่นตระหนก', 'text-red-400'] };
    const [b, c] = B[v.band] || ['—', 'text-slate-300'];
    const day = isNum(v.close) ? v.close / Math.sqrt(252) : null;
    return `<p class="text-sm text-slate-300 mt-4"><i class="ph-fill ph-heartbeat text-amber-400 mr-1"></i>ดัชนีความกลัว VIX <b class="${c}">${v.close.toFixed(1)} (${b})</b>${isNum(v.chg_1d_pct) ? ` ${sgn(v.chg_1d_pct)} วันนี้` : ''}
        ${isNum(v.pct_rank_1y) ? ` · สูงกว่า ${Math.round(v.pct_rank_1y * 100)}% ของวันในรอบปี` : ''}${isNum(day) ? ` · ตลาดคาดว่า S&P 500 แกว่งวันละประมาณ ±${day.toFixed(1)}%` : ''}</p>`;
}

// v4.51: how often the daily view on one ticker changed over its last n runs.
function viewStability(history, t, n = 20) {
    const H = (Array.isArray(history) ? history : []).filter(r => r.ticker === t && r.bias).sort((a, b) => a.date.localeCompare(b.date)).slice(-n);
    if (H.length < 5) return null;
    let changes = 0;
    for (let i = 1; i < H.length; i++) if (H[i].bias !== H[i - 1].bias) changes++;
    return { n: H.length, gaps: H.length - 1, changes };
}

// v4.40: the Financials tab opens with a Thai summary of the company's own statements (data/fundamentals.json,
// weekly), before the English TradingView widgets. Loaded only when the tab is opened.
let fundDoc;  // undefined = not loaded, null = unavailable
function renderFundBrief() {
    const o = $('#fund-brief');
    if (!o) return;
    if (fundDoc === undefined) {
        fundDoc = null;
        fetchJsonSafe('data/fundamentals.json', false).then(d => { fundDoc = d || null; renderFundBrief(); });
        return;
    }
    o.innerHTML = fundBrief(cur);
}
function fundBrief(t) {
    const F = fundDoc && fundDoc.tickers && fundDoc.tickers[t];
    if (!F) return '';
    if (F.quote_type !== 'EQUITY') return `<div class="card brief p-5"><div class="eyebrow">สรุปงบการเงิน · ${esc(t)}</div>
        <h2 class="text-lg font-bold mt-1 text-slate-200">${esc(t)} เป็นกองทุน (ETF) ไม่มีงบการเงินของตัวเอง</h2>
        <p class="text-sm text-slate-400 mt-1">ดูมูลค่าตลาดรวมเทียบพันธบัตรได้ในแท็บมูลค่า (VI)</p></div>`;
    const fx = isNum(F.fx_to_trading) ? F.fx_to_trading : 1, cy = esc(F.currency || 'USD');
    const big = v => { if (!isNum(v)) return '—'; const a = Math.abs(v * fx); const s = v < 0 ? '−' : ''; return a >= 1e12 ? `${s}${(a / 1e12).toFixed(2)} ล้านล้าน` : a >= 1e9 ? `${s}${(a / 1e9).toFixed(1)} พันล้าน` : `${s}${(a / 1e6).toFixed(0)} ล้าน`; };
    const R = F.revenue || [], N = F.net_income || [], C = F.fcf || [], S = F.sbc || [], Y = F.years || [], SH = F.shares_hist || [];
    const g1 = isNum(R[0]) && isNum(R[1]) && R[1] > 0 ? (R[0] / R[1] - 1) * 100 : null;
    const k = Math.min(R.length, 4) - 1;
    const g3 = k >= 2 && isNum(R[0]) && isNum(R[k]) && R[k] > 0 ? ((R[0] / R[k]) ** (1 / k) - 1) * 100 : null;
    const margin = isNum(N[0]) && isNum(R[0]) && R[0] ? N[0] / R[0] * 100 : null;
    const fcfAdj = isNum(C[0]) ? C[0] - (isNum(S[0]) ? S[0] : 0) : null;
    const netCash = isNum(F.cash) && isNum(F.debt) ? F.cash - F.debt : null;
    const j = SH.map((v, i) => [v, i]).filter(([v]) => isNum(v)).pop();
    const shChg = isNum(SH[0]) && j && j[1] > 0 ? (SH[0] / j[0] - 1) * 100 : null;
    const pct = v => isNum(v) ? (Math.abs(v) < 0.05 ? '0.0%' : (v > 0 ? '+' : '') + v.toFixed(1) + '%') : '—';
    const noRev = !(isNum(R[0]) && R[0] > 0);
    const tiles = [
        kpiTile('รายได้โต (ปีล่าสุด)', noRev ? 'ยังไม่มี' : pct(g1), noRev ? 'ยังไม่มีรายได้จากธุรกิจ' : g3 != null ? `เฉลี่ย ${k} ปี ${pct(g3)} ต่อปี` : '', isNum(g1) ? (g1 >= 0 ? 'good' : 'bad') : 'neutral'),
        kpiTile('อัตรากำไรสุทธิ', isNum(margin) ? margin.toFixed(1) + '%' : '—', isNum(margin) && margin > 60 ? `กำไร ${big(N[0])} ${cy} · สูงผิดปกติ อาจรวมกำไรพิเศษครั้งเดียว` : `${isNum(N[0]) && N[0] < 0 ? 'ขาดทุน' : 'กำไร'} ${big(N[0])} ${cy}`, isNum(margin) ? (margin >= 10 ? 'good' : margin < 0 ? 'bad' : 'neutral') : 'neutral', 'กำไรสุทธิ ÷ รายได้ ปีล่าสุด'),
        kpiTile('เงินสดอิสระ', big(fcfAdj), `${cy} · หลังหักหุ้นพนักงาน`, isNum(fcfAdj) ? (fcfAdj > 0 ? 'good' : 'bad') : 'neutral', 'กระแสเงินสดอิสระ ลบค่าตอบแทนพนักงานที่จ่ายเป็นหุ้น (ต้นทุนจริงของผู้ถือหุ้น)'),
        kpiTile(isNum(netCash) && netCash < 0 ? 'หนี้สุทธิ' : 'เงินสดสุทธิ', big(isNum(netCash) ? Math.abs(netCash) : null), cy, isNum(netCash) ? (netCash >= 0 ? 'good' : 'warn') : 'neutral', 'เงินสด ลบ หนี้สินที่มีดอกเบี้ย')
    ].join('');
    const pill = (h, cls = 'text-slate-300', ti = '') => `<span class="pill ${cls}"${ti ? ` title="${esc(ti)}"` : ''}>${h}</span>`;
    const pills = [
        isNum(shChg) ? pill(`จำนวนหุ้น ${j[1]} ปี: ${pct(shChg)} ${shChg < -0.5 ? '(ซื้อหุ้นคืน)' : shChg > 0.5 ? '(หุ้นถูกเจือจาง)' : ''}`, shChg > 2 ? 'text-amber-300' : 'text-slate-300', 'จำนวนหุ้นลดลง = ส่วนแบ่งของผู้ถือหุ้นแต่ละคนเพิ่มขึ้น') : '',
        isNum(F.beta) ? pill(`Beta ${F.beta.toFixed(2)}`, 'text-slate-300', 'ความแกว่งเทียบตลาด: 1 = เท่าตลาด') : '',
        Y[0] ? pill(`งบปีล่าสุด ${esc(Y[0])}`) : ''
    ].join('');
    const neg = [noRev ? 'ยังไม่มีรายได้' : '', isNum(N[0]) && N[0] < 0 ? 'ยังขาดทุน' : '', isNum(fcfAdj) && fcfAdj < 0 ? 'เงินสดอิสระติดลบ' : '', isNum(g1) && g1 < 0 ? 'รายได้หด' : ''].filter(Boolean);
    const head = neg.length ? `${esc(F.name || t)}: ${neg.join(' · ')}` : `${esc(F.name || t)}: มีกำไรและเงินสดเป็นบวก`;
    return `<div class="card brief p-5 lg:p-6">
        <div class="eyebrow">สรุปงบการเงิน · ${esc(t)} · ข้อมูล ${esc(thaiDate((fundDoc.fetched_at || '').slice(0, 10)))}</div>
        <h2 class="text-xl font-bold mt-1 ${neg.length ? 'text-amber-400' : 'text-emerald-400'}">${head}</h2>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3 mt-4">${tiles}</div>
        <div class="flex flex-wrap gap-2 mt-4">${pills}</div>
        <p class="text-[11px] text-slate-500 mt-3">หน่วยเงินเป็น ${cy} · กราฟและตารางด้านล่างมาจาก TradingView (ภาษาอังกฤษ)</p></div>`;
}

// v4.41: how far SPY is below its high, against its own history since 1993 (data/spy_monthly.json).
let ddDoc;  // undefined = not loaded, null = unavailable
function drawdownStats(R) {
    const lv = [1]; R.forEach(r => lv.push(lv[lv.length - 1] * (1 + r / 100)));
    let pk = 0; const dd = lv.map(v => { pk = Math.max(pk, v); return v / pk - 1; });
    const n = lv.length, share = th => dd.filter(x => x <= -th).length / n;
    const fwd = th => { const s = []; for (let i = 0; i + 12 < n; i++) if (dd[i] <= -th) s.push(lv[i + 12] / lv[i] - 1); return s.length ? { n: s.length, avg: s.reduce((a, b) => a + b, 0) / s.length * 100, up: s.filter(x => x > 0).length / s.length } : null; };
    // annual growth if the k best months had been spent in cash (0%), and where the best 10 months started
    const m = R.length, cagr = x => (Math.pow(x.reduce((v, r) => v * (1 + r / 100), 1), 12 / m) - 1) * 100;
    const best = R.map((r, i) => i).sort((a, b) => R[b] - R[a]), miss = k => { const s = new Set(best.slice(0, k)); return cagr(R.map((r, i) => s.has(i) ? 0 : r)); };
    const top10 = best.slice(0, 10), inFall = top10.filter(i => dd[i] <= -0.1).length;
    return { worst: Math.min(...dd) * 100, s10: share(0.1), s20: share(0.2), s30: share(0.3), all: fwd(-1), f10: fwd(0.1), f20: fwd(0.2),
        cagr: m ? cagr(R) : null, miss10: m >= 10 ? miss(10) : null, bestInFall: inFall, bestN: top10.length };
}
function renderDrawdown() {
    const o = $('#review-dd');
    if (!o) return;
    if (ddDoc === undefined) {
        ddDoc = null;
        fetchJsonSafe('data/spy_monthly.json', false).then(d => { ddDoc = d && Array.isArray(d.monthly_ret_pct) ? d : null; renderDrawdown(); });
        o.classList.add('hidden');
        return;
    }
    const f = featuresFor('SPY'), cur = f.pct_from_high;
    if (!ddDoc || !isNum(cur)) { o.classList.add('hidden'); return; }
    const s = drawdownStats(ddDoc.monthly_ret_pct), p = x => Math.round(x * 100) + '%';
    const band = cur > -5 ? ['ใกล้จุดสูงสุด', 'good'] : cur > -10 ? ['ย่อตัวปกติ', 'neutral'] : cur > -20 ? ['ปรับฐาน (ลง 10–20%)', 'warn'] : ['ตลาดหมี (ลงเกิน 20%)', 'bad'];
    o.classList.remove('hidden');
    o.innerHTML = `<div class="section-h"><i class="ph-fill ph-chart-line-up text-amber-400"></i> SPY ห่างจุดสูงสุดเท่าไร</div>
        <p class="text-xs text-slate-400 mb-3">เทียบกับประวัติ SPY รวมปันผล ${esc(ddDoc.from)} ถึง ${esc(ddDoc.to)} (รายเดือน)</p>
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3">
            ${kpiTile('ตอนนี้ต่ำกว่าจุดสูงสุด', `${cur.toFixed(1)}%`, `${band[0]} · เทียบจุดสูงสุด ${f.range_days || 252} วัน`, band[1])}
            ${kpiTile('เวลาที่ลงเกิน 10%', p(s.s10), 'ของทุกเดือนในอดีต', 'neutral')}
            ${kpiTile('เวลาที่ลงเกิน 20%', p(s.s20), `เกิน 30%: ${p(s.s30)}`, 'neutral')}
            ${kpiTile('ลงลึกสุดในอดีต', `${s.worst.toFixed(0)}%`, 'นับแบบสิ้นเดือน', 'bad')}
        </div>
        ${s.all && s.f10 && s.f20 ? `<p class="text-sm text-slate-300 mt-4">12 เดือนหลังจากนั้น SPY ให้ผลเฉลี่ย <b>${s.all.avg.toFixed(1)}%</b> ในเดือนทั่วไป,
            <b>${s.f10.avg.toFixed(1)}%</b> เมื่อซื้อตอนลงเกิน 10% และ <b>${s.f20.avg.toFixed(1)}%</b> เมื่อซื้อตอนลงเกิน 20% (บวก ${p(s.f20.up)} ของครั้ง)</p>
            ${isNum(s.miss10) ? `<p class="text-sm text-slate-300 mt-2">ถ้าพลาด 10 เดือนที่ดีที่สุด (ถือเงินสดแทน) ผลตอบแทนต่อปีลดจาก <b>${s.cagr.toFixed(1)}%</b> เหลือ <b>${s.miss10.toFixed(1)}%</b>
                และ ${s.bestInFall} ใน ${s.bestN} เดือนนั้นเกิดตอนตลาดยังต่ำกว่าจุดสูงสุดเกิน 10% คือช่วงที่คนกลัวและขายออก</p>` : ''}
            <p class="text-xs text-slate-400 mt-1">รอซื้อตอนตลาดลงไม่ได้ให้ผลดีกว่าการซื้อตามปกติ (บางระดับต่ำกว่าด้วยซ้ำ) จึงไม่ต้องรอจังหวะ สิ่งที่ทำให้แผนออมระยะยาวพังคือการหยุดออมหรือขายตอนตลาดลง</p>` : ''}`;
}

// v4.43: which tickers changed view since the previous run (yesterday.call is like 'bear 3d').
function biasFlips(T) {
    const TH = BIAS_TH, groups = {};
    Object.keys(T || {}).forEach(k => {
        const now = T[k] && T[k].bias, y = T[k] && T[k].yesterday && T[k].yesterday.call;
        const was = typeof y === 'string' ? y.split(/\s+/)[0] : null;
        if (!TH[now] || !TH[was] || now === was) return;
        const key = `${TH[was]}→${TH[now]}`;
        (groups[key] = groups[key] || []).push(k);
    });
    const keys = Object.keys(groups);
    return keys.length ? keys.map(g => `${g}: ${groups[g].map(esc).join(', ')}`).join(' · ') : '';
}
