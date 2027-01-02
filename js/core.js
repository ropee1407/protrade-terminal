// ProTrade dashboard: Data loading and shared helpers: appData, fetchJsonSafe, trading-day maths, safe markdown, stale-data banners.
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

const $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)];
const esc = s => {
    const div = document.createElement('div');
    div.textContent = String(s ?? '');
    return div.innerHTML;
};
const num = (v, dec = 2) => typeof v === 'number' && isFinite(v) ? v.toLocaleString('en-US', { maximumFractionDigits: dec }) : 'N/A';

let appData = {
    analysis: null,
    watchlist: null,
    heartbeat: null,
    lessons: null,
    history: [],
    prices: {}
};

function getRecentMonths(count = 3) {
    const months = [];
    const now = new Date();
    for (let i = 0; i < count; i++) {
        const d = new Date(now.getFullYear(), now.getMonth() - i, 1);
        const yyyy = d.getFullYear();
        const mm = String(d.getMonth() + 1).padStart(2, '0');
        months.push(`${yyyy}-${mm}`);
    }
    return months;
}

async function fetchJsonSafe(url, required = false) {
    try {
        const res = await fetch(url, { cache: 'no-store' });
        if (!res.ok) {
            if (res.status === 404 && !required) return null;
            throw new Error(`HTTP ${res.status}`);
        }
        return await res.json();
    } catch (e) {
        if (required) throw e;
        return null;
    }
}

function getExpectedAsof(holidays = []) {
    let checkDate = new Date();
    for (let i = 0; i < 14; i++) {
        const parts = Object.fromEntries(
            new Intl.DateTimeFormat('en-CA', {
                timeZone: 'America/New_York',
                weekday: 'short',
                year: 'numeric',
                month: '2-digit',
                day: '2-digit',
                hour: '2-digit',
                minute: '2-digit',
                hour12: false
            }).formatToParts(checkDate).map(x => [x.type, x.value])
        );
        const dStr = `${parts.year}-${parts.month}-${parts.day}`;
        const mins = (+parts.hour % 24) * 60 + +parts.minute;
        const isWeekend = parts.weekday === 'Sat' || parts.weekday === 'Sun';
        const isHoliday = holidays.includes(dStr);

        if (!isWeekend && !isHoliday) {
            if (i === 0 && mins < 990) {
                checkDate.setDate(checkDate.getDate() - 1);
                continue;
            }
            return dStr;
        }
        checkDate.setDate(checkDate.getDate() - 1);
    }
    return null;
}

const STALE_AFTER_HRS = 6;     // hours after the close before missing data counts as late
const STOPPED_AFTER_HRS = 24;  // ...and as "the automation may have stopped"

// Hours since 16:30 New York time on dStr (wall clock on both sides; off by at most 1h across a DST change).
function hoursSinceClose(dStr) {
    const p = Object.fromEntries(new Intl.DateTimeFormat('en-CA', {
        timeZone: 'America/New_York', year: 'numeric', month: '2-digit', day: '2-digit',
        hour: '2-digit', minute: '2-digit', hour12: false
    }).formatToParts(new Date()).map(x => [x.type, x.value]));
    const nowEt = Date.UTC(+p.year, +p.month - 1, +p.day, +p.hour % 24, +p.minute);
    const [y, m, d] = dStr.split('-').map(Number);
    return (nowEt - Date.UTC(y, m - 1, d, 16, 30)) / 36e5;
}

// v4.18 outside view: long-run base rates next to the short live record, so a bear-heavy month
// that happened to fall does not read as skill.
// v4.21: the long-run 3-day base rate of the ticker's state (200-day trend x RSI zone), as a small chip.
const STATE_TH = { above200: 'เหนือเส้น 200 วัน', below200: 'ใต้เส้น 200 วัน', oversold: 'RSI ต่ำ (≤30)', mid: 'RSI กลาง', overbought: 'RSI สูง (≥70)' };
function stateBaseChip(sb) {
    if (!sb || !Array.isArray(sb.p_up_3d)) return '';
    const [t, z] = String(sb.state || '').split('/');
    const lo = Math.round(Math.min(...sb.p_up_3d) * 100), hi = Math.round(Math.max(...sb.p_up_3d) * 100);
    const cls = sb.thin ? 'text-slate-500' : lo >= 55 ? 'text-emerald-400' : hi < 50 ? 'text-red-400' : 'text-slate-300';
    const exc = Array.isArray(sb.excess_vs_spy_pct) ? sb.excess_vs_spy_pct.map(v => (v >= 0 ? '+' : '') + v.toFixed(2) + '%').join(' / ') : '—';
    const tip = `หุ้นใหญ่ที่อยู่ในสภาพเดียวกัน (${STATE_TH[t] || t} · ${STATE_TH[z] || z}) ราคาขึ้นใน 3 วันกี่ % ช่วง 2012–2020 / 2021–2026 · เฉลี่ยเกิน SPY ${exc} ต่อครั้ง${sb.thin ? ' · ตัวอย่างน้อย อย่าพึ่งมาก' : ''} — เป็นฐานเริ่มต้น ไม่ใช่คำแนะนำ`;
    return `<span class="text-xs px-2 py-1 bg-slate-950 rounded border border-slate-800 text-slate-400" title="${esc(tip)}">ฐาน 15 ปี: ขึ้น <span class="${cls} font-mono">${lo === hi ? lo : lo + '–' + hi}%</span>${sb.thin ? ' <span class="text-slate-500">(น้อย)</span>' : ''}</span>`;
}

function baseRateBox() {
    const tr = appData.analysis && appData.analysis.meta && appData.analysis.meta.track_record;
    const br = tr && tr.base_rates, lr = br && br.long_run;
    if (!lr) return '';
    const bb = tr.by_bias || {}, ru = br.recent_universe;
    const range = a => Array.isArray(a) ? `${Math.round(a[0] * 100)}–${Math.round(a[1] * 100)}%` : '—';
    return `<div class="mt-5 pt-4 border-t border-slate-800">
        <p class="text-[11px] text-slate-300 font-bold mb-1">มองจากภายนอก: ฐานระยะยาว (3 วัน)</p>
        <table class="w-full text-[11px] font-mono"><tbody>
        <tr><td class="py-1 text-slate-400">หุ้นขึ้นใน 3 วัน (2012–2026)</td><td class="text-right text-white">${pctTxt(lr.p_up_3d_stocks)} · ETF ${pctTxt(lr.p_up_3d_etfs)}</td></tr>
        ${ru && ru.p_up_3d != null ? `<tr class="border-t border-slate-800/60"><td class="py-1 text-slate-400">หุ้นใหญ่ 49 ตัว ช่วง ${esc((ru.period || {}).from || '')}–${esc((ru.period || {}).to || '')}</td><td class="text-right text-white">${pctTxt(ru.p_up_3d)}</td></tr>` : ''}
        ${Array.isArray(lr.last_day_follow_hit) ? `<tr class="border-t border-slate-800/60"><td class="py-1 text-slate-400">ทายตามทิศแท่งล่าสุด ระยะยาว ถูก</td><td class="text-right text-slate-300">${range(lr.last_day_follow_hit)}</td></tr>` : ''}
        ${isNum(tr.follows_last_day_move_rate) ? `<tr class="border-t border-slate-800/60"><td class="py-1 text-slate-400">AI ทายตามแท่งล่าสุด (ช่วงนี้)</td><td class="text-right text-amber-400">${pctTxt(tr.follows_last_day_move_rate)}</td></tr>` : ''}
        <tr class="border-t border-slate-800/60"><td class="py-1 text-slate-400">กฎทาย bear ระยะยาว ถูก</td><td class="text-right text-red-400">${range(lr.rules_bear_hit)}</td></tr>
        <tr class="border-t border-slate-800/60"><td class="py-1 text-slate-400">AI ทาย bear ช่วงนี้ ถูก</td><td class="text-right text-amber-400">${bb.bear ? `${pctTxt(bb.bear.rate)} (${bb.bear.n})` : '—'}</td></tr>
        <tr class="border-t border-slate-800/60"><td class="py-1 text-slate-400">AI ทาย bull ช่วงนี้ ถูก</td><td class="text-right text-amber-400">${bb.bull ? `${pctTxt(bb.bull.rate)} (${bb.bull.n})` : '—'}</td></tr>
        </tbody></table>
        <p class="text-[10px] text-slate-500 mt-2">ระยะยาวตลาดมีแนวโน้มขึ้น การทาย bear จึงเริ่มต้นแพ้เหรียญหัวก้อย ถ้า bear ช่วงนี้ถูกมาก ส่วนใหญ่มาจากตลาดลงทั้งกระดาน ไม่ใช่ฝีมือ ระบบจำกัดความมั่นใจของ bear ไว้ไม่เกิน ${esc(br.bear_conf_cap)}% และกฎพื้นฐานไม่ทาย bear แล้ว ทิศของแท่งวันล่าสุดไม่ได้บอกอะไรเรื่อง 3 วันข้างหน้า (ถูกราวครึ่งเดียว) ส่วนการ์ดหุ้นแต่ละตัวมีชิป "ฐาน 15 ปี" ของสภาพเดียวกัน (ดู scripts/base_rate_study.py)</p>
    </div>`;
}

// Direction-only calibration from the pipeline (bull/bear calls, close to close), each level's rate
// shrunk toward the overall rate by how many separate days it rests on.
function calibrationTable() {
    const tr = appData.analysis && appData.analysis.meta && appData.analysis.meta.track_record;
    const cal = tr && tr.calibration;
    if (!cal || !Object.keys(cal).length) return '';
    const rows = CONF_BUCKETS.map(([, , lbl]) => cal[lbl] ? [lbl, cal[lbl]] : null).filter(Boolean);
    return `<div class="mt-5 pt-4 border-t border-slate-800">
        <p class="text-[11px] text-slate-300 font-bold mb-1">ทายทิศถูกจริง (เฉพาะ bull/bear)</p>
        <p class="text-[10px] text-slate-500 mb-2">ค่า "ปรับแล้ว" = ผลจริงของระดับนั้น ดึงเข้าหาค่าเฉลี่ยรวม ${pctTxt(tr.directional && tr.directional.ai_rate)} ตามจำนวนวันที่มีข้อมูล (call วันเดียวกันขึ้นลงพร้อมกัน จึงนับเป็นวัน) — ใช้เป็นตัวเลข "ผลจริงระดับนี้" บนการ์ดหุ้น</p>
        <table class="w-full text-[11px] font-mono"><thead><tr class="text-slate-500"><th class="text-left font-normal">มั่นใจ</th><th class="text-right font-normal">ถูก</th><th class="text-right font-normal">95%</th><th class="text-right font-normal">วัน</th><th class="text-right font-normal">ปรับแล้ว</th></tr></thead>
        <tbody>${rows.map(([lbl, v]) => `<tr class="border-t border-slate-800/60"><td class="py-1 text-slate-400">${esc(lbl)}%</td><td class="text-right ${v.rate >= 0.55 ? 'text-emerald-400' : v.rate < 0.45 ? 'text-red-400' : 'text-amber-400'}">${pctTxt(v.rate)} <span class="text-slate-500">(${v.n})</span></td><td class="text-right text-slate-500">${v.ci95 ? `${Math.round(v.ci95[0] * 100)}–${Math.round(v.ci95[1] * 100)}%` : '—'}</td><td class="text-right text-slate-500">${v.days}</td><td class="text-right text-white">${pctTxt(v.calibrated)}</td></tr>`).join('')}</tbody></table></div>`;
}

function nextTradingDay(dStr, holidays = []) {
    const d = new Date(dStr + 'T12:00:00Z');
    for (let i = 0; i < 14; i++) {
        d.setUTCDate(d.getUTCDate() + 1);
        const s = d.toISOString().slice(0, 10);
        if (d.getUTCDay() !== 0 && d.getUTCDay() !== 6 && !holidays.includes(s)) return s;
    }
    return dStr;
}

function countTradingDaysBetween(startStr, endStr, holidays = []) {
    if (!startStr || !endStr || startStr >= endStr) return 0;
    let count = 0;
    let cur = new Date(startStr + 'T12:00:00Z');
    const end = new Date(endStr + 'T12:00:00Z');
    while (cur < end && count < 60) {
        cur.setUTCDate(cur.getUTCDate() + 1);
        const dStr = cur.toISOString().slice(0, 10);
        const day = cur.getUTCDay();
        if (day !== 0 && day !== 6 && !holidays.includes(dStr)) {
            count++;
        }
    }
    return count;
}

// v4.83: the AI quotes the pipeline's variable names ("trend_regime down", "rs_20d_vs_spy +2.1%"), about 5 per stock per day.
// The page shows them in plain Thai. Names and units only: every number stays as the AI wrote it, except that a 0-1 rate is
// shown in %. The data files keep the original text, and a name missing here is shown unchanged.
const TERMS = {
    quant_signal: 'กฎพื้นฐาน', trend_regime: 'เทรนด์', rs_20d_vs_spy: 'ผลตอบแทน 20 วันเทียบ SPY', macd_hist_atr: 'แรงส่ง MACD', bb_pctb: 'ตำแหน่งในกรอบ Bollinger',
    rules_backtest_3d: 'สถิติย้อนหลังของกฎพื้นฐาน', dir_rate: 'อัตราทายทิศถูก', beat_spy_rate: 'อัตราชนะ SPY', avg_excess_pct: 'เฉลี่ยเทียบ SPY', avg_ret_pct: 'ผลตอบแทนเฉลี่ย',
    state_base_rate: 'ฐานสถิติ 15 ปี', state_base: 'ฐานสถิติ 15 ปี', p_up_3d: 'โอกาสขึ้นใน 3 วัน', vol_ratio_20d: 'วอลุ่มเทียบปกติ', vol_ratio: 'วอลุ่มเทียบปกติ',
    beta_60d: 'beta', beta_net_pct: 'น้ำหนักสุทธิตามตลาด', open_book: 'พอร์ตจำลอง', book_risk: 'ความเสี่ยงของพอร์ตจำลอง', bull_invalidation: 'จุดยอมแพ้ฝั่งขึ้น', bear_invalidation: 'จุดยอมแพ้ฝั่งลง',
    rvol_20d_ann_pct: 'ความผันผวนต่อปี', rvol_20d: 'ความผันผวนต่อปี', ticker_track_record: 'สถิติที่ AI เคยทายตัวนี้', track_record: 'สถิติผลงาน AI', miss_streak: 'พลาดติดกัน',
    payoff_by_bias: 'ผลตอบแทนแยกตามทิศที่ทาย', typical_day_pct: 'วันปกติขยับ', avg_abs_move_pct: 'ขยับเฉลี่ย', pct_from_high: 'ห่างจุดสูงสุด 1 ปี', pct_from_low: 'ห่างจุดต่ำสุด 1 ปี',
    excess_vs_spy: 'ส่วนต่างจาก SPY', excess_vs_spy_pct: 'ส่วนต่างจาก SPY', mom_12_1: 'โมเมนตัม 12 เดือน', move_atr: 'ขยับวันนี้เทียบวันปกติ', moves_with: 'เคลื่อนไหวคล้าย',
    from_screener: 'มาจากตัวคัดกรอง', macro_summary: 'สรุปภาพตลาด', follows_last_day_move: 'ทายตามทิศวันล่าสุด', trading_days_to_earnings: 'วันทำการก่อนงบ', earnings_in_window: 'มีงบในช่วงที่ทาย',
    net_pct: 'น้ำหนักสุทธิ', beta_net: 'น้ำหนักสุทธิตามตลาด', effective_bets: 'เดิมพันที่ไม่ซ้ำกัน', effective_names: 'จำนวนหุ้นที่ไม่ซ้ำกัน', market_share: 'ส่วนที่มาจากทิศตลาด', fair_vs_spy: 'เทียบ SPY',
    upcoming_earnings: 'งบที่ใกล้ประกาศ', follows_last_day_move_rate: 'ทายตามทิศวันล่าสุด', always_bull: 'ทายขึ้นทุกตัว', ai_rate: 'อัตราถูกของ AI'
};
const BIAS_WORD = { up: 'ขาขึ้น', bull: 'ขาขึ้น', down: 'ขาลง', bear: 'ขาลง', mixed: 'ผสม', neutral: 'ยืนดู' };
function plainTerms(text) {
    const M = '\u0001', unit = u => (m, label, sep, v) => `${label}${sep}${v}${u}\u0002`;  // M marks a swapped-in word and \u0002 the end of a unit, for the spacing step at the end
    return String(text ?? '')
        .replace(/\b(?:above|below)200\/(?:mid|oversold|overbought)\b/g, s => s.split('/').map(k => STATE_TH[k]).join(', '))
        .replace(/\babove_sma200\s*[:=]?\s*(true|false)\b/gi, (m, v) => M + (/true/i.test(v) ? 'อยู่เหนือเส้น 200 วัน' : 'อยู่ใต้เส้น 200 วัน'))
        .replace(/\b(trend_regime|quant_signal)\s*[:=]?\s*(\(?)(up|down|mixed|bull|bear|neutral)\b/g, (m, k, open, v) => `${M}${TERMS[k]}${open ? ' (' : k === 'trend_regime' ? '' : ' '}${BIAS_WORD[v]}`)
        .replace(/\b(?:dir_rate|beat_spy_rate|p_up_3d)(?:\s*(?:อยู่ที่|เพียง|สูงถึง|ที่|[:=])?\s*[[(]?)0\.\d+(?:\s*(?:และ|,|-|–)\s*0\.\d+)?(?![\d%]|\s*%)/g, s => s.replace(/0\.\d+/g, v => `${+(v * 100).toFixed(1)}%`))
        .replace(/\bdist_sma(\d+)_atr\b/g, `${M}ห่างเส้น $1 วัน`)
        .replace(/(ห่างเส้น \d+ วัน)([\s:=]+)([+-]?\d+(?:\.\d+)?)(?![\d%]|\.\d|\s*(?:ATR|เท่า|%))/g, unit(' ATR'))
        .replace(/\bret_(\d+)d\b/g, `${M}ผลตอบแทน $1 วัน`)
        .replace(/\b[a-z][a-z0-9]*(?:_[a-z0-9]+)+(?:\.[a-z0-9_]+)*/g, w => { const th = TERMS[w] || TERMS[w.split('.').pop()]; return th ? M + th : w; })
        .replace(/(วอลุ่มเทียบปกติ)([\s:=]+)(\d+(?:\.\d+)?)(?![\d%]|\.\d|\s*(?:x\b|เท่า|%))/g, unit(' เท่า'))
        .replace(/\bSMA\s?(\d+)\b/g, `${M}เส้น $1 วัน`).replace(/\bRSI14\b/g, 'RSI')
        .replace(/\b(bull|bear) (miss|hit)\b/g, (m, b, r) => `${M}ทาย${b === 'bull' ? 'ขึ้น' : 'ลง'}${r === 'hit' ? 'ถูก' : 'พลาด'}`)
        .replace(/\b(up|down)trend\b/gi, (m, d) => M + BIAS_WORD[d.toLowerCase()])
        .replace(/(^|[^\w\-/])(bull|bear|neutral|mixed)(?![\w\-/]| [a-z(])/g, (m, pre, v) => `${pre}${M}${BIAS_WORD[v]}`)
        .replace(/ฐานสถิติ\s*\u0001ฐานสถิติ/g, 'ฐานสถิติ').replace(/จุด\s*\u0001จุดยอมแพ้/g, 'จุดยอมแพ้').replace(/([\u0E00-\u0E7F]) \u0001/g, '$1').replace(/[\u0001\u0002]/g, '');  // Thai runs on without a space before the swapped word
}

function parseMdSafe(md) {
    if (!md) return '';
    const safe = esc(plainTerms(md));
    const lines = safe.split('\n');
    const out = [];
    let inTable = false;

    for (let i = 0; i < lines.length; i++) {
        let line = lines[i].trim();
        if (!line) {
            if (inTable) { out.push('</tbody></table></div>'); inTable = false; }
            continue;
        }

        if (line.startsWith('|') && line.endsWith('|')) {
            const cells = line.slice(1, -1).split('|').map(c => c.trim());
            if (cells.every(c => /^[-:]+$/.test(c))) continue;
            if (!inTable) {
                inTable = true;
                out.push('<div class="overflow-x-auto my-3"><table class="w-full text-xs text-left border-collapse border border-slate-800"><thead><tr class="bg-slate-800/80 text-slate-200">');
                cells.forEach(c => out.push(`<th class="p-2 border border-slate-700">${formatInlineMd(c)}</th>`));
                out.push('</tr></thead><tbody>');
            } else {
                out.push('<tr class="border-b border-slate-800/60 hover:bg-slate-800/30">');
                cells.forEach(c => out.push(`<td class="p-2 border border-slate-800 text-slate-300">${formatInlineMd(c)}</td>`));
                out.push('</tr>');
            }
            continue;
        } else if (inTable) {
            out.push('</tbody></table></div>');
            inTable = false;
        }

        if (line.startsWith('### ')) {
            out.push(`<h3 class="text-base font-bold text-white mt-4 mb-2">${formatInlineMd(line.slice(4))}</h3>`);
        } else if (line.startsWith('## ')) {
            out.push(`<h2 class="text-lg font-bold text-blue-400 mt-5 mb-3">${formatInlineMd(line.slice(3))}</h2>`);
        } else if (line.startsWith('# ')) {
            out.push(`<h1 class="text-xl font-bold text-white mt-5 mb-3">${formatInlineMd(line.slice(2))}</h1>`);
        } else if (line.startsWith('- ') || line.startsWith('* ')) {
            out.push(`<li class="ml-4 list-disc marker:text-blue-500 py-0.5 text-sm text-slate-300">${formatInlineMd(line.slice(2))}</li>`);
        } else {
            out.push(`<p class="mb-2 text-sm text-slate-300 leading-relaxed">${formatInlineMd(line)}</p>`);
        }
    }
    if (inTable) out.push('</tbody></table></div>');
    return out.join('\n');
}

function formatInlineMd(text) {
    return text
        .replace(/\*\*(.*?)\*\*/g, '<strong class="text-white font-semibold">$1</strong>')
        .replace(/`([^`]+)`/g, '<code class="px-1 py-0.5 bg-slate-800 text-blue-300 rounded text-xs font-mono">$1</code>');
}

// NYSE calendar: computed by the pipeline (data/market_calendar.json) + one-off dates in watchlist.json
function marketDays(key) {
    const a = (appData.calendar && appData.calendar[key]) || [];
    const b = (appData.watchlist && appData.watchlist[key]) || [];
    return [...new Set([...a, ...b])];
}

function evaluateBanners() {
    const holidays = marketDays('holidays');
    const meta = appData.analysis && appData.analysis.meta;
    const hb = appData.heartbeat;

    // Warn only when the data is overdue, measured from the close it should contain: the hourly
    // run normally lands within a few hours of the close, and weekends/holidays are not "late".
    const expectedAsof = getExpectedAsof(holidays);
    const behind = meta && meta.asof && expectedAsof && meta.asof < expectedAsof;
    const firstMissing = behind ? nextTradingDay(meta.asof, holidays) : null;
    const overdueHrs = behind ? hoursSinceClose(firstMissing) : 0;
    const lagDays = behind ? countTradingDaysBetween(meta.asof, expectedAsof, holidays) : 0;
    const failedNote = hb && hb.status === 'failed' && hb.expected_asof === expectedAsof
        ? ` — รอบล่าสุดล้มเหลว (${hb.attempts || 1} ครั้ง)`
        : hb && hb.status === 'waiting' && hb.expected_asof === expectedAsof ? ' — รอ Yahoo ปล่อยราคาปิด ระบบจะลองใหม่รอบถัดไป' : '';
    $('#stale-banner').classList.toggle('hidden', !(behind && overdueHrs > STALE_AFTER_HRS && overdueHrs <= STOPPED_AFTER_HRS));
    if (behind) $('#stale-msg').textContent = `ข้อมูลเก่า ${lagDays} วันทำการ (ล่าสุด ณ ${meta.asof} / คาดหวัง ${expectedAsof})${failedNote}`;
    $('#heartbeat-banner').classList.toggle('hidden', !(behind && overdueHrs > STOPPED_AFTER_HRS));
    if (behind) $('#heartbeat-msg').textContent = `ระบบอัตโนมัติอาจหยุดทำงาน: ยังไม่มีข้อมูลวันที่ ${firstMissing} ทั้งที่ตลาดวันนั้นปิดมาแล้ว ${Math.floor(overdueHrs)} ชั่วโมง (ล่าสุด ณ ${meta.asof})${failedNote}`;

    if (meta && (meta.status === 'partial' || meta.status === 'failed')) {
        $('#status-banner').classList.remove('hidden');
        $('#status-msg').textContent = meta.status === 'failed'
            ? 'การวิเคราะห์รอบล่าสุดล้มเหลว (failed) — กำลังแสดงข้อมูลชุดก่อนหน้า'
            : 'ข้อมูลบางส่วนไม่สมบูรณ์ (partial) — หุ้นบางตัวไม่มีข้อมูลในรอบนี้';
    } else {
        const behindParts = partsBehind(meta);
        $('#status-banner').classList.toggle('hidden', !behindParts);
        if (behindParts) $('#status-msg').textContent = behindParts;
    }
}

// v4.17: a part of a run can fail while the run itself is "ok" (the paper portfolio stopped at 2026-12-11 that way
// for days). Name the data that is older than the analysis, or else the parts the last run reported as failed.
function partsBehind(meta) {
    if (!meta || !meta.asof) return '';
    const old = [['พอร์ตจำลอง', appData.portfolio], ['มูลค่าที่แท้จริง (VI)', appData.valuation]]
        .filter(([, d]) => d && d.asof && d.asof < meta.asof).map(([name, d]) => `${name} (ข้อมูลถึง ${d.asof})`);
    if (old.length) return `บางส่วนยังไม่อัปเดตเป็น ${meta.asof}: ${old.join(', ')}`;
    const failed = Array.isArray(meta.warnings) ? meta.warnings : [];
    return failed.length ? `รอบล่าสุดสำเร็จ แต่บางขั้นตอนล้มเหลว: ${failed.join('; ')}` : '';
}

// v4.84: which pieces of evidence tested in scripts/evidence_study.py a bull call's reasons cite (data/evidence.json).
// The words must be in the text and the piece must be true of the stock. Same rule as quant_features.cited_evidence().
function citedEvidence(d) {
    const E = appData.evidence;
    if (!E || !Array.isArray(E.items) || !d || d.bias !== 'bull') return [];
    const text = (d.reasons || []).join(' ');
    const holds = need => {
        if (!need) return true;
        const v = need[0].split('.').reduce((o, k) => (o || {})[k], d);
        if (need[1] === 'is') return v === need[2];
        return typeof v === 'number' && (need[1] === 'over' ? v > need[2] : v >= need[2] && v <= need[3]);
    };
    return E.items.filter(i => new RegExp(i.match, 'i').test(text) && holds(i.need));
}

async function loadData() {
    try {
        const [analysis, watchlist, heartbeat, lessons, calendar, portfolio, research, valuation, valueBacktest, forward, screener, evidence] = await Promise.all([
            fetchJsonSafe('data/analysis.json', true),
            fetchJsonSafe('data/watchlist.json', false),
            fetchJsonSafe('data/heartbeat.json', false),
            fetchJsonSafe('data/lessons.json', false),
            fetchJsonSafe('data/market_calendar.json', false),
            fetchJsonSafe('data/portfolio.json', false),
            fetchJsonSafe('data/research.json', false),
            fetchJsonSafe('data/valuation.json', false),
            fetchJsonSafe('data/value_backtest.json', false),
            fetchJsonSafe('data/forward_test.json', false),
            fetchJsonSafe('data/screener.json', false),
            fetchJsonSafe('data/evidence.json', false)
        ]);
        appData.evidence = evidence;
        appData.forward = forward;
        appData.screener = screener;
        appData.research = research;
        appData.valuation = valuation;
        appData.valueBacktest = valueBacktest;

        appData.analysis = analysis;
        appData.watchlist = watchlist;
        appData.heartbeat = heartbeat;
        appData.lessons = lessons;
        appData.calendar = calendar;
        appData.portfolio = portfolio;

        // data/data_index.json (v4.7) lists the month files that exist: load the track-record window
        // (12 months) of history and the closes it needs. Older dashboards' fallback: last 3 / 4 months.
        const idx = await fetchJsonSafe('data/data_index.json', false);
        let histMonths = getRecentMonths(3), priceMonths = getRecentMonths(4);
        if (idx && Array.isArray(idx.history) && idx.history.length) {
            histMonths = idx.history.slice(-(idx.track_window_months || 12));
            const first = histMonths[0];
            priceMonths = (idx.prices || []).filter(m => m >= first || m === (idx.prices || []).filter(x => x < first).slice(-1)[0]);
            // at least 4 months of closes so SMA50 / trend can be derived for any ticker
            // (v4.84: the last 4 months that exist; counting from today asked for a file the new month does not have yet)
            (idx.prices || getRecentMonths(4)).slice(-4).forEach(m => { if (!priceMonths.includes(m)) priceMonths.push(m); });
        }
        const histResults = await Promise.all(histMonths.map(m => fetchJsonSafe(`data/history/history_${m}.json`, false)));
        const priceResults = await Promise.all(priceMonths.sort().map(m => fetchJsonSafe(`data/prices/prices_${m}.json`, false)));

        appData.history = histResults.filter(Array.isArray).flat();
        appData.prices = Object.assign({}, ...priceResults.filter(Boolean));

        $('#file-protocol-banner').classList.add('hidden');
    } catch (e) {
        console.warn('External JSON fetch failed:', e);
        $('#file-protocol-banner').classList.remove('hidden');
    }

    // Default watchlist: data/watchlist.json if present, otherwise the tickers the pipeline actually analyzed.
    let defaultWl = [];
    if (appData.watchlist && Array.isArray(appData.watchlist.default)) {
        defaultWl = appData.watchlist.default;
    } else if (appData.analysis && appData.analysis.tickers && typeof appData.analysis.tickers === 'object') {
        defaultWl = Object.keys(appData.analysis.tickers);
    }
    defaultWl = defaultWl.filter(t => typeof t === 'string' && RE.test(t));
    if (defaultWl.length > 0) {
        let hasLocal = false;
        try { hasLocal = !!localStorage.getItem('protrade_watchlist'); } catch (e) {}
        if (!hasLocal) {
            wl = [...defaultWl];
            if (!wl.includes(cur)) cur = wl[0];
        }
    }

    evaluateBanners();
    renderWL();
    head();
    // widgets may have loaded before watchlist.json (no exchange prefix yet): load them again
    delete loaded.technical; delete loaded.fundamental;
    loadTab();
    renderInsight();
    if (tab === 'overview') renderOverview();
    if (tab === 'review') renderReview();
    if (tab === 'score') renderScore();
    if (tab === 'research') renderResearch();
    if (tab === 'value') renderValue();
    if (tab === 'screen') { initScreener(); renderScreener(); }
}
