import { authorize, privateHeaders } from './auth.js';
import { publicTogether } from './heart-counts.js';
import { cameraView } from './camera-store.js';
import { APP_VERSION } from './health-api.js';

const json = (body, status = 200, extra = {}) => new Response(JSON.stringify(body, null, 2), {
  status,
  headers: { ...privateHeaders, 'Content-Type': 'application/json; charset=utf-8', ...extra },
});

export function createBackupAPI({
  together = null,
  memories = null,
  music = null,
  keepsakes = null,
  journal = null,
  camera = null,
  now = () => new Date(),
} = {}) {
  return async request => {
    const denied = await authorize(request);
    if (denied) return denied;
    if (request.method !== 'GET') return json({ error: 'Method not allowed.' }, 405);

    const safe = async (fn, fallback = null) => {
      try { return fn ? await fn() : fallback; } catch { return fallback; }
    };
    const [togetherRaw, memoriesData, musicData, keepsakesData, journalData, cameraRaw] = await Promise.all([
      safe(() => together.read({ fresh: true })),
      safe(() => memories.read()),
      safe(() => music.read()),
      safe(() => keepsakes.read()),
      safe(() => journal.read()),
      safe(() => camera.read()),
    ]);
    const date = now();
    const stamp = date.toISOString().slice(0, 10);
    const archive = {
      format: 'asechka-keepsake-backup-v1',
      version: APP_VERSION,
      exportedAt: date.toISOString(),
      together: togetherRaw ? publicTogether(togetherRaw, date, '', '') : null,
      memories: memoriesData,
      music: musicData,
      keepsakes: keepsakesData,
      journal: journalData,
      camera: cameraRaw ? cameraView(cameraRaw, date) : null,
    };
    return json(archive, 200, {
      'Content-Disposition': `attachment; filename="asechka-keepsake-backup-${stamp}.json"`,
    });
  };
}
