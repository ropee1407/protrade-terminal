// Runs the game's own code outside Studio, in the plain Luau command line.
//   node tests/run.mjs [name...]     e.g. node tests/run.mjs combat raids
// Needs the `luau` binary on PATH or in $LUAU (https://github.com/luau-lang/luau/releases).
import { readFileSync, writeFileSync, readdirSync, mkdtempSync, existsSync } from 'node:fs';
import { join, dirname, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawn, spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';

export const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const walk = (dir) => existsSync(dir) ? readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
	const path = join(dir, entry.name);
	return entry.isDirectory() ? walk(path) : path.endsWith('.luau') ? [path] : [];
}) : [];
const read = (path) => readFileSync(join(root, path), 'utf8');

function long(text) {
	let level = '=';
	while (text.includes(`]${level}]`)) level += '=';
	return `[${level}[\n${text}]${level}]`;
}
const quote = (text) => JSON.stringify(text).replace(/\\u([0-9a-f]{4})/gi, '\\u{$1}').replace(/\\([bf])/g, (_, c) => (c === 'b' ? '\\8' : '\\12'));
function literal(value) {
	if (Array.isArray(value)) return `{${value.map(literal).join(',')}}`;
	if (value && typeof value === 'object') return `{${Object.entries(value).map(([key, item]) => `[${quote(key)}]=${literal(item)}`).join(',')}}`;
	return typeof value === 'string' ? quote(value) : JSON.stringify(value) ?? 'nil';
}

// Everything in one chunk: the runtime, the game's files, the test helpers, the test.
export function bundle(testSource) {
	const mounts = { ReplicatedStorage: 'ReplicatedStorage', ServerScriptService: 'ServerScriptService', StarterPlayerScripts: 'StarterPlayer/StarterPlayerScripts' };
	const scripts = walk(join(root, 'src')).sort().map((path) => {
		const [top, ...rest] = relative(join(root, 'src'), path).split(/[\\/]/);
		const file = [mounts[top], ...rest].join('/');
		const kind = file.endsWith('.server.luau') ? 'Script' : file.endsWith('.client.luau') ? 'LocalScript' : 'ModuleScript';
		return `Roblox.addScript(${JSON.stringify(file.replace(/(\.server|\.client)?\.luau$/, ''))}, "${kind}", ${long(readFileSync(path, 'utf8'))})`;
	});
	return [
		`API = ${literal(JSON.parse(read('tests/support/api.json')))}`,
		`TYPES = (function()\n${read('tests/support/types.luau')}\nend)()`,
		`Roblox = (function()\n${read('tests/support/roblox.luau')}\nend)()`,
		'for name, value in TYPES do getfenv(0)[name] = value end',
		'Enum, workspace, game = Roblox.Enum, Roblox.workspace, Roblox.game',
		...scripts,
		`Harness = (function()\n${read('tests/support/harness.luau')}\nend)()`,
		testSource,
	].join('\n');
}

function write(source) {
	const file = join(mkdtempSync(join(tmpdir(), 'runeseas-')), 'bundle.luau');
	writeFileSync(file, source);
	return file;
}
const luau = process.env.LUAU ?? 'luau';
export function execute(source, options = {}) {
	return spawnSync(luau, ['-O2', write(source)], { encoding: 'utf8', maxBuffer: 1 << 30, ...options });
}
const start = (source) => new Promise((done) => {
	const child = spawn(luau, ['-O2', write(source)]);
	let text = '';
	child.stdout.on('data', (part) => { text += part; });
	child.stderr.on('data', (part) => { text += part; });
	child.on('error', (problem) => done({ status: 1, text: problem.message }));
	child.on('close', (status) => done({ status, text }));
});

if (process.argv[1] === fileURLToPath(import.meta.url)) {
	const only = process.argv.slice(2);
	const tests = readdirSync(join(root, 'tests')).filter((name) => name.endsWith('.test.luau') && (!only.length || only.some((word) => name.startsWith(word)))).sort();
	let failed = 0;
	await Promise.all(tests.map(async (name) => {
		const started = Date.now();
		const { status, text } = await start(bundle(`${read(`tests/${name}`)}\nHarness.finish()`));
		const good = status === 0 && text.includes('ALL PASSED');
		if (!good) failed += 1;
		console.log(`${good ? 'ok  ' : 'FAIL'} ${name} (${((Date.now() - started) / 1000).toFixed(1)} s)\n${text.trim().split('\n').map((line) => `     ${line}`).join('\n')}`);
	}));
	console.log(failed ? `${failed} of ${tests.length} files failed` : `${tests.length} files passed`);
	process.exit(failed ? 1 : 0);
}
