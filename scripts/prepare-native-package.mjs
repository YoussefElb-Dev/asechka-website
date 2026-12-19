// This script never operates on a developer's checkout via the CLI. CI strips
// personal starter content in its throwaway runner before either native build.
import { lstat, rm, writeFile, readdir } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';

const locations = new Map([
  ['android','mobile/android/app/src/main/assets/default'],
  ['ios','mobile/ios/Resources/default'],
]);
export function candidateRoot(platform, env) {
  assert.equal(env.GITHUB_ACTIONS, 'true', 'Run only on a disposable Actions runner');
  assert.ok(env.GITHUB_WORKSPACE && locations.has(platform), 'Missing workspace or unsupported target');
  return resolve(env.GITHUB_WORKSPACE,locations.get(platform));
}
export async function prepare(root) {
  const names = await readdir(root);
  const defaults = {
    'memories.json': {version:1,quotes:[],photos:[]},
    'journal.json': {version:1,jokes:[],victories:[],recipes:[]},
    'keepsakes.json': {version:1,since:null,letters:[],things:[]},
  };
  for (const name of Object.keys(defaults)) {
    assert(names.includes(name) && (await lstat(join(root,name))).isFile(), `Unexpected resource: ${name}`);
  }
  for (const [name,data] of Object.entries(defaults)) {
    await writeFile(join(root,name), JSON.stringify(data)+'\n');
  }
  await rm(join(root,'photos'),{recursive:true,force:true});
  assert(!(await readdir(root)).includes('photos'));
}
if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  const path=candidateRoot(process.argv[2],process.env);
  await prepare(path);
  console.log('Native starter collections sanitized in the isolated build workspace.');
}
