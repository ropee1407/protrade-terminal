// How long the road from level 1 to the cap takes a plain player, measured on the real server code.
//   node tools/levelling.mjs [seconds per level sampled, default 100]
import { readFileSync } from 'node:fs';
import { spawn } from 'node:child_process';
import { writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir, availableParallelism } from 'node:os';
import { join } from 'node:path';
import { bundle, root } from '../tests/run.mjs';

const seconds = Number(process.argv[2] ?? 100);
const levels = [1, 4, 8, 15, 30, 50, 70, 90, 115, 150, 195, 250, 300, 350, 425, 500, 600, 700, 775, 850, 950, 1050, 1150, 1250, 1375, 1500, 1625, 1750, 1875, 2000, 2200, 2499];
const lanes = Array.from({ length: Math.min(4, availableParallelism()) }, () => []);
levels.forEach((level, index) => lanes[index % lanes.length].push(level));
const script = readFileSync(join(root, 'tools/levelling.luau'), 'utf8');
const rows = (await Promise.all(lanes.map((lane) => new Promise((done, fail) => {
	const file = join(mkdtempSync(join(tmpdir(), 'runeseas-')), 'bundle.luau');
	writeFileSync(file, bundle(`LEVELS = {${lane}} SECONDS = ${seconds}\n${script}`));
	const child = spawn(process.env.LUAU ?? 'luau', ['-O2', file]);
	let text = '';
	child.stdout.on('data', (part) => { text += part; });
	child.stderr.on('data', (part) => { text += part; });
	child.on('close', (status) => (status === 0 ? done(text) : fail(new Error(text.slice(-2000)))));
})))).join('\n').split('\n').filter((line) => line.startsWith('ROW ')).map((line) => {
	const [, level, mob, blade, , minutes, gold, quests, kills, deaths, lowest] = line.split(' ');
	return { level: +level, mob, blade, minutes: +minutes, gold: +gold, quests: +quests, kills: +kills, deaths: +deaths, lowest: +lowest };
}).sort((a, b) => a.level - b.level);

let total = 0;
let purse = 0;
let row = 0;
const at = {};
for (let level = 1; level < 2500; level++) {
	at[level] = [total, purse];
	while (row < rows.length - 2 && rows[row + 1].level <= level) row += 1;
	const [a, b] = [rows[row], rows[row + 1]];
	const share = Math.min(1, (level - a.level) / (b.level - a.level));
	const minutes = a.minutes + (b.minutes - a.minutes) * share;
	total += minutes;
	purse += minutes * (a.gold + (b.gold - a.gold) * share);
}
console.log('level  monster            blade            min/level  gold/min  quests kills deaths  lowest hp  hours so far  gold so far');
for (const r of rows) {
	const [spent, gold] = at[r.level] ?? [total, purse];
	console.log(`${String(r.level).padStart(5)}  ${r.mob.padEnd(17)}  ${r.blade.padEnd(15)}  ${r.minutes.toFixed(2).padStart(9)}  ${String(r.gold).padStart(8)}  ${String(r.quests).padStart(6)} ${String(r.kills).padStart(5)} ${String(r.deaths).padStart(6)}  ${(r.lowest * 100).toFixed(0).padStart(8)}%  ${(spent / 60).toFixed(1).padStart(12)}  ${Math.round(gold).toLocaleString('en')}`);
}
console.log(`Level 1 to 2500: ${(total / 60).toFixed(0)} hours, ${Math.round(purse).toLocaleString('en')} gold earned`);
