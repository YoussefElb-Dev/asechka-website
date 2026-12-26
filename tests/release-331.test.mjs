import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFile} from 'node:fs/promises';
import {APP_VERSION} from '../server/health-api.js';
const text = path=>readFile(new URL('../'+path,import.meta.url),'utf8');
const sw = await text('dist/sw.js');
const home = await text('dist/index.html');
const iosHeart = await text('mobile/ios/Sources/HeartRain.swift');
const androidHome = await text('mobile/android/app/src/main/java/app/asechka/android/HomeExtras.java');
function worker() {
  const handlers={},removed=[],writes=[],notices=[];
  const caches={keys:async()=>['asechka-shell-v331','asechka-shell-v332','other-app','asechka-shell-v333'],delete:async k=>removed.push(k),open:async()=>({put:async r=>writes.push(r.url),match:async()=>null}),match:async()=>null};
  const self={location:{origin:'https://local.example'},clients:{claim:async()=>{}},registration:{showNotification:async(title,body)=>notices.push({title,body})},addEventListener:(key,handler)=>handlers[key]=handler};
  vm.runInNewContext(sw,{self,caches,URL,Response,fetch:async()=>new Response('<p>fixture</p>',{headers:{'Content-Type':'text/html'}})});
  async function emit(type,evt={}){const promises=[];handlers[type]({...evt,waitUntil:x=>promises.push(x),respondWith:x=>promises.push(x)});await Promise.all(promises);}
  return {emit,removed,writes,notices};
}
test('PWA update removes only obsolete Asechka shells, not other local apps',async()=>{
  const w=worker();await w.emit('activate');assert.deepEqual(w.removed,['asechka-shell-v331','asechka-shell-v332']);
});
test('A private page and its personal photographs are never replayed as a public offline shell',async()=>{
  const w=worker();for(const path of ['/','/pictures.html','/assets/photos/example.jpg','/api/together']){
    await w.emit('fetch',{request:{method:'GET',url:'https://local.example'+path,mode:path.endsWith('jpg')?'cors':'navigate'}});
  }
  assert.deepEqual(w.writes,[]);
});
test('Lock-screen previews do not disclose a private note by default',async()=>{
  const w=worker();await w.emit('push',{data:{json:()=>({title:'A personal title',body:'Personal message text',url:'/together.html'})}});
  assert.equal(w.notices.length,1);assert.doesNotMatch(JSON.stringify(w.notices),/Personal message text|A personal title/);
  assert.equal(w.notices[0].body.data.url,'/together.html');
});
test('3.3.1 uses iPhone build 71 and Android build 70 in both Android builders',async()=>{
  const [ios,android,win]=await Promise.all(['mobile/ios/project.yml','mobile/android/app/build.gradle','mobile/android/build.ps1'].map(text));
  assert.equal(APP_VERSION,'3.3.1');assert.equal(ios.match(/MARKETING_VERSION:\s*'([^']+)'/)[1],APP_VERSION);
  assert.equal(ios.match(/CURRENT_PROJECT_VERSION:\s*'(\d+)'/)[1],'71');
  assert.equal(android.match(/versionName\s+'([^']+)'/)[1],APP_VERSION);assert.equal(android.match(/versionCode\s+(\d+)/)[1],'70');
  assert.ok(win.includes("'--version-code','70','--version-name','3.3.1'"));
});
test('iPhone and WidgetKit share the same App Group for Xcode and sideload packaging',async()=>{
  const project=await text('mobile/ios/project.yml');
  assert.doesNotMatch(project,/CODE_SIGNING_ALLOWED:\s*NO/);
  for (const target of ['Asechka','AsechkaWidgets']) {
    const settings=project.split('  '+target+':')[1].split(/\n  \w/)[0];
    assert.match(settings,/CODE_SIGN_ENTITLEMENTS: Asechka\.entitlements/);
    assert.match(settings,/com\.apple\.ApplicationGroups\.iOS:\s+enabled: 1/);
  }
  const entitlement=await text('mobile/ios/Asechka.entitlements');
  assert.match(entitlement,/<key>com\.apple\.security\.application-groups<\/key>\s*<array>\s*<string>group\.app\.asechka\.shared<\/string>\s*<\/array>/);
  const workflow=await text('.github/workflows/mobile-builds.yml');
  assert.equal(workflow.match(/--entitlements Asechka\.entitlements /g)?.length,2);
});
test('Apple Watch companion is embedded and retains the classic heart action',async()=>{
  const [project,app,root,link]=await Promise.all([
    text('mobile/ios/project.yml'),text('mobile/ios/Watch/Info.plist'),
    text('mobile/ios/Watch/WatchRootView.swift'),text('mobile/ios/Watch/WatchLink.swift')
  ]);
  assert.match(project,/target: AsechkaWatch\s+embed: true/);
  assert.match(project,/SDKROOT: watchos/);
  assert.match(project,/TARGETED_DEVICE_FAMILY: '4'/);
  const workflow = await text('.github/workflows/mobile-builds.yml');
  assert.doesNotMatch(workflow, /-sdk iphoneos/);
  assert.ok(workflow.includes('Watch/AsechkaWatch.app'));
  assert.ok(workflow.includes('verify-ipa.py'));
  assert.match(app,/WKCompanionAppBundleIdentifier/);
  assert.match(root,/Send a heart/);
  assert.ok(link.includes('Heart link ready'));
  assert.match(link,/X-Asechka-Widget-Token/);
});
test('classic heart controls remain visible across web and native Home surfaces',async()=>{
  assert.match(home,/class="thinking-heart"[^>]*data-send-heart/);
  assert.match(home,/class="heart-vibes"[^>]*data-heart-vibes/);
  assert.doesNotMatch(home,/class="heart-extras"/);
  assert.ok(iosHeart.includes('HeartRain.shared.emit(at:anchor)'));
  assert.ok(iosHeart.includes('Image(systemName:"heart.fill")'));
  assert.ok(androidHome.includes('u.button("Send a heart"'));
  assert.ok(androidHome.includes('new LinearLayout.LayoutParams(-1, u.dp(46))'));
});
