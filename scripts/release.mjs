// Release archives are allowlists. In particular, never read the developer's sync inbox.
import { createHash } from 'node:crypto';
import { existsSync, lstatSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { unzipSync, zipSync } from 'fflate';

const root = realpathSync(fileURLToPath(new URL('../', import.meta.url)));
const dist = join(root, 'dist');
const version = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8')).version;
const stem = 'Forgeward-' + version;
const main = 'ForeverLevelAI';
const sync = main + '_Sync';
const addons = [
  main, main + '_Compendium',
  ...Array.from({ length: 7 }, (_, i) => main + '_Compendium_Q0' + (i + 1)),
  main + '_Locale_enUS', main + '_Locale_esES', sync,
];
const media = [
  'Media/Forgeward.tga', 'Media/Alianza.tga', 'Media/Horda.tga', 'Media/ZulFarrak.tga', 'Media/Sidebar.tga',
  'Media/Arrow.tga', 'Media/Compass.tga', 'Media/Dot.tga', 'Media/Lock.tga', 'Media/Unlock.tga', 'Media/White8.tga',
  'Media/Fonts/OFL.txt',
  'Media/Fonts/Manrope-Bold.ttf', 'Media/Fonts/Manrope-Regular.ttf', 'Media/Fonts/Manrope-SemiBold.ttf',
];
const emptyInbox = '-- Forgeward - Empty inbox for a new installation\nForeverLevelAI_SyncData = { version = 1, recommendations = {} }\n';
const digest = data => createHash('sha256').update(data).digest('hex');

export function safePath(base, name) {
  // Keep the Windows rules for leading/trailing dots, separators and drives.
  if (name.split('/').some(s => !/^[\w-](?:[\w .-]*[\w-])?$/.test(s))) {
    throw new Error('Invalid archive path: ' + name);
  }
  const file = resolve(base, name);
  if (!file.startsWith(base + sep) || (existsSync(file) && (lstatSync(file).isSymbolicLink() || realpathSync(file) !== file))) {
    throw new Error('Unexpected link in release input or output: ' + name);
  }
  return file;
}

function source(name, base = root) {
  const data = readFileSync(safePath(base, name));
  if (!data.length) throw new Error('Empty file: ' + name);
  return data;
}

export function addonFiles(update = false, base = root) {
  const files = Object.create(null);
  for (const name of addons) {
    const include = file => {
      const key = name + '/' + file;
      if (files[key]) throw new Error('Duplicate addon file: ' + key);
      files[key] = name === sync && file === 'Data.lua' ? Buffer.from(emptyInbox) : source('addon/' + key, base);
      return files[key];
    };
    const toc = include(name + '.toc').toString('utf8').replace(/^\uFEFF/, '').split(/\r?\n/).map(line => line.trim());
    if (!toc.includes('## Interface: 16001') || !toc.includes('## Version: ' + version)) {
      throw new Error('Interface/version mismatch: ' + name);
    }
    const lua = toc.filter(line => line && !line.startsWith('#')).map(line => line.replaceAll('\\', '/'));
    if (!lua.length || lua.some(file => !file.endsWith('.lua')) || (name === sync && lua.join() !== 'Data.lua')) {
      throw new Error('Unexpected TOC manifest: ' + name);
    }
    // Updates ship the Sync manifest so its group, icon and locales stay
    // aligned. Only a fresh install may create the player's Data.lua.
    if (!update || name !== sync) lua.forEach(include);
    if (name === main || name.startsWith(main + '_Compendium')) include('NOTICE.txt');
    if (name === main) {
      include('COPYING.txt');
      media.forEach(include);
    }
  }
  files[main + '/LICENSE.txt'] = source('LICENSE', base);
  files[main + '/NOTICE.md'] = source('NOTICE.md', base);

  return files;
}

// Local wall time is intentional. ZIP stores a timezone-free DOS date.
export function checkedZip(files) {
  const ordered = Object.fromEntries(Object.keys(files).sort().map(key => [key, files[key]]));
  const zip = zipSync(ordered, { level: 7, mtime: new Date(2000, 0, 1, 0, 0, 0) });
  const result = unzipSync(zip);
  if (Object.keys(result).length !== Object.keys(ordered).length) throw new Error('ZIP file count mismatch');
  for (const [name, original] of Object.entries(ordered)) {
    if (!result[name] || !Buffer.from(result[name]).equals(original)) throw new Error('Corrupt ZIP: ' + name);
  }
  return zip;
}

// A manifest can add Lua files, so check content as well as the release
// allowlist. Report only the path, never a matched credential.
const credentialMarkers = [
  /\bsk-(?:ant-|proj-)?[a-zA-Z0-9_-]{20,}/,
  /-----BEGIN [A-Z ]*PRIVATE KEY-----/,
  /\bBearer\s+[a-z0-9._~+/-]{12,}/i,
  /(?:api[_-]?key|client[_-]?secret|access[_-]?token|refresh[_-]?token|password|FLAI_SESSION|FLAI_MCP_TOKEN)["'\]]*\s*[:=]\s*["']?[a-z0-9._~+/=-]{8,}/i,
];

function checkPublicAddonFile(path, bytes) {
  const [folder, ...parts] = path.split('/');
  if (!addons.includes(folder) || parts.some(p => !p || p.startsWith('.')) ||
      /(?:^|\/)(?:SavedVariables|WTF|AppData)(?:\/|$)/i.test(path) ||
      !(/\.(?:lua|toc|md|txt)$/i.test(path) || (folder === main && media.includes(parts.join('/'))))) {
    throw new Error('Unexpected public addon file: ' + path);
  }
  const content = Buffer.from(bytes).toString('latin1').replaceAll('\0', '');
  if (credentialMarkers.some(marker => marker.test(content))) {
    throw new Error('Possible credential in addon file: ' + path);
  }
}

export function splitForCurseForge(full) {
  // Keep the entire writable inbox folder outside the manager's ownership.
  const managed = Object.create(null), bridge = Object.create(null);
  for (const [path, bytes] of Object.entries(full)) {
    checkPublicAddonFile(path, bytes);
    (path.startsWith(sync + '/') ? bridge : managed)[path] = bytes;
  }
  bridge[sync + '/LICENSE.txt'] = full[main + '/LICENSE.txt'];
  bridge[sync + '/NOTICE.md'] = full[main + '/NOTICE.md'];
  return { managed, bridge };
}

function release() {
  mkdirSync(dist, { recursive: true });
  if (realpathSync(dist) !== dist) throw new Error('Dist is linked outside the repository');
  const sums = [];
  function write(name, data) {
    const target = safePath(dist, name);
    writeFileSync(target, data);
    const hash = digest(data);
    if (digest(readFileSync(target)) !== hash) throw new Error('Write failed: ' + name);
    console.log(name + ' (' + (data.length / 1048576).toFixed(2) + ' MiB)');
    sums.push(hash + '  ' + name);
  }
  const full = addonFiles();
  const { managed, bridge } = splitForCurseForge(full);
  write(stem + '-CurseForge.zip', checkedZip(managed));
  write(stem + '-Companion-Sync.zip', checkedZip(bridge));
  for (const update of [false, true]) {
    write(stem + (update ? '-Addon-Update.zip' : '-Addon.zip'), checkedZip(update ? addonFiles(true) : full));
  }
  writeFileSync(safePath(dist, 'SHA256SUMS-addon.txt'), sums.join('\n') + '\n');
}
if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) release();
