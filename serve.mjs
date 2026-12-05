import { handleVault } from './server/vault-api.js';
import { createServer } from 'node:http';
import { Readable } from 'node:stream';
import { authorize, privateHeaders, maybeRenewSessionCookie } from './server/auth.js';
import { handleMemories } from './server/memories-api.js';
import { handleShakespeare } from './server/shakespeare-api.js';
import { handleGamesSession } from './server/games-session-api.js';
import { handleMusic } from './server/music-api.js';
import { handleTogether } from './server/together-api.js';
import { handleTranslation } from './server/translation-api.js';
import { handleKeepsakes } from './server/keepsakes-api.js';
import { handleJournal } from './server/journal-api.js';
import { handleLocation } from './server/location-api.js';
import { handleCamera } from './server/camera-api.js';
import { createHealthAPI } from './server/health-api.js';
import { handlePush } from './server/push-api.js';
import { createBackupAPI } from './server/backup-api.js';
import { GitHubTogetherStore } from './server/together-store.js';
import { GitHubMemoriesStore } from './server/memories-store.js';
import { GitHubMusicStore } from './server/music-store.js';
import { GitHubKeepsakesStore } from './server/keepsakes-store.js';
import { GitHubJournalStore } from './server/journal-store.js';
import { GitHubCameraStore } from './server/camera-store.js';
import { readFile } from 'node:fs/promises';
import { resolve, extname, sep } from 'node:path';

const directory = resolve('dist');
const types = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.webmanifest': 'application/manifest+json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.webp': 'image/webp',
  '.avif': 'image/avif',
  '.gif': 'image/gif',
};
const PUBLIC_UNAUTH = new Set(['/gate.css', '/gate.js', '/assets/favicon.svg', '/manifest.webmanifest', '/sw.js']);
const handleHealth = createHealthAPI();
const handleBackup = createBackupAPI({
  together: new GitHubTogetherStore(),
  memories: new GitHubMemoriesStore(),
  music: new GitHubMusicStore(),
  keepsakes: new GitHubKeepsakesStore(),
  journal: new GitHubJournalStore(),
  camera: new GitHubCameraStore(),
});
const port = Number(process.env.PORT || 4173);
try { process.loadEnvFile('.env'); } catch (error) { if (error.code !== 'ENOENT') throw error; }

createServer(async (req, res) => {
  try {
    const request = new Request(new URL(req.url, `http://127.0.0.1:${port}`), {
      method: req.method,
      headers: req.headers,
      ...(['GET', 'HEAD'].includes(req.method) ? {} : { body: Readable.toWeb(req), duplex: 'half' }),
    });
    const pathname = decodeURIComponent(new URL(request.url).pathname);
    const isMusic = ['/api/music', '/api/music-search'].includes(pathname);
    const isTogether = ['/api/together', '/api/together-photo', '/api/daily-memory'].includes(pathname);
    const gate = pathname === '/api/health' ? await handleHealth(request)
      : pathname === '/api/push' ? await handlePush(request)
      : pathname === '/api/backup' ? await handleBackup(request)
      : pathname === '/api/vault' ? await handleVault(request)
      : pathname === '/api/location' ? await handleLocation(request)
      : pathname === '/api/camera' ? await handleCamera(request)
      : pathname === '/api/games-session' ? await handleGamesSession(request)
      : pathname === '/api/shakespeare' ? await handleShakespeare(request)
      : pathname === '/api/journal' ? await handleJournal(request)
      : pathname === '/api/keepsakes' ? await handleKeepsakes(request)
      : pathname === '/api/memories' ? await handleMemories(request)
      : isMusic ? await handleMusic(request)
      : isTogether ? await handleTogether(request)
      : pathname === '/api/translation' ? await handleTranslation(request)
      : PUBLIC_UNAUTH.has(pathname) ? null
      : await authorize(request);
    if (gate) {
      const headers = Object.fromEntries(gate.headers);
      if (gate.status < 400 && !gate.headers.has('set-cookie')) {
        const renewed = maybeRenewSessionCookie(request);
        if (renewed) headers['set-cookie'] = renewed;
      }
      res.writeHead(gate.status, headers);
      res.end(req.method === 'HEAD' ? undefined : Buffer.from(await gate.arrayBuffer()));
      return;
    }
    const path = resolve(directory, `.${pathname === '/' ? '/index.html' : pathname}`);
    if (!path.startsWith(directory + sep)) { res.writeHead(403); res.end(); return; }
    const content = await readFile(path);
    const extra = pathname === '/sw.js' ? { 'Cache-Control': 'no-cache, no-store, must-revalidate', 'Service-Worker-Allowed': '/' } : {};
    res.writeHead(200, { 'Content-Type': types[extname(path)] || 'application/octet-stream', ...privateHeaders, ...extra });
    res.end(req.method === 'HEAD' ? undefined : content);
  } catch { res.writeHead(404); res.end('Not found'); }
}).listen(port, '127.0.0.1', () => console.log(`Local: http://127.0.0.1:${port}`));
