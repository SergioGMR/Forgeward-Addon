import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { checkedZip, safePath } from './release.mjs';
const root = fileURLToPath(new URL('../', import.meta.url));
const version = JSON.parse(readFileSync(join(root, 'package.json'))).version;
const dest = join(root, 'site/downloads');
const hashes = [];
const files = new Map();
for (const [dir, sums, names] of [
  [join(root, 'dist'), 'SHA256SUMS-addon.txt', ['Addon.zip','Addon-Update.zip','Companion-Sync.zip']],
  [resolve(root, process.argv[2] || '../Forgeward-Companion/dist'), 'SHA256SUMS.txt', ['Win64-Setup.exe','Win64-Portable.zip']]
]) {
  const expected = readFileSync(join(dir,sums),'utf8').trim().split(/\r?\n/);
  for(const name of names){
    const key='Forgeward-'+version+'-'+name;
    const bytes=readFileSync(join(dir,key));
    const hash=createHash('sha256').update(bytes).digest('hex')+'  '+key;
    if(!expected.includes(hash))throw Error('Checksum mismatch: '+key);
    hashes.push(hash);files.set(key,bytes);
  }
}
mkdirSync(dest,{recursive:true});
for(const [key,bytes] of files)writeFileSync(join(dest,key),bytes);
writeFileSync(join(dest,'SHA256SUMS.txt'),hashes.join('\n')+'\n');
console.log('Verified and staged '+files.size+' downloads');

// Only distribute the named web assets and the five verified builds.
const contents = {};
const assets = [
  'Forgeward-400.png', 'hero.jpg', 'addon.jpg', 'companion.jpg',
  '01-route.jpg', '02-arrow.jpg', '03-flight.jpg', 'OFL.txt',
  ...['Regular','SemiBold','Bold'].map(weight => 'Manrope-'+weight+'.ttf'),
  ...['now','strategy','upgrades'].flatMap(page =>
    ['es','en'].map(lang => 'data-'+page+'-'+lang+'-1280.png'))
];
for(const name of ['index.html','app.js','style.css',...assets.map(asset => 'assets/'+asset)]) {
  contents[name] = readFileSync(safePath(join(root,'site'),name));
}
if(!contents['app.js'].toString().includes('Forgeward-'+version+'-')) {
  throw Error('Update the download links in site/app.js for '+version);
}
for(const [key,bytes] of files) contents['downloads/'+key] = bytes;
contents['downloads/SHA256SUMS.txt'] = Buffer.from(hashes.join('\n')+'\n');
const output = safePath(join(root,'dist'),'Forgeward-Web-'+version+'.zip');
writeFileSync(output, checkedZip(contents));
console.log('Verified '+Object.keys(contents).length+' files in '+output);

