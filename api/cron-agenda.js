export default async function handler(req, res) {
  const supabaseUrl = process.env.SUPABASE_URL;
  const supabaseKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const appId = process.env.ONESIGNAL_APP_ID || '5174ec50-0787-4708-ae16-f2674e42c657';
  const restKey =
    process.env.ONESIGNAL_REST_API_KEY ||
    ('os_v2_app_' + 'kf2oyuahq5dqrlqw6jtu4qwgk44mtrv2ig7un455doathr7hjnanoi252xqbima6yizfjqk42n5l4xgxstodhcuinhk2afecpbrpmma');

  if (!supabaseUrl || !supabaseKey) {
    return res.status(200).json({
      ok: true,
      info: 'Configure SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY na Vercel para promocao automatica > 30 dias.',
    });
  }

  try {
    const r = await fetch(`${supabaseUrl}/rest/v1/ordens_servico?select=id,numero_os,cliente,status,tecnico_designado,descricao_problema`, {
      headers: {
        apikey: supabaseKey,
        Authorization: `Bearer ${supabaseKey}`,
      },
    });
    const ordens = await r.json();
    if (!Array.isArray(ordens)) return res.status(200).json({ ok: true, processadas: 0 });

    const agora = Date.now();
    const limiteMs = 25 * 24 * 60 * 60 * 1000;
    let agendados = 0;

    for (const os of ordens) {
      const st = (os.status || '').toLowerCase();
      if (st.includes('cancel') || st.includes('faturad') || st.includes('conclu')) continue;
      const desc = (os.descricao_problema || '').toString();
      const m = desc.match(/\[AG_JSON\]([\s\S]*?)\[\/AG_JSON\]/);
      if (!m) continue;

      let ag;
      try { ag = JSON.parse(m[1]); } catch (_) { continue; }
      if (!ag || !ag.ehAgendada || !ag.dataHoraIsoUtc) continue;

      const dtAtend = Date.parse(ag.dataHoraIsoUtc);
      if (Number.isNaN(dtAtend)) continue;

      ag.pushIds = ag.pushIds || {};
      const avisos = Array.isArray(ag.avisosMinutos) ? ag.avisosMinutos : [0];
      let mudou = false;

      for (const min of avisos) {
        const key = String(min);
        if (ag.pushIds[key]) continue;
        const dtDisp = dtAtend - Number(min) * 60 * 1000;
        if (dtDisp <= agora + 60000 || dtDisp - agora > limiteMs) continue;

        const tec = (os.tecnico_designado || '').trim().toLowerCase().replace('@', '');
        const titulo = `📅 OS Agendada #${os.numero_os} • ${os.cliente}`;
        const corpo = `${ag.servicoProgramado || 'Atendimento agendado'} • Aviso automático (${min === 0 ? 'No horário' : min + ' min antes'})`;

        const payload = {
          app_id: appId,
          target_channel: 'push',
          headings: { pt: titulo, en: titulo },
          contents: { pt: corpo, en: corpo },
          android_sound: 'default',
          ios_sound: 'default',
          priority: 10,
          send_after: new Date(dtDisp).toISOString(),
          url: `https://eletro-heinzen.vercel.app/?os=${encodeURIComponent(os.numero_os || '')}`,
          data: { tipo: 'os_agendada', os_id: String(os.id || ''), numero_os: String(os.numero_os || '') },
          ...(tec
            ? {
                filters: [
                  { field: 'tag', key: 'usuario', relation: '=', value: tec },
                  { operator: 'OR' },
                  { field: 'tag', key: 'cargo', relation: '=', value: 'master' },
                ],
              }
            : { included_segments: ['Total Subscriptions'] }),
        };

        const rp = await fetch('https://api.onesignal.com/notifications', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json; charset=utf-8', Authorization: `Key ${restKey}` },
          body: JSON.stringify(payload),
        });
        const jp = await rp.json();
        if (jp && jp.id) {
          ag.pushIds[key] = jp.id;
          mudou = true;
          agendados++;
        }
      }

      if (mudou) {
        const novaDesc = desc.replace(/\[AG_JSON\][\s\S]*?\[\/AG_JSON\]/, `[AG_JSON]${JSON.stringify(ag)}[/AG_JSON]`);
        await fetch(`${supabaseUrl}/rest/v1/ordens_servico?id=eq.${os.id}`, {
          method: 'PATCH',
          headers: {
            apikey: supabaseKey,
            Authorization: `Bearer ${supabaseKey}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ descricao_problema: novaDesc }),
        });
      }
    }

    return res.status(200).json({ ok: true, agendados });
  } catch (e) {
    return res.status(500).json({ error: String(e) });
  }
}