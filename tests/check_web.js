// Static checks for the dashboard and data files (run: node tests/check_web.js).
// - every data/**/*.json parses as strict JSON (a trailing comma once took the pipeline down)
// - every inline <script> in index.html / protrade_terminal.html, desk.js and every js/*.js file is valid JavaScript
// - functions and element ids listed in data/changelog.json still exist in index.html or js/
// - (v4.16) index.html loads every js/*.js file, and every local script/stylesheet URL ends in ?v=<changelog version>,
//   so a release never pairs new markup with old cached code (GitHub Pages lets browsers cache files for 10 minutes)
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
let failures = 0;
const fail = (msg) => { failures++; console.error('FAIL ' + msg); };

function walk(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = path.join(dir, e.name);
    return e.isDirectory() ? walk(p) : [p];
  });
}

const jsonFiles = walk(path.join(root, 'data')).filter((p) => p.endsWith('.json'));
for (const f of jsonFiles) {
  try { JSON.parse(fs.readFileSync(f, 'utf8')); } catch (e) { fail(`${path.relative(root, f)}: ${e.message}`); }
}
console.log(`checked ${jsonFiles.length} JSON files`);

for (const page of ['index.html', 'protrade_terminal.html']) {
  const html = fs.readFileSync(path.join(root, page), 'utf8');
  const re = /<script>([\s\S]*?)<\/script>/g;
  let m, i = 0;
  while ((m = re.exec(html))) {
    i++;
    try { new Function(m[1]); } catch (e) { fail(`${page} inline script #${i}: ${e.message}`); }
  }
  console.log(`checked ${i} inline scripts in ${page}`);
}

const jsDir = path.join(root, 'js');
const jsFiles = fs.readdirSync(jsDir).filter((f) => f.endsWith('.js')).sort();
for (const f of ['desk.js', ...jsFiles.map((f) => 'js/' + f)]) {
  try { new Function(fs.readFileSync(path.join(root, f), 'utf8')); } catch (e) { fail(`${f}: ${e.message}`); }
}
console.log(`checked ${jsFiles.length + 1} script files`);

const index = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
const code = [index, ...jsFiles.map((f) => fs.readFileSync(path.join(jsDir, f), 'utf8'))].join('\n');
const changelog = JSON.parse(fs.readFileSync(path.join(root, 'data', 'changelog.json'), 'utf8'));
for (const id of changelog.required_ids || []) {
  if (!code.includes(`id="${id}"`)) fail(`dashboard is missing required element id "${id}"`);
}
for (const fn of changelog.required_functions || []) {
  if (!new RegExp(`function\\s+${fn}\\s*\\(`).test(code)) fail(`dashboard is missing required function ${fn}()`);
}
if (/protrade_api_key['"]\s*,\s*\$\(/.test(code)) fail('dashboard stores an API key in localStorage again');

const want = String(changelog.version).replace(/^v/, '');
const local = [...index.matchAll(/(?:src|href)="((?![a-z]+:|\/\/)[^"?]+\.(?:js|css))(?:\?v=([^"]*))?"/g)];
for (const [, file, v] of local) {
  if (!fs.existsSync(path.join(root, file))) fail(`index.html loads ${file}, which does not exist`);
  if (v !== want) fail(`index.html loads ${file} with ?v=${v || '(none)'}; it must be ?v=${want} (the changelog version)`);
}
for (const f of jsFiles) if (!local.some(([, file]) => file === 'js/' + f)) fail(`js/${f} is not loaded by index.html`);
console.log(`checked ${local.length} local script/style URLs for ?v=${want}`);

// v4.17: every font the served stylesheets point at exists (scripts/vendor_assets.py writes them)
for (const css of ['assets/fonts.css', 'assets/icons.css']) {
  const text = fs.readFileSync(path.join(root, css), 'utf8');
  for (const [, u] of text.matchAll(/url\(["']?([^)"']+)["']?\)/g)) {
    if (!/^[a-z]+:/.test(u) && !fs.existsSync(path.join(root, 'assets', u))) fail(`${css} points at assets/${u}, which does not exist`);
  }
}

if (failures) { console.error(`${failures} check(s) failed`); process.exit(1); }
console.log('web checks OK');
