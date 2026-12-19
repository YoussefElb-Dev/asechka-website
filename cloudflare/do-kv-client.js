/**
 * Drop-in Redis-compatible client backed by Cloudflare's StateStoreDO.
 * Supports get, mGet, set (EX/NX), del, optimistic watch/multi/exec via CAS,
 * and the Location + VaultPresence eval scripts without requiring Redis.
 */
export class DoKvClient {
  constructor(stubOrGetter) {
    this._getStub = typeof stubOrGetter === 'function' ? stubOrGetter : () => stubOrGetter;
    this._watched = new Map();
  }

  get stub() {
    return this._getStub();
  }

  async get(key) {
    const value = await this.stub.kvGet(key);
    if (this._watched.has(key)) {
      this._watched.set(key, value ?? '');
    }
    return value;
  }

  async mGet(keys) {
    return this.stub.kvMGet(keys);
  }

  async set(key, value, options) {
    return this.stub.kvSet(key, value, options || {});
  }

  async del(keys) {
    return this.stub.kvDel(Array.isArray(keys) ? keys : [keys]);
  }

  async incrWindow(key, windowSeconds, limit) {
    return this.stub.kvIncrWindow(key, windowSeconds, limit);
  }

  async listPrefix(prefix) {
    return this.stub.kvListPrefix(prefix);
  }

  // Compare the specific read used for this update, not another request's watch state.
  async compareSet(key, expected, value) {
    return Number(await this.stub.kvCas(key, expected ?? '', value, null)) === 1;
  }

  async watch(key) {
    this._watched.set(key, null);
    return 'OK';
  }

  async unwatch() {
    this._watched.clear();
    return 'OK';
  }

  multi() {
    const ops = [];
    const chain = {
      set: (key, value, options) => {
        ops.push({ op: 'set', key, value, options });
        return chain;
      },
      exec: async () => {
        const results = [];
        try {
          for (const item of ops) {
            if (item.op === 'set') {
              const ex = item.options?.EX ?? null;
              if (this._watched.has(item.key)) {
                const expected = this._watched.get(item.key);
                const ok = await this.stub.kvCas(item.key, expected ?? '', item.value, ex);
                if (Number(ok) !== 1) return null;
                results.push('OK');
              } else {
                results.push(await this.stub.kvSet(item.key, item.value, item.options || {}));
              }
            }
          }
          return results;
        } finally {
          this._watched.clear();
        }
      },
    };
    return chain;
  }

  async eval(_script, { keys = [], arguments: args = [] } = {}) {
    if (keys.length === 2 && args.length === 1) {
      return this.stub.kvLocationStart(keys[0], keys[1], args[0]);
    }
    if (keys.length === 2 && args.length === 4) {
      return this.stub.kvLocationCas(
        keys[0],
        keys[1],
        args[0],
        args[1],
        Number(args[2]),
        Number(args[3])
      );
    }
    if (keys.length === 1 && args.length === 3) {
      return this.stub.kvCas(keys[0], args[0], args[1], Number(args[2]));
    }
    throw new Error('Unsupported KV atomic script signature.');
  }
}