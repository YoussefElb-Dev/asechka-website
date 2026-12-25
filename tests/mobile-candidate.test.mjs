import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile, mkdir, mkdtemp, rm, writeFile, readdir } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
const workflow=await readFile(new URL('../.github/workflows/mobile-builds.yml',import.meta.url),'utf8');

test('QA branch packages APK and IPA after shared tests and never pushes Android updates',()=>{
  assert.match(workflow,/branches: \[main, 'release\/asechka-3\.3\.1-b64'\]/);
  // Packaging only: simulator, emulator and browser check jobs were removed to cut run time.
  assert.doesNotMatch(workflow,/^  iphone_checks:|^  android_checks:|^  browser_checks:/m);
  assert.doesNotMatch(workflow,/full_checks|ios_test_scope/);
  assert.match(workflow,/^  backend:/m);
  assert.match(workflow,/^  android:/m);
  assert.match(workflow,/^  iphone:/m);
  assert.match(workflow,/name: Asechka-iPhone-IPA/);
  assert.match(workflow,/name: Asechka-Android-/);
  assert.doesNotMatch(workflow,/git push|contents: write|publish-android-update\.mjs/);
  assert.equal((workflow.match(/node scripts\/prepare-native-package\.mjs/g)||[]).length,2);
});

test('QA packaging removes personal defaults from a throwaway staging tree, leaving artwork and games intact',async t=>{
  const {prepare}=await import('../scripts/prepare-native-package.mjs');
  const root=await mkdtemp(join(tmpdir(),'asechka-bundle-'));
  t.after(()=>rm(root,{recursive:true,force:true,maxRetries:5}));
  for(const dir of ['photos','games','quote-backgrounds'])await mkdir(join(root,dir));
  for(const path of ['photos/personal.jpg','memories.json','journal.json','keepsakes.json','games/manifest.json','quote-backgrounds/cloud.png','artwork.png'])await writeFile(join(root,path),'fixture');
  await prepare(root);
  const read=async path=>readFile(join(root,path),'utf8');
  assert.deepEqual(JSON.parse(await read('memories.json')).photos,[]);
  assert.deepEqual(JSON.parse(await read('memories.json')).quotes,[]);
  for(const path of ['journal.json','keepsakes.json'])assert.doesNotMatch(await read(path),/fixture/);
  assert.ok(!(await readdir(root)).includes('photos'));
  for(const path of ['games/manifest.json','quote-backgrounds/cloud.png','artwork.png'])assert.equal(await read(path),'fixture');
});

test('packaging helper refuses to run on a development checkout',async()=>{
  const {candidateRoot}=await import('../scripts/prepare-native-package.mjs');
  assert.throws(()=>candidateRoot('ios',{}));
  assert.throws(()=>candidateRoot('unknown',{GITHUB_ACTIONS:'true',GITHUB_WORKSPACE:process.cwd()}));
});

test('disposable Android emulator invokes actual native instrumentation and honors failures',async()=>{
  const script=await readFile(new URL('../scripts/android-qa.sh',import.meta.url),'utf8');
  assert.ok(script.includes('adb reverse tcp:4777 tcp:4777'));
  for (const suite of ['NativeTests','GamesFeatureChecks']) assert.ok(script.includes(suite));
  assert.ok(script.includes('INSTRUMENTATION_CODE: -1') && script.includes('PASS:'));
  assert.doesNotMatch(script,/workers\.dev|git push/);
});
