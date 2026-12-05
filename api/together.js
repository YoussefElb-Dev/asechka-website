import { createTogetherAPI } from '../server/together-api.js';
import { createHealthAPI } from '../server/health-api.js';
import { createPushAPI } from '../server/push-api.js';
import { createBackupAPI } from '../server/backup-api.js';
import { GitHubTogetherStore } from '../server/together-store.js';
import { GitHubMemoriesStore } from '../server/memories-store.js';
import { GitHubMusicStore } from '../server/music-store.js';
import { GitHubKeepsakesStore } from '../server/keepsakes-store.js';
import { GitHubJournalStore } from '../server/journal-store.js';
import { GitHubCameraStore } from '../server/camera-store.js';

const togetherStore = new GitHubTogetherStore();
const handler = createTogetherAPI({
  favorites: togetherStore,
  routes: {
    health: createHealthAPI(),
    push: createPushAPI(),
    backup: createBackupAPI({
      together: togetherStore,
      memories: new GitHubMemoriesStore(),
      music: new GitHubMusicStore(),
      keepsakes: new GitHubKeepsakesStore(),
      journal: new GitHubJournalStore(),
      camera: new GitHubCameraStore(),
    }),
  },
});

export default { fetch: handler };
