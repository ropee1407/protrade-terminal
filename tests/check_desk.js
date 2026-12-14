// Unit checks for desk.js (run: node tests/check_desk.js). Synthetic prices with known answers.
const path = require('path');
const Desk = require(path.join(__dirname, '..', 'desk.js'));

let failures = 0;
const ok = (cond, msg) => { if (!cond) { failures++; console.error('FAIL ' + msg); } };
const near = (a, b, tol, msg) => ok(typeof a === 'number' && Math.abs(a - b) <= tol, `${msg}: got ${a}, want ${b} ±${tol}`);

// 80 days. SPY moves with a fixed pattern; TWIN = SPY exactly; LEV = 2x SPY; IND moves on its own pattern.
const days = Array.from({ length: 81 }, (_, i) => `2026-01-${String(i).padStart(3, '0')}`);
const spyR = i => 0.01 * Math.sin(i * 1.3);
const indR = i => 0.01 * Math.cos(i * 2.9 + 0.4);
const prices = {};
const px = { SPY: 100, TWIN: 50, LEV: 20, IND: 30 };
days.forEach((d, i) => {
  if (i) {
    px.SPY *= 1 + spyR(i); px.TWIN *= 1 + spyR(i); px.LEV *= 1 + 2 * spyR(i); px.IND *= 1 + indR(i);
  }
  prices[d] = Object.fromEntries(Object.entries(px).map(([t, c]) => [t, [c, c]]));
});
const rets = Desk.dailyReturns(prices, ['SPY', 'TWIN', 'LEV', 'IND'], 60);
ok(Object.keys(rets.SPY).length === 60, 'dailyReturns keeps the last 60 returns');

const s = Desk.pairStats(rets.LEV, rets.SPY);
near(s.cov / s.varB, 2, 1e-9, 'beta of a 2x copy is 2');
near(s.corr, 1, 1e-9, 'correlation of a 2x copy is 1');
ok(Desk.pairStats(rets.SPY, {}, 20) === null, 'pairStats needs enough common days');

const c = Desk.concentration(rets, ['SPY', 'TWIN', 'LEV']);
near(c.avgCorr, 1, 1e-9, 'three copies of the market are fully correlated');
near(c.effective, 1, 1e-9, 'three copies of the market are one bet');

// Long SPY + short TWIN with equal ATR is a perfect hedge: no net, no beta, no risk.
const hedge = Desk.book([
  { ticker: 'SPY', bias: 'bull', close: 100, atr14: 10 },
  { ticker: 'TWIN', bias: 'bear', close: 50, atr14: 5 },
], rets);
near(hedge.gross, 0.2, 1e-9, '1% risk per ATR at ATR 10% of price = 10% each');
near(hedge.net, 0, 1e-12, 'long and short of the same size net to zero');
near(hedge.betaNet, 0, 1e-9, 'perfect hedge has no beta');
near(hedge.volDaily, 0, 1e-9, 'perfect hedge has no daily risk');

// All short the market: beta-adjusted net = -(w_spy*1 + w_lev*2).
const shorts = Desk.book([
  { ticker: 'SPY', bias: 'bear', close: 100, atr14: 10 },
  { ticker: 'LEV', bias: 'bear', close: 20, atr14: 2 },
  { ticker: 'IND', bias: 'neutral', close: 30, atr14: 1 },
], rets);
ok(shorts.nShort === 2 && shorts.nLong === 0, 'neutral calls are not positions');
near(shorts.betaNet, -0.3, 1e-9, 'beta-adjusted net counts LEV twice');
near(shorts.effectiveBets, 1, 1e-9, 'two shorts on the same driver are one bet');
near(shorts.var95, 1.645 * shorts.volDaily, 1e-12, 'VaR 95% is 1.645 daily sd');

// Caps: ATR tiny -> each wants 100%, capped at 15% each, sector cap 40% shared pro rata, gross 100%.
const capped = Desk.book([
  { ticker: 'A', sector: 'Tech', bias: 'bull', close: 10, atr14: 0.01 },
  { ticker: 'B', sector: 'Tech', bias: 'bull', close: 10, atr14: 0.01 },
  { ticker: 'C', sector: 'Tech', bias: 'bull', close: 10, atr14: 0.01 },
  { ticker: 'D', sector: 'Tech', bias: 'bull', close: 10, atr14: 0.01 },
], {});
near(capped.gross, 0.4, 1e-9, 'sector cap 40% binds');
ok(capped.positions.every(p => Math.abs(p.weight - 0.1) < 1e-9), 'sector cap is shared pro rata, not first come');
ok(capped.volDaily === null && capped.effectiveBets === null, 'no price history means no risk numbers, not zero');

if (failures) { console.error(`${failures} desk check(s) failed`); process.exit(1); }
console.log('desk checks OK');
