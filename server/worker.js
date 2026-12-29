// Cloudflare Worker: chat push notifications and password reset codes.
// Secrets needed: SERVICE_ACCOUNT (Firebase JSON), BREVO_KEY, MAIL_FROM.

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

export default {
  async fetch(request, env) {
    if (request.method !== 'POST') return new Response('OK');
    try {
      const route = new URL(request.url).pathname;
      if (route === '/reset/send') return await reset(request, env, 'send');
      if (route === '/reset/confirm') return await reset(request, env, 'confirm');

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
      return new Response('server error', { status: 500 });
    }
  },
};
