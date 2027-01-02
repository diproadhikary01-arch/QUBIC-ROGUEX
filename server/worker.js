// Cloudflare Worker: chat push notifications, password reset codes and call tokens.
// Secrets needed: SERVICE_ACCOUNT (Firebase JSON), BREVO_KEY, MAIL_FROM,
// AGORA_APP_ID, AGORA_APP_CERTIFICATE.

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
    scope: 'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging https://www.googleapis.com/auth/identitytoolkit',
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
const num = (doc, k) => Number(doc?.fields?.[k]?.integerValue ?? 0);
const list = (doc, k) =>
  (doc?.fields?.[k]?.arrayValue?.values ?? []).map((v) => v.stringValue);

// ---------- Password reset ----------

const fail = (message, status = 400) => Response.json({ error: message }, { status });

async function hmac(secret, text) {
  const key = await crypto.subtle.importKey(
    'raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return b64u(await crypto.subtle.sign('HMAC', key, enc.encode(text)));
}

async function reset(request, env, action) {
  const sa = JSON.parse(env.SERVICE_ACCOUNT);
  const body = await request.json();
  const email = String(body.email || '').trim().toLowerCase();
  if (!/^\S+@\S+\.\S+$/.test(email)) return fail('Enter a valid email address.');

  const auth = {
    Authorization: `Bearer ${await accessToken(sa)}`,
    'Content-Type': 'application/json',
  };
  const id = await hmac(sa.private_key, email);
  const url = `https://firestore.googleapis.com/v1/projects/${sa.project_id}/databases/(default)/documents/resetCodes/${id}`;
  const found = await fetch(url, { headers: auth });
  if (!found.ok && found.status !== 404) throw new Error(`read ${found.status}`);
  const doc = found.ok ? await found.json() : null;

  // Saves only if nobody else changed the record in between
  const save = async (data) => {
    const fields = {};
    for (const [k, v] of Object.entries(data)) {
      fields[k] = typeof v === 'number' ? { integerValue: String(v) } : { stringValue: v };
    }
    const guard = doc
      ? `currentDocument.updateTime=${encodeURIComponent(doc.updateTime)}`
      : 'currentDocument.exists=false';
    const r = await fetch(`${url}?${guard}`, {
      method: 'PATCH', headers: auth, body: JSON.stringify({ fields }),
    });
    return r.ok;
  };

  const toolkit = async (method, data) => {
    const r = await fetch(
      `https://identitytoolkit.googleapis.com/v1/projects/${sa.project_id}/accounts:${method}`,
      { method: 'POST', headers: auth, body: JSON.stringify(data) });
    if (!r.ok) throw new Error(`auth ${method} ${r.status} ${await r.text()}`);
    return r.json();
  };

  const now = Date.now();
  const old = {
    code: str(doc, 'code'),
    expires: num(doc, 'expires'),
    attempts: num(doc, 'attempts'),
    sentAt: num(doc, 'sentAt'),
    windowStart: num(doc, 'windowStart'),
    sends: num(doc, 'sends'),
  };

  if (action === 'send') {
    // 1 code per minute, 5 codes per hour
    const fresh = now - old.windowStart > 3600000;
    if (now - old.sentAt < 60000) return fail('Please wait a minute and try again.', 429);
    if (!fresh && old.sends >= 5) return fail('Too many requests. Try again in an hour.', 429);

    const random = crypto.getRandomValues(new Uint32Array(1))[0];
    const code = String(100000 + (random % 900000));
    const saved = await save({
      code: await hmac(sa.private_key, `${email}:${code}`),
      expires: now + 600000,
      attempts: 0,
      sentAt: now,
      windowStart: fresh ? now : old.windowStart,
      sends: fresh ? 1 : old.sends + 1,
    });
    if (!saved) return fail('Please try again.', 409);

    // Same answer whether the account exists or not
    const user = (await toolkit('lookup', { email: [email] })).users?.[0];
    if (user) {
      const mail = await fetch('https://api.brevo.com/v3/smtp/email', {
        method: 'POST',
        headers: { 'api-key': env.BREVO_KEY, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          sender: { name: 'QUBIC ROGUEX', email: env.MAIL_FROM },
          to: [{ email }],
          subject: `${code} is your QUBIC ROGUEX code`,
          htmlContent:
            '<div style="background:#050A14;color:#fff;padding:32px;text-align:center;font-family:sans-serif;border-radius:20px">' +
            '<h2 style="color:#1E90FF">QUBIC ROGUEX</h2><p>Your password reset code</p>' +
            `<h1 style="letter-spacing:10px">${code}</h1>` +
            '<p style="color:#aaa">It expires in 10 minutes. If you did not ask for it, ignore this email.</p></div>',
        }),
      });
      if (!mail.ok) {
        console.log('mail error', mail.status, await mail.text());
        return fail('Could not send the email. Try again later.', 502);
      }
    }
    return Response.json({ ok: true });
  }

  const password = String(body.password || '');
  if (password.length < 6) return fail('Password needs at least 6 characters.');
  if (!old.code || now > old.expires) return fail('Code expired. Request a new one.');
  if (old.attempts >= 5) return fail('Too many wrong tries. Request a new code.', 429);

  const right = old.code === await hmac(sa.private_key, `${email}:${String(body.code || '')}`);
  // A correct code is removed, a wrong one is counted
  const saved = await save({
    ...old,
    code: right ? '' : old.code,
    attempts: old.attempts + 1,
  });
  if (!saved) return fail('Please try again.', 409);
  if (!right) return fail('Wrong code.');

  const user = (await toolkit('lookup', { email: [email] })).users?.[0];
  if (!user) return fail('Code expired. Request a new one.');
  // validSince signs out the other devices
  await toolkit('update', {
    localId: user.localId,
    password,
    validSince: String(Math.floor(now / 1000)),
  });
  return Response.json({ ok: true });
}

// ---------- Call tokens (Agora AccessToken2) ----------

const le = (size, v) => {
  const b = new Uint8Array(size);
  const view = new DataView(b.buffer);
  if (size === 2) view.setUint16(0, v, true);
  else view.setUint32(0, v, true);
  return b;
};
const u16 = (v) => le(2, v);
const u32 = (v) => le(4, v);
const join = (...parts) => {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
};
const sized = (bytes) => join(u16(bytes.length), bytes);

async function sha(key, data) {
  const k = await crypto.subtle.importKey(
    'raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return new Uint8Array(await crypto.subtle.sign('HMAC', k, data));
}

// A token that lets one user (uid) talk in one channel for `seconds`
export async function rtcToken(appId, certificate, channel, uid, seconds, issued, salt) {
  // join channel, publish audio, video and data
  const privileges = [1, 2, 3, 4];
  const info = join(
    sized(enc.encode(appId)), u32(issued), u32(seconds), u32(salt),
    u16(1),                                   // one service
    u16(1), u16(privileges.length),           // the RTC service
    ...privileges.map((p) => join(u16(p), u32(seconds))),
    sized(enc.encode(channel)), sized(enc.encode(String(uid))));
  const key = await sha(u32(salt), await sha(u32(issued), enc.encode(certificate)));
  const content = join(sized(await sha(key, info)), info);
  const packed = new Uint8Array(await new Response(
    new Blob([content]).stream().pipeThrough(new CompressionStream('deflate'))
  ).arrayBuffer());
  return '007' + btoa(String.fromCharCode(...packed));
}

// Gives a token only to someone who belongs to the chat and is in its call
async function callToken(request, env) {
  const appId = String(env.AGORA_APP_ID || '').trim();
  const certificate = String(env.AGORA_APP_CERTIFICATE || '').trim();
  const hex = /^[0-9a-f]{32}$/i;
  if (!hex.test(appId) || !hex.test(certificate)) {
    return fail('Call keys are missing or wrong on the server.', 500);
  }

  const sa = JSON.parse(env.SERVICE_ACCOUNT);
  const idToken = (request.headers.get('Authorization') || '').replace('Bearer ', '');
  const uid = await verifyUser(idToken, sa.project_id);

  const chatId = String((await request.json()).chatId || '');
  if (!/^(groups\/)?[\w-]+$/.test(chatId)) return fail('Bad chat.');
  const isGroup = chatId.startsWith('groups/');
  const chat = isGroup ? chatId : `chats/${chatId}`;

  const auth = { Authorization: `Bearer ${await accessToken(sa)}` };
  const get = async (p) => {
    const r = await fetch(
      `https://firestore.googleapis.com/v1/projects/${sa.project_id}/databases/(default)/documents/${p}`,
      { headers: auth });
    if (r.status === 404) return null;
    if (!r.ok) throw new Error(`read failed ${r.status}`);
    return r.json();
  };

  if (isGroup) {
    if (!list(await get(chat), 'members').includes(uid)) return fail('Not allowed.', 403);
  } else if (chatId !== 'squad_room' && !chatId.split('_').includes(uid)) {
    return fail('Not allowed.', 403);
  }

  const call = await get(`${chat}/meta/call`);
  const me = call?.fields?.members?.mapValue?.fields?.[uid]?.mapValue;
  const channel = str(call, 'channel');
  const agoraUid = num(me, 'agora');
  if (!channel || !agoraUid) return fail('The call has ended.', 404);

  const token = await rtcToken(appId, certificate, channel, agoraUid, 86400,
    Math.floor(Date.now() / 1000),
    1 + (crypto.getRandomValues(new Uint32Array(1))[0] % 99999999));
  return Response.json({ appId, token });
}

export default {
  async fetch(request, env) {
    if (request.method !== 'POST') return new Response('OK');
    try {
      const route = new URL(request.url).pathname;
      if (route === '/reset/send') return await reset(request, env, 'send');
      if (route === '/reset/confirm') return await reset(request, env, 'confirm');
      if (route === '/agora/token') return await callToken(request, env);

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

      // The list comes in pages of 300, so read until there is no next page
      const users = [];
      let page = '';
      do {
        const res = await get(`users?pageSize=300${page}`);
        users.push(...(res.documents ?? []));
        page = res.nextPageToken ? `&pageToken=${encodeURIComponent(res.nextPageToken)}` : '';
      } while (page);
      const type = str(msg, 'type');
      const body = (str(msg, 'text') ||
        (type === 'image' ? 'Sent a photo' : type === 'video' ? 'Sent a video'
          : type === 'audio' ? 'Sent a voice message' : 'Sent a file')
      ).slice(0, 200);
      const mentions = list(msg, 'mentions');

      // The start of a call rings the phone instead of showing a message
      const text = str(msg, 'text') || '';
      const video = text.startsWith('📹 Video call started');
      const isCall = video || text.startsWith('📞 Voice call started');

      let sent = 0;
      await Promise.all(users.map(async (user) => {
        const id = user.name.split('/').pop();
        const token = str(user, 'fcmToken');
        if (id === uid || !token || (ids && !ids.includes(id))) return;
        // The player muted this chat
        const key = kind === 'groups' ? `groups/${chatId}` : chatId;
        const until = user.fields?.mutedUntil?.mapValue?.fields?.[key]?.timestampValue;
        if (list(user, 'muted').includes(key) && !(until && Date.parse(until) < Date.now())) return;
        const title = mentions.includes(id)
          ? `You were mentioned in ${label}`
          : `${str(msg, 'name')} • ${label}`;
        const r = await fetch(
          `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
            method: 'POST',
            headers: { ...auth, 'Content-Type': 'application/json' },
            body: JSON.stringify({
              message: isCall
                ? {
                  token,
                  data: {
                    kind: 'call',
                    title: `${str(msg, 'name')} • ${video ? 'Video' : 'Voice'} call`,
                  },
                  android: { priority: 'HIGH', ttl: '45s' },
                }
                : {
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
      return new Response('server error', { status: 500 });
    }
  },
};
