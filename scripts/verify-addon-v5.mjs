// Read-only inputs. Use only a newly allocated temporary directory for the install rehearsal.
import assert from 'node:assert/strict';
import { readFileSync, mkdirSync, writeFileSync, mkdtempSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve, sep } from 'node:path';
import { createHash } from 'node:crypto';
import { unzipSync, strFromU8 } from 'fflate';

const hash = data => createHash('sha256').update(data).digest('hex');
const temp = mkdtempSync(join(tmpdir(), 'flai-v5-'));
const sync = 'ForeverLevelAI_Sync/Data.lua';
const readZip = (dir, filename) => {
  const sums = readFileSync(join(dir,'SHA256SUMS-addon.txt'),'utf8').trim().split(/\r?\n/);
  const bytes = readFileSync(join(dir, filename));
  assert(sums.includes(hash(bytes)+'  '+filename));
  return unzipSync(bytes);
};
function install(dir, files) {
  for (const [file, bytes] of Object.entries(files)) {
    assert(/^ForeverLevelAI(?:_\w+)?\/[\w./-]+$/.test(file));
    const path = resolve(dir,file);
    assert(path.startsWith(dir+sep));
    mkdirSync(resolve(path,'..'),{recursive:true});
    writeFileSync(path,bytes);
    assert.equal(hash(readFileSync(path)),hash(bytes));
  }
}
function manifest(dir, files, count = 12) {
  const toc = Object.keys(files).filter(f=>f.endsWith('.toc'));
  assert.equal(toc.length,count);
  for (const file of toc) {
    const [folder] = file.split('/');
    const source = strFromU8(files[file]);
    assert.match(source,/## Interface: 16001/);
    if (folder.match(/_Q0[1-7]$/)) assert.match(source,/## LoadOnDemand: 1/i);
    for (const raw of source.split(/\r?\n/)) {
      const line = raw.trim();
      if (line && !line.startsWith('#')) assert(existsSync(join(dir,folder,line.replaceAll('\\','/'))),line);
    }
  }
  for(const name of ['Alianza','Horda','ZulFarrak','Sidebar']) {
    const key='ForeverLevelAI/Media/'+name+'.tga';
    assert.equal(files[key].length,131090);
    assert.equal(hash(files[key]),hash(readFileSync(join('addon',key))));
  }
  for (const module of ['Travel/Departures','Travel/Itinerary','Travel/Journey','UI/Journey']) {
    const key='ForeverLevelAI/'+module+'.lua';
    assert.equal(hash(files[key]),hash(readFileSync(join('addon',key))),key);
    assert(strFromU8(files['ForeverLevelAI/ForeverLevelAI.toc']).includes(module+'.lua'));
  }
  const quest=strFromU8(files['ForeverLevelAI_Compendium_Q05/Data/Quests.lua'])
    .split(/\r?\n/).find(line=>line.startsWith('Quests[7724] ='));
  assert(quest && !quest.includes('synthetic=true') && quest.includes('starterNpcId=14627'));
  assert.match(quest,/count=20,targetId=5858/);
  assert.equal(quest.match(/mapId=1427\b/g)?.length,6);
  assert.equal(quest.match(/x=38\.6,y=27\.8/g)?.length,2);
}
const version = JSON.parse(readFileSync('package.json','utf8')).version;
const stem = 'Forgeward-'+version+'-Addon';
const full = readZip('dist',stem+'.zip'), update = readZip('dist',stem+'-Update.zip');
assert.match(strFromU8(full[sync]),/recommendations = \{\}/);
assert(!(sync in update));
assert.deepEqual(Object.keys(full).filter(k=>k!==sync),Object.keys(update));
for (const k in update) assert.equal(hash(full[k]),hash(update[k]));
const clean=join(temp,'fresh'), upgraded=join(temp,'upgrade');
const managed = readZip('dist','Forgeward-'+version+'-CurseForge.zip');
const bridge = readZip('dist','Forgeward-'+version+'-Companion-Sync.zip');
const inboxFolder = 'ForeverLevelAI_Sync/';
assert.deepEqual(Object.keys(managed), Object.keys(full).filter(k=>!k.startsWith(inboxFolder)));
assert(Object.keys(bridge).every(k=>k.startsWith(inboxFolder)));
for(const k in full) assert.deepEqual(managed[k] ?? bridge[k], full[k]);
const client = join(temp,'managed');
install(client, managed);
manifest(client,managed,11);
assert(!existsSync(join(client,inboxFolder)));
install(client,bridge);
const marker = Buffer.from('-- Simulated player inbox');
install(client,{[sync]:marker});
install(client,managed);
assert.deepEqual(readFileSync(join(client,sync)),marker);
manifest(client,full);
install(clean,full);
manifest(clean,full);
if (process.argv[2]) {
  const dir = resolve(process.argv[2]);
  const previous = readZip(dir,existsSync(join(dir,stem+'.zip')) ? stem+'.zip' : 'Forever-Leveling-AI-'+version+'-Addon.zip');
  install(upgraded,previous);
  const rollback=join(temp,'rollback');
  install(rollback,previous);
  for (const k in previous) assert.equal(hash(readFileSync(join(rollback,k))),hash(previous[k]));
}
const sentinel = Buffer.from('-- Synthetic inbox for upgrade rehearsal\n');
install(upgraded,{[sync]:sentinel});
install(upgraded,update);
assert.deepEqual(readFileSync(join(upgraded,sync)),sentinel);
manifest(upgraded,update);
console.log('Verified packages', {fresh:Object.keys(full).length, update:Object.keys(update).length, rollback:Boolean(process.argv[2])});
