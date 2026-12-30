// ProTrade dashboard: Page shell: watchlist, header, market status, tab switching, TradingView widgets (tv.js loads on first use).
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

const RE = /^[A-Z0-9.\-:^=]{1,15}$/;
let wl = ['NVDA', 'AAPL', 'SPY', 'QQQ'];
try {
    const localWl = JSON.parse(localStorage.getItem('protrade_watchlist'));
    if (localWl && localWl.length > 0) wl = localWl;
} catch (e) {}

let cur = 'NVDA';
try { cur = localStorage.getItem('pt_cur') || wl[0]; } catch (e) {}
if (!wl.includes(cur)) cur = wl[0];

let tab = 'overview';
try { tab = localStorage.getItem('pt_tab') || 'overview'; } catch (e) {}
if (!['overview', 'technical', 'fundamental', 'value', 'insight', 'review', 'score', 'research'].includes(tab)) tab = 'overview';
const loaded = {};

let tt;
function toast(m, bad) {
    const e = $('#toast'); e.textContent = m;
    e.className = 'fixed bottom-4 left-1/2 -translate-x-1/2 px-4 py-2 rounded font-medium shadow-2xl z-50 text-white animate-fade-in ' + (bad ? 'bg-red-600' : 'bg-slate-700');
    clearTimeout(tt); tt = setTimeout(() => e.className = 'hidden', 3500);
}

function mkt() {
    const holidays = marketDays('holidays'), halfDays = marketDays('half_days');
    const p = Object.fromEntries(new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York', weekday: 'short', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false }).formatToParts(new Date()).map(x => [x.type, x.value]));
    const d = `${p.year}-${p.month}-${p.day}`, m = (+p.hour % 24) * 60 + +p.minute;
    let s, c = 'text-red-400';
    if (['Sat', 'Sun'].includes(p.weekday)) s = 'ปิด (สุดสัปดาห์)';
    else if (holidays.includes(d)) s = 'ปิด (วันหยุด)';
    else if (m >= 570 && m < (halfDays.includes(d) ? 780 : 960)) { s = halfDays.includes(d) ? '● OPEN (ปิดเร็ว 13:00 ET)' : '● OPEN'; c = 'text-emerald-400 animate-pulse'; }
    else s = 'CLOSED';
    const e = $('#mkt'); e.textContent = s; e.className = 'font-bold tracking-wider ' + c;
}

function net() {
    const e = $('#net'); e.textContent = navigator.onLine ? '● Online' : '● Offline';
    e.className = navigator.onLine ? 'text-emerald-500' : 'text-red-400';
}

function renderWL() {
    const ul = $('#wl'); ul.replaceChildren();
    const analysisData = appData.analysis && appData.analysis.tickers ? appData.analysis.tickers : {};

    wl.forEach(t => {
        const s = analysisData[t];
        const isNoData = s && s.status === 'ไม่มีข้อมูล';
        const on = t === cur;
        const li = document.createElement('li');
        li.className = 'shrink-0 flex items-center rounded border transition-all ' + (on ? 'bg-blue-600/10 border-blue-500/50 text-white' : 'border-transparent text-slate-400 hover:bg-slate-800');

        const b = document.createElement('button');
        b.className = 'flex-1 flex items-center gap-2 p-2.5 font-mono text-left outline-none';
        let dotClass = 'bg-slate-700';
        if (!isNoData && s && s.bias) dotClass = { bull: 'bg-emerald-500', bear: 'bg-red-500' }[s.bias] || 'bg-amber-400';

        const dotSpan = document.createElement('span');
        dotSpan.className = `h-2 w-2 rounded-full ${dotClass}`;

        const tickerSpan = document.createElement('span');
        if (on) tickerSpan.className = 'font-bold';
        if (isNoData) tickerSpan.classList.add('text-slate-500');
        tickerSpan.textContent = t;

        b.appendChild(dotSpan);
        b.appendChild(tickerSpan);

        if (isNoData) {
            const ndSpan = document.createElement('span');
            ndSpan.className = 'text-[9px] text-slate-500 ml-auto';
            ndSpan.textContent = 'ไม่มีข้อมูล';
            b.appendChild(ndSpan);
        } else if (s && confTag(s.bias, s.confidence)) {
            const confSpan = document.createElement('span');
            confSpan.className = 'text-[10px] text-slate-500 ml-auto';
            confSpan.textContent = confTag(s.bias, s.confidence);
            confSpan.title = s.bias === 'neutral' ? 'AI ไม่ฟันธงทิศ' : 'ความมั่นใจที่ AI ให้กับทิศนี้';
            b.appendChild(confSpan);
        }

        if (on) b.setAttribute('aria-current', 'true');
        b.onclick = () => openStock(t);

        const d = document.createElement('button');
        d.className = 'p-2 text-slate-500 hover:text-red-400 opacity-0 md:opacity-100 group-hover:opacity-100';
        d.innerHTML = '<i class="ph-fill ph-trash" aria-hidden="true"></i>';
        d.setAttribute('aria-label', `ลบ ${t} ออกจาก watchlist`);
        d.title = `ลบ ${t}`;
        d.onclick = () => del(t);

        li.classList.add('group'); li.append(b, d); ul.append(li);
    });
    // v4.67: today's screener picks the AI also analysed (they rotate daily, so they are not in the saved list)
    const adds = ((appData.analysis && appData.analysis.meta && appData.analysis.meta.screen_adds) || []).filter(a => a && !wl.includes(a.s));
    if (!adds.length) return;
    const lab = document.createElement('li');
    lab.className = 'shrink-0 flex items-center gap-1 px-2 pt-3 pb-1 text-[11px] text-slate-400 whitespace-nowrap';
    lab.innerHTML = '<i class="ph-fill ph-funnel text-blue-400" aria-hidden="true"></i> AI จากตัวคัดกรองวันนี้';
    ul.append(lab);
    adds.forEach(a => {
        const s = analysisData[a.s] || {}, on = a.s === cur;
        const li = document.createElement('li');
        li.className = 'shrink-0 flex items-center rounded border transition-all ' + (on ? 'bg-blue-600/10 border-blue-500/50 text-white' : 'border-transparent text-slate-400 hover:bg-slate-800');
        const b = document.createElement('button');
        b.className = 'flex-1 flex items-center gap-2 p-2.5 font-mono text-left outline-none';
        b.title = `${a.name || a.s}: โมเมนตัม 12-1 ${isNum(a.mom_12_1) ? a.mom_12_1.toFixed(0) + '%' : '—'}`;
        const dot = { bull: 'bg-emerald-500', bear: 'bg-red-500' }[s.bias] || (s.bias ? 'bg-amber-400' : 'bg-slate-700');
        b.innerHTML = `<span class="h-2 w-2 rounded-full ${dot}"></span><span class="${on ? 'font-bold' : ''}">${esc(a.s)}</span>${confTag(s.bias, s.confidence) ? `<span class="text-[10px] text-slate-500 ml-auto">${confTag(s.bias, s.confidence)}</span>` : ''}`;
        if (on) b.setAttribute('aria-current', 'true');
        b.onclick = () => openStock(a.s);
        li.append(b); ul.append(li);
    });
}

// From a whole-market tab a click on a stock opens its analysis; on a stock tab it only switches the stock
function openStock(t) { pick(t); if (TAB_TITLE[tab]) setTab('insight'); }

function pick(t) {
    cur = t;
    try { localStorage.setItem('pt_cur', t); } catch (e) {}
    renderWL(); head(); renderInsight(); loadTab();
    if (tab === 'value') renderValue();
}

function del(t) {
    if (wl.length < 2) return toast('ต้องเหลืออย่างน้อย 1 ตัว', 1);
    if (!confirm(`ลบ ${t} ออกจาก Watchlist?`)) return;
    wl = wl.filter(x => x !== t);
    try { localStorage.setItem('protrade_watchlist', JSON.stringify(wl)); } catch (e) {}
    if (cur === t) pick(wl[0]); else renderWL();
}

$('#add').onsubmit = e => {
    e.preventDefault(); const t = $('#nt').value.trim().toUpperCase();
    if (!RE.test(t)) return toast('สัญลักษณ์ไม่ถูกต้อง ใช้ได้เฉพาะ A-Z 0-9 . - : ^ =', 1);
    $('#nt').value = '';
    if (wl.includes(t)) { toast(t + ' มีอยู่แล้ว'); return pick(t); }
    wl.unshift(t);
    try { localStorage.setItem('protrade_watchlist', JSON.stringify(wl)); } catch (e) {}
    pick(t);
};

// v4.83: tabs about the whole market carry their own title; the stock's name stands only over pages about that stock
const TAB_TITLE = { overview: 'ภาพรวม', screen: 'คัดกรองหุ้น', review: 'ตลาดวันนี้', score: 'ผลงาน AI', research: 'วิจัยระยะยาว' };

// Strips that scroll sideways on a phone: keep the chosen item in view, and fade the edge while more is hidden there
function centerIn(box, el) {
    if (box && el && box.scrollWidth > box.clientWidth) box.scrollLeft = el.offsetLeft - (box.clientWidth - el.offsetWidth) / 2;
    edgeFade(box);
}
function edgeFade(box) {
    if (box) box.classList.toggle('fade-right', box.scrollWidth - box.clientWidth - box.scrollLeft > 4);
}
['#tabs', '#wl'].forEach(id => { const box = $(id); box.addEventListener('scroll', () => edgeFade(box), { passive: true }); window.addEventListener('resize', () => edgeFade(box)); });

function head() {
    const title = TAB_TITLE[tab];
    $('#h1').textContent = title || cur; $('#it').textContent = cur;
    $('#h1').classList.toggle('font-mono', !title);
    centerIn($('#wl'), $('#wl [aria-current]'));
    const sec = ((appData.watchlist && appData.watchlist.sectors) || {})[cur];
    $('#h1-sub').textContent = (sec && !title ? sec + ' · ' : '') + 'AI วิเคราะห์หุ้นสหรัฐ ทุกวันทำการ';
    const meta = appData.analysis ? appData.analysis.meta : null;
    const f = $('#fresh');

    if (meta && meta.version) $('#sys-version').textContent = `${meta.version} (${meta.model || 'unknown'})`;
    else $('#sys-version').textContent = 'Offline / No Data';

    if (!meta || !meta.asof) {
        f.textContent = 'ไม่มีข้อมูล';
        f.className = 'text-xs font-semibold px-2 py-0.5 rounded border ml-3 text-slate-400 border-slate-700 bg-slate-800/50';
        return;
    }

    const a = Math.floor((Date.now() - new Date(meta.asof)) / 864e5);
    f.textContent = `ข้อมูล ${thaiDay(meta.asof)}`;
    f.title = `ราคาปิดวันที่ ${thaiDate(meta.asof)}`;
    let bs = 'text-emerald-400 border-emerald-500/30 bg-emerald-500/10';
    if (a > 3) bs = 'text-red-400 border-red-500/30 bg-red-500/10'; else if (a > 1) bs = 'text-amber-400 border-amber-500/30 bg-amber-500/10';

    if (meta.status === 'partial') bs = 'text-amber-400 border-amber-500/30 bg-amber-500/10';
    else if (meta.status === 'failed') bs = 'text-red-400 border-red-500/30 bg-red-500/10';

    f.className = `text-xs font-semibold px-2 py-0.5 rounded border ml-3 ${bs}`;
}

function setTab(t) {
    tab = t;
    try { localStorage.setItem('pt_tab', t); } catch (e) {}
    $$('#tabs button').forEach(b => b.setAttribute('aria-selected', b.dataset.t === t));
    $$('.pn').forEach(p => { const on = p.id === 'p-' + t; p.classList.toggle('hidden', !on); p.classList.toggle('flex', on); });
    centerIn($('#tabs'), $('#tabs [aria-selected=true]'));
    head();
    loadTab();
    if (t === 'overview') renderOverview();
    if (t === 'review') renderReview();
    if (t === 'score') renderScore();
    if (t === 'research') renderResearch();
    if (t === 'value') renderValue();
    if (t === 'screen') { initScreener(); renderScreener(); }
    window.dispatchEvent(new Event('resize'));
}
$('#tabs').onclick = e => { const b = e.target.closest('button'); if (b) setTab(b.dataset.t); };

function inj(id, name, cfg) {
    const c = $('#' + id); c.replaceChildren();
    const w = document.createElement('div'); w.className = 'tradingview-widget-container__widget h-full w-full'; c.append(w);
    const s = document.createElement('script');
    s.async = true;
    s.src = 'https://s3.tradingview.com/external-embedding/' + name + '.js';
    s.onerror = function () {
        c.innerHTML = `<div class="h-full w-full flex flex-col items-center justify-center bg-slate-900 border border-dashed border-slate-700 rounded-lg p-6 text-center">
            <i class="ph-duotone ph-warning-circle text-4xl text-amber-500 mb-2"></i>
            <h4 class="text-white font-bold mb-1">ไม่สามารถโหลดเครื่องมือ TradingView ได้</h4>
            <p class="text-slate-400 text-sm">เบราว์เซอร์หรือส่วนขยาย (เช่น Adblocker) อาจบล็อกการเชื่อมต่อ<br>กรุณาตรวจสอบการตั้งค่าเบราว์เซอร์ของคุณ</p>
        </div>`;
    };
    s.textContent = JSON.stringify(cfg);
    c.append(s);
}

// TradingView needs "EXCHANGE:SYMBOL" for some widgets (the Technical Analysis gauge shows
// "Permission denied" for a bare symbol). Exchanges come from data/watchlist.json tv_exchange;
// a symbol typed as "NASDAQ:XYZ" is used as is. null = exchange unknown.
function tvSymbol(sym) {
    if (sym.includes(':')) return sym;
    let ex = appData.watchlist && appData.watchlist.tv_exchange && appData.watchlist.tv_exchange[sym];
    if (!ex) {  // v4.67: screener names carry their listing exchange
        const m = appData.analysis && appData.analysis.meta;
        const a = ((m && m.screen_adds) || []).find(x => x && x.s === sym)
            || ((appData.screener && appData.screener.rows) || []).find(x => x && x.s === sym);
        ex = a && a.ex;
    }
    return ex ? `${ex}:${sym}` : null;
}

// tv.js is only needed for the Technical chart, so it loads the first time that tab opens (v4.15)
let tvLib = null;
function loadTvLib() {
    if (window.TradingView) return Promise.resolve(true);
    if (!tvLib) tvLib = new Promise(res => {
        const s = document.createElement('script');
        s.src = 'https://s3.tradingview.com/tv.js';
        s.onload = () => res(!!window.TradingView);
        s.onerror = () => { tvLib = null; res(false); };
        document.head.append(s);
    });
    return tvLib;
}

async function loadTab() {
    if (loaded[tab] === cur) return;
    const tvSym = tvSymbol(cur);
    const o = { colorTheme: 'dark', isTransparent: true, width: '100%', height: '100%', symbol: tvSym || cur };
    if (tab === 'technical') {
        // v4.42: the system's own levels above the TradingView chart, which cannot draw them
        const td = appData.analysis && appData.analysis.tickers && appData.analysis.tickers[cur];
        const tl = $('#tech-levels');
        if (tl) tl.innerHTML = td && td.levels ? priceLevels(td) : '';
        const c = $('#tv-chart'); c.replaceChildren();
        loaded[tab] = cur;
        const sym = cur;
        if (!(await loadTvLib())) loaded[tab] = null;
        if (tab !== 'technical' || cur !== sym) { loaded.technical = null; return; }  // the user moved on while tv.js loaded
        if (window.TradingView) {
            try {
                new TradingView.widget({ autosize: true, symbol: tvSym || cur, interval: 'D', timezone: 'Etc/UTC', theme: 'dark', style: '1', locale: 'en', enable_publishing: false, backgroundColor: '#020617', gridColor: '#1e293b', container_id: 'tv-chart', toolbar_bg: '#0f172a' });
            } catch (e) {
                c.innerHTML = `<div class="h-full w-full flex flex-col items-center justify-center text-red-400">Error loading chart</div>`;
            }
        } else {
            c.innerHTML = `<div class="h-full w-full flex flex-col items-center justify-center bg-slate-900 border border-dashed border-slate-700 rounded-lg p-6 text-center">
                <i class="ph-duotone ph-warning-circle text-4xl text-amber-500 mb-2"></i>
                <h4 class="text-white font-bold mb-1">TradingView Library is missing</h4>
                <p class="text-slate-400 text-sm">ไม่สามารถโหลด tv.js จาก CDN ได้ กรุณาตรวจสอบการเชื่อมต่ออินเทอร์เน็ต</p>
            </div>`;
        }
        if (tvSym) inj('tv-ta', 'embed-widget-technical-analysis', { ...o, interval: '1D' });
        else $('#tv-ta').innerHTML = `<div class="h-full w-full flex flex-col items-center justify-center text-center p-6 text-slate-400 text-sm">
                <i class="ph-duotone ph-gauge text-4xl text-slate-500 mb-2"></i>
                <p>เกจ Technical Analysis ต้องรู้ว่า ${esc(cur)} อยู่ตลาดไหน</p>
                <p class="text-xs text-slate-500 mt-1">ลบแล้วเพิ่มใหม่แบบ <span class="font-mono text-slate-300">NASDAQ:${esc(cur)}</span> หรือ <span class="font-mono text-slate-300">NYSE:${esc(cur)}</span></p></div>`;
    } else if (tab === 'fundamental') {
        renderFundBrief();
        inj('tv-pf', 'embed-widget-symbol-profile', o); inj('tv-fn', 'embed-widget-financials', { ...o, displayMode: 'regular' });
    } else return;
    loaded[tab] = cur;
}
