// ProTrade dashboard: Settings, import/export, keyboard shortcuts, then starts the app. Loaded last.
// Plain script (v4.16): every js/ file shares one global scope and runs in the order index.html lists them;
// code that runs at load time may only use what earlier files declared.

function toggleSettings() {
    $('#set').classList.toggle('hidden');
    $('#settings-backdrop').classList.toggle('hidden');
}
$('#gear').onclick = toggleSettings;
$('#close-settings').onclick = toggleSettings;
$('#settings-backdrop').onclick = toggleSettings;

// The old "Instant Scan" key field was never used by any code; remove any key it left behind.
try { localStorage.removeItem('protrade_api_key'); } catch (e) {}

$('#exp').onclick = () => {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([JSON.stringify({ watchlist: wl }, null, 2)], { type: 'application/json' }));
    a.download = `protrade-config.json`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    toggleSettings();
};

$('#imp').onchange = (e) => {
    const file = e.target.files[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = (event) => {
        try {
            const data = JSON.parse(event.target.result);
            if (data && Array.isArray(data.watchlist)) {
                const validWL = data.watchlist.filter(t => typeof t === 'string' && RE.test(t));
                if (validWL.length > 0) { wl = validWL; try { localStorage.setItem('protrade_watchlist', JSON.stringify(wl)); } catch (err) {} toast(`นำเข้า Watchlist ${wl.length} รายการสำเร็จ`); cur = wl[0]; pick(cur); } else toast('ไม่พบรายการที่ถูกต้อง', 1);
            } else toast('รูปแบบไฟล์ไม่ถูกต้อง', 1);
        } catch (error) { toast('เกิดข้อผิดพลาดในการอ่านไฟล์', 1); }
        $('#imp').value = ''; toggleSettings();
    };
    reader.readAsText(file);
};

addEventListener('keydown', e => {
    if (e.target.matches('input,textarea')) return;
    if (e.key === '/') { e.preventDefault(); $('#nt').focus(); }
    else if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); const idx = wl.indexOf(cur) + (e.key === 'ArrowDown' ? 1 : -1); if (wl[idx]) pick(wl[idx]); }
});

mkt(); setInterval(mkt, 6e4); net(); addEventListener('online', net); addEventListener('offline', net);
setTab(tab);
loadData();
