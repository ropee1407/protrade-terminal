// Rebuilds tests/support/api.json: the part of Roblox's public API dump that the game
// touches. The test runtime uses it to reject wrong class, property and enum names.
//   node tools/update-api.mjs path/to/Mini-API-Dump.json
// The dump comes from https://github.com/MaximumADHD/Roblox-Client-Tracker
import { readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const dump = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const files = (dir) => readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
	const path = join(dir, entry.name);
	return entry.isDirectory() ? files(path) : path.endsWith('.luau') ? [path] : [];
});
const text = [...files(join(root, 'src')), ...files(join(root, 'tests'))].map((path) => readFileSync(path, 'utf8')).join('\n');

const classes = new Map(dump.Classes.map((entry) => [entry.Name, entry]));
const wanted = new Set(['DataModel', 'Workspace', 'Terrain', 'Camera', 'Player', 'PlayerGui', 'PlayerScripts', 'ModuleScript', 'Script', 'LocalScript', 'Model', 'Part', 'Humanoid', 'Motor6D', 'Folder', 'StarterPlayer', 'StarterPlayerScripts', 'Tween', 'Mouse', 'InputObject', 'DataStoreKeyInfo', 'Animator', 'MeshPart']);
for (const [, name] of text.matchAll(/\bMethods\.(\w+)/g)) if (classes.has(name)) wanted.add(name);
for (const [, name] of text.matchAll(/["'](\w+)["']/g)) if (classes.has(name)) wanted.add(name);
for (const name of [...wanted]) {
	for (let entry = classes.get(name); entry; entry = classes.get(entry.Superclass)) wanted.add(entry.Name);
}
const out = { Classes: {}, Enums: {} };
for (const name of [...wanted].sort()) {
	const entry = classes.get(name);
	const members = {};
	for (const member of entry.Members) {
		const security = typeof member.Security === 'string' ? member.Security : member.Security?.Read;
		if (security && security !== 'None') continue;
		if (member.MemberType === 'Property') {
			const locked = (member.Tags ?? []).includes('ReadOnly') || (member.Security?.Write ?? 'None') !== 'None';
			members[member.Name] = ['P', `${member.ValueType.Category}:${member.ValueType.Name}`, member.Default ?? '', locked ? 1 : 0];
		} else {
			members[member.Name] = [{ Function: 'F', Event: 'E', Callback: 'C' }[member.MemberType]];
		}
	}
	out.Classes[name] = { Super: entry.Superclass, Members: members, Locked: (entry.Tags ?? []).includes('NotCreatable') };
}
const enums = new Set(['KeyCode', 'UserInputType', 'UserInputState', 'Material', 'PartType', 'HumanoidStateType', 'HumanoidRigType']);
for (const [, name] of text.matchAll(/Enum\.(\w+)/g)) enums.add(name);
for (const entry of Object.values(out.Classes)) {
	for (const [tag, type] of Object.values(entry.Members)) if (tag === 'P' && type.startsWith('Enum:')) enums.add(type.slice(5));
}
for (const entry of dump.Enums) {
	if (enums.has(entry.Name)) out.Enums[entry.Name] = Object.fromEntries(entry.Items.map((item) => [item.Name, item.Value]));
}
writeFileSync(join(root, 'tests/support/api.json'), JSON.stringify(out));
console.log(`${Object.keys(out.Classes).length} classes, ${Object.keys(out.Enums).length} enums`);
