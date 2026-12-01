import { DurableObject } from 'cloudflare:workers';
import { GamesService } from '../server/games/service.mjs';
import { verifyTicket, ticketSecret } from '../server/games/tickets.mjs';
import { createHintGenerator } from '../server/games/ai-hints.mjs';
import { cfFetch } from './cf-fetch.js';

const MAX_SOCKETS = 200;
const MAX_MESSAGE_BYTES = 16384;
const AUTH_TIMEOUT_MS = 6000;
const ACTORS = ['asnat', 'youssef'];

class SqliteGamesService extends GamesService {
  constructor({ sql, now = Date.now, hintGenerator }) {
    super({ now, hintGenerator });
    this.sql = sql;
    this.loaded = false;
  }

  init() {
    if (this.loaded) return this;
    this.sql.exec('CREATE TABLE IF NOT EXISTS games_state (id INTEGER PRIMARY KEY CHECK (id = 1), data TEXT NOT NULL)');
    const rows = [...this.sql.exec('SELECT data FROM games_state WHERE id = 1')];
    if (rows.length) {
      const parsed = JSON.parse(String(rows[0].data));
      if (parsed.version !== 1 || !Array.isArray(parsed.rooms) || !Array.isArray(parsed.receipts)) {
        throw new Error('The game store needs recovery.');
      }
      this.data = parsed;
    }
    this.loaded = true;
    return this;
  }

  async persist(next) {
    this.init();
    const serialized = JSON.stringify(next);
    this.sql.exec(
      'INSERT INTO games_state (id, data) VALUES (1, ?) ON CONFLICT(id) DO UPDATE SET data = excluded.data',
      serialized
    );
    this.data = next;
  }
}

function nextDeadlineForRooms(rooms) {
  let earliest = null;
  for (const room of rooms) {
    if (room.status !== 'playing' || !room.state) continue;
    if (typeof room.state.deadline === 'number' && Number.isFinite(room.state.deadline)) {
      earliest = earliest === null ? room.state.deadline : Math.min(earliest, room.state.deadline);
    }
    if (
      room.game === 'drawing' &&
      room.state.phase === 'draw' &&
      Array.isArray(room.state.revealed) &&
      typeof room.state.word === 'string' &&
      room.state.config &&
      room.state.revealed.length < Math.min(room.state.config.hints, room.state.word.replace(/[^a-z0-9]/gi, '').length - 1) &&
      typeof room.state.nextHint === 'number' &&
      Number.isFinite(room.state.nextHint)
    ) {
      earliest = earliest === null ? room.state.nextHint : Math.min(earliest, room.state.nextHint);
    }
  }
  return earliest;
}

/**
 * Hibernating WebSocket + SQLite Durable Object hosting all 7 real-time games
 * (8-Ball Pool, Tic-Tac-Toe, Hangman, Connect Four, Checkers, Battleship, Drawing).
 * Uses 0 CPU while idle and preserves live presence & matches across hibernation.
 */
export class GamesHubDO extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.env = env;
    this.service = new SqliteGamesService({
      sql: ctx.storage.sql,
      hintGenerator: createHintGenerator({ key: () => env.GEMINI_API_KEY || process.env.GEMINI_API_KEY, fetcher: cfFetch }),
    });
    this.service.onEvent((recipient, event) => this._deliverToActor(recipient, event));
  }

  _ensureReady() {
    this.service.init();
    this._syncPresence();
  }

  _readAttachment(ws) {
    try {
      return ws.deserializeAttachment() || { actor: null, expires: 0, connectedAt: Date.now(), count: 0, window: Date.now() };
    } catch {
      return { actor: null, expires: 0, connectedAt: Date.now(), count: 0, window: Date.now() };
    }
  }

  _syncPresence(excludeWs = null) {
    const counts = new Map(ACTORS.map(actor => [actor, 0]));
    const now = Date.now();
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === excludeWs) continue;
      const att = this._readAttachment(ws);
      if (att.actor && counts.has(att.actor) && (!att.expires || att.expires > now)) {
        counts.set(att.actor, counts.get(att.actor) + 1);
      }
    }
    this.service.presence = counts;
  }

  _send(ws, value) {
    try {
      ws.send(JSON.stringify(value));
    } catch {
      // Socket closing or already closed.
    }
  }

  _deliverToActor(actor, event) {
    const payload = JSON.stringify(event);
    const now = Date.now();
    for (const ws of this.ctx.getWebSockets()) {
      const att = this._readAttachment(ws);
      if (att.actor === actor && (!att.expires || att.expires > now)) {
        try {
          ws.send(payload);
        } catch {
          // Ignore closed socket during broadcast.
        }
      }
    }
  }

  async _scheduleNextAlarm() {
    const now = Date.now();
    let target = nextDeadlineForRooms(this.service.data.rooms);
    for (const ws of this.ctx.getWebSockets()) {
      const att = this._readAttachment(ws);
      if (!att.actor) {
        const authDeadline = (att.connectedAt || now) + AUTH_TIMEOUT_MS;
        target = target === null ? authDeadline : Math.min(target, authDeadline);
      }
    }
    if (target !== null) {
      await this.ctx.storage.setAlarm(Math.max(now + 250, target));
    }
  }

  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === '/health') {
      return Response.json(
        { ok: true, protocol: 1, runtime: 'cloudflare-durable-object' },
        { headers: { 'Cache-Control': 'no-store' } }
      );
    }
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
      return Response.json({ error: 'WebSocket upgrade required.' }, { status: 426, headers: { 'Cache-Control': 'no-store' } });
    }
    if (this.ctx.getWebSockets().length >= MAX_SOCKETS) {
      return new Response('Too many connections', { status: 403 });
    }
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    this.ctx.acceptWebSocket(server);
    const now = Date.now();
    server.serializeAttachment({
      actor: null,
      expires: 0,
      connectedAt: now,
      count: 0,
      window: now,
    });
    await this._scheduleNextAlarm();
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws, message) {
    this._ensureReady();
    const att = this._readAttachment(ws);
    let input;
    try {
      if (typeof message !== 'string') {
        throw new Error('Use JSON text messages.');
      }
      if (message.length > MAX_MESSAGE_BYTES) {
        ws.close(1009, 'Message too large.');
        return;
      }
      const now = Date.now();
      if (now - (att.window || 0) > 10_000) {
        att.count = 0;
        att.window = now;
      }
      att.count = (att.count || 0) + 1;
      if (att.count > 120) {
        ws.close(1008, 'Too many messages.');
        return;
      }
      ws.serializeAttachment(att);

      input = JSON.parse(message);
      if (!att.actor) {
        if (input?.type !== 'auth') {
          throw new Error('Authenticate before playing.');
        }
        const secret = this.env.GAMES_TOKEN_SECRET || ticketSecret();
        const ticket = verifyTicket(input.ticket, secret);
        att.actor = ticket.actor;
        att.expires = ticket.exp * 1000;
        ws.serializeAttachment(att);
        this._syncPresence();
        this._send(ws, {
          type: 'welcome',
          actor: att.actor,
          rooms: this.service.rooms(att.actor),
          presence: this.service.present(),
        });
        this.service.announce();
        await this._scheduleNextAlarm();
        return;
      }
      if (now >= att.expires) {
        ws.close(1008, 'Ticket expired. Reconnect to restore.');
        return;
      }
      if (input?.type === 'ping') {
        if (typeof input.id !== 'string' || !/^[a-zA-Z0-9_-]{8,80}$/.test(input.id)) {
          throw new Error('Every action needs a stable ID.');
        }
        this._send(ws, { type: 'pong', id: input.id });
        return;
      }
      const reply = await this.service.command(att.actor, input);
      this._send(ws, reply);
      await this._scheduleNextAlarm();
    } catch (error) {
      this._send(ws, {
        type: 'error',
        id: input?.id,
        error: error.message || 'Invalid command.',
        code: error.code || 'INVALID_ACTION',
      });
      if (!att.actor) {
        try { ws.close(1008, 'Authentication failed.'); } catch {}
      }
    }
  }

  async webSocketClose(ws) {
    this._ensureReady();
    const att = this._readAttachment(ws);
    try { ws.close(1000, 'Closed'); } catch {}
    this._syncPresence(ws);
    if (att.actor) {
      this.service.announce();
    }
  }

  async webSocketError(ws) {
    await this.webSocketClose(ws);
  }

  async alarm() {
    this._ensureReady();
    const now = Date.now();
    for (const ws of this.ctx.getWebSockets()) {
      const att = this._readAttachment(ws);
      if (!att.actor && now - (att.connectedAt || 0) >= AUTH_TIMEOUT_MS - 250) {
        try { ws.close(1008, 'Authentication required.'); } catch {}
      }
    }
    await this.service.tick();
    await this._scheduleNextAlarm();
  }
}
