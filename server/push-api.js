import { authorize, privateHeaders } from './auth.js';
import { PushService } from './push-service.js';

const defaultService = new PushService();
const json = (body, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { ...privateHeaders, 'Content-Type': 'application/json; charset=utf-8' },
});

export function createPushAPI({ service = defaultService } = {}) {
  return async request => {
    const denied = await authorize(request);
    if (denied) return denied;
    const url = new URL(request.url);
    if (request.method === 'GET') {
      const actor = url.searchParams.get('actor') || '';
      return json(await service.status(actor));
    }
    if (request.method !== 'POST') return json({ error: 'Method not allowed.' }, 405);
    if (Number(request.headers.get('content-length') || 0) > 16384) return json({ error: 'Payload too large.' }, 413);
    let input;
    try {
      const text = await request.text();
      if (Buffer.byteLength(text, 'utf8') > 16384) return json({ error: 'Payload too large.' }, 413);
      input = JSON.parse(text);
    } catch {
      return json({ error: 'Invalid request body.' }, 400);
    }
    try {
      if (input?.action === 'subscribe') {
        return json(await service.subscribe(input.actor, input.subscription));
      }
      if (input?.action === 'unsubscribe') {
        return json(await service.unsubscribe(input.endpoint));
      }
      if (input?.action === 'registerDevice') {
        return json(await service.registerDevice(input.actor, input.platform, input.token));
      }
      if (input?.action === 'test') {
        const actor = input.actor === 'asnat' ? 'asnat' : 'youssef';
        const fromActor = actor === 'asnat' ? 'youssef' : 'asnat';
        const result = await service.notifyPartner({
          fromActor,
          title: 'Asechka Notifications Ready ♡',
          body: 'Push notifications are connected on this device.',
          url: '/',
          tag: 'asechka-test',
        });
        return json({ ok: true, ...result });
      }
      return json({ error: 'Unknown push action.' }, 400);
    } catch (error) {
      return json({ error: error.message || 'Could not update notification settings.' }, 400);
    }
  };
}

export const handlePush = createPushAPI();
