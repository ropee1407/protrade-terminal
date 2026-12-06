// Static checks for the dashboard and data files (run: node tests/check_web.js).
// - every data/**/*.json parses as strict JSON (a trailing comma once took the pipeline down)
// - every inline <script> in index.html / protrade_terminal.html is valid JavaScript
// - functions and element ids listed in data/changelog.json still exist in index.html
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

const index = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
const changelog = JSON.parse(fs.readFileSync(path.join(root, 'data', 'changelog.json'), 'utf8'));
for (const id of changelog.required_ids || []) {
  if (!index.includes(`id="${id}"`)) fail(`index.html is missing required element id "${id}"`);
}
for (const fn of changelog.required_functions || []) {
  if (!new RegExp(`function\\s+${fn}\\s*\\(`).test(index)) fail(`index.html is missing required function ${fn}()`);
}
if (/protrade_api_key['"]\s*,\s*\$\(/.test(index)) fail('index.html stores an API key in localStorage again');

if (failures) { console.error(`${failures} check(s) failed`); process.exit(1); }
console.log('web checks OK');
