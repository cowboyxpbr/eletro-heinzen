export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, DELETE, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  const appId = process.env.ONESIGNAL_APP_ID || '5174ec50-0787-4708-ae16-f2674e42c657';
  const restKey =
    process.env.ONESIGNAL_REST_API_KEY ||
    ('os_v2_app_' + 'kf2oyuahq5dqrlqw6jtu4qwgk44mtrv2ig7un455doathr7hjnanoi252xqbima6yizfjqk42n5l4xgxstodhcuinhk2afecpbrpmma');

  try {
    if (req.method === 'DELETE') {
      const id = (req.query?.id || '').toString().trim();
      if (!id) return res.status(400).json({ error: 'id obrigatorio' });
      const r = await fetch(
        `https://api.onesignal.com/notifications/${encodeURIComponent(id)}?app_id=${encodeURIComponent(appId)}`,
        {
          method: 'DELETE',
          headers: { Authorization: `Key ${restKey}` },
        }
      );
      const txt = await r.text();
      return res.status(r.status).send(txt);
    }

    if (req.method === 'POST') {
      const payload = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
      payload.app_id = appId;
      const r = await fetch('https://api.onesignal.com/notifications', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          Authorization: `Key ${restKey}`,
        },
        body: JSON.stringify(payload),
      });
      const txt = await r.text();
      return res.status(r.status).send(txt);
    }

    return res.status(405).json({ error: 'Metodo nao permitido' });
  } catch (e) {
    return res.status(500).json({ error: String(e) });
  }
}