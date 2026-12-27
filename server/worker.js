// Cloudflare Worker: sends a push notification for a new chat message.
// Secret needed: SERVICE_ACCOUNT = whole Firebase service account JSON.

const enc = new TextEncoder();
const b64u = (buf) =>
  btoa(String.fromCharCode(...new Uint8Array(buf)))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const unb64u = (s) =>
  Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
const parse = (s) => JSON.parse(new TextDecoder().decode(unb64u(s)));
const RSA = { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' };

// Checks that the caller is a signed-in user of this Firebase project
async function verifyUser(idToken, project) {
  const [h, p, sig] = idToken.split('.');
  const head = parse(h);
  const claims = parse(p);
  const res = await fetch(
    'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com');
  const jwk = (await res.json()).keys.find((k) => k.kid === head.kid);
  if (!jwk || head.alg !== 'RS256') throw new Error('bad token');
  const key = await crypto.subtle.importKey('jwk', jwk, RSA, false, ['verify']);
  const ok = await crypto.subtle.verify(RSA, key, unb64u(sig), enc.encode(`${h}.${p}`));
  const now = Date.now() / 1000;
  if (!ok || claims.aud !== project || claims.exp < now ||
      claims.iss !== `https://securetoken.google.com/${project}`) {
    throw new Error('bad token');
  }
  return claims.sub;
}

async function accessToken(sa) {
  const now = Math.floor(Date.now() / 1000);
  const part = (o) => b64u(enc.encode(JSON.stringify(o)));
  const data = `${part({ alg: 'RS256', typ: 'JWT' })}.${part({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  })}`;
  const pem = sa.private_key.replace(/-----[^-]+-----|\s/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, RSA, false, ['sign']);
  const sig = await crypto.subtle.sign(RSA, key, enc.encode(data));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${data}.${b64u(sig)}`,
    }),
  });
  const json = await res.json();
  if (!json.access_token) throw new Error('service account login failed');
  return json.access_token;
}

const str = (doc, k) => doc?.fields?.[k]?.stringValue ?? '';
const list = (doc, k) =>
  (doc?.fields?.[k]?.arrayValue?.values ?? []).map((v) => v.stringValue);

export default {
  async fetch(request, env) {
    if (request.method !== 'POST') return new Response('OK');
    try {
      const sa = JSON.parse(env.SERVICE_ACCOUNT);
      const idToken = (request.headers.get('Authorization') || '').replace('Bearer ', '');
      const uid = await verifyUser(idToken, sa.project_id);

      const { path } = await request.json();
      const match = /^(chats|groups)\/([\w-]+)\/messages\/[\w-]+$/.exec(path || '');
      if (!match) return new Response('bad path', { status: 400 });
      const [, kind, chatId] = match;

      const auth = { Authorization: `Bearer ${await accessToken(sa)}` };
      const base = `https://firestore.googleapis.com/v1/projects/${sa.project_id}/databases/(default)/documents`;
      const get = async (p) => {
        const r = await fetch(`${base}/${p}`, { headers: auth });
        if (!r.ok) throw new Error(`read failed ${r.status}`);
        return r.json();
      };

      // Only the sender of a fresh message can trigger its notification
      const msg = await get(path);
      if (str(msg, 'uid') !== uid || Date.now() - Date.parse(msg.createTime) > 120000) {
        return new Response('not allowed', { status: 403 });
      }

      let ids = null; // null = everyone (squad room)
      let label = 'General Chat';
      if (kind === 'groups') {
        const group = await get(`groups/${chatId}`);
        ids = list(group, 'members');
        label = str(group, 'name') || 'Group';
        if (!ids.includes(uid)) return new Response('not allowed', { status: 403 });
      } else if (chatId !== 'squad_room') {
        ids = chatId.split('_');
        label = 'Message';
        if (!ids.includes(uid)) return new Response('not allowed', { status: 403 });
      }

      const users = (await get('users?pageSize=300')).documents ?? [];
      const type = str(msg, 'type');
      const body = (str(msg, 'text') ||
        (type === 'image' ? 'Sent a photo' : type === 'video' ? 'Sent a video' : 'Sent a file')
      ).slice(0, 200);
      const mentions = list(msg, 'mentions');

      let sent = 0;
      await Promise.all(users.map(async (user) => {
        const id = user.name.split('/').pop();
        const token = str(user, 'fcmToken');
        if (id === uid || !token || (ids && !ids.includes(id))) return;
        const title = mentions.includes(id)
          ? `You were mentioned in ${label}`
          : `${str(msg, 'name')} • ${label}`;
        const r = await fetch(
          `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
            method: 'POST',
            headers: { ...auth, 'Content-Type': 'application/json' },
            body: JSON.stringify({
              message: {
                token,
                notification: { title, body },
                android: {
                  priority: 'HIGH',
                  notification: { channel_id: 'msgs_tung', sound: 'msg_sound' },
                },
              },
            }),
          });
        if (r.ok) sent++;
        else console.log('fcm error', r.status, await r.text());
      }));
      return Response.json({ sent });
    } catch (e) {
      console.log(e.message);
      return new Response(e.message, { status: 500 });
    }
  },
};
