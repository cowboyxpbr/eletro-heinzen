export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, proxy-revalidate, max-age=0');
  res.setHeader('Pragma', 'no-cache');
  res.setHeader('Expires', '0');

  if (req.method === 'OPTIONS') return res.status(200).end();

  const repo = 'cowboyxpbr/eletro-heinzen';
  const ghHeaders = {
    Accept: 'application/vnd.github.v3+json',
    'User-Agent': 'EletroHeinzen-VersionServer',
    ...(process.env.GITHUB_TOKEN ? { Authorization: `Bearer ${process.env.GITHUB_TOKEN}` } : {}),
  };

  function extrairNumeroVersao(tag, name) {
    const t = String(tag || '').trim();
    const semver = t.match(/(\d+)\.(\d+)\.(\d+)/);
    if (semver) {
      return {
        num: Number(semver[3]),
        tuple: [Number(semver[1]), Number(semver[2]), Number(semver[3])],
        semverStr: `${semver[1]}.${semver[2]}.${semver[3]}`,
      };
    }
    const m = t.match(/(\d+)/) || String(name || '').match(/v(\d+)/i);
    const n = m ? Number(m[1]) : 0;
    return { num: n, tuple: [1, 0, n], semverStr: `1.0.${n}` };
  }

  function compararTuplas(a, b) {
    for (let i = 0; i < 3; i++) {
      if ((a[i] || 0) !== (b[i] || 0)) return (a[i] || 0) - (b[i] || 0);
    }
    return 0;
  }

  try {
    // 1) Consulta lista das ultimas 25 releases e seleciona matematicamente a MAIOR versao com APK valido
    const rList = await fetch(`https://api.github.com/repos/${repo}/releases?per_page=25`, {
      headers: ghHeaders,
    });

    if (rList.ok) {
      const releases = await rList.json();
      if (Array.isArray(releases)) {
        let melhor = null;
        for (const rel of releases) {
          if (!rel || rel.draft || rel.prerelease) continue;
          const assets = Array.isArray(rel.assets) ? rel.assets : [];
          const apk = assets.find(
            (a) => a && typeof a.name === 'string' && a.name.toLowerCase().endsWith('.apk') && (a.size || 0) > 1000000
          );
          if (!apk || !apk.browser_download_url) continue;

          const parsed = extrairNumeroVersao(rel.tag_name, rel.name);
          if (parsed.num <= 0) continue;

          if (!melhor || compararTuplas(parsed.tuple, melhor.tuple) > 0) {
            melhor = {
              tuple: parsed.tuple,
              versao_numero: parsed.num,
              versao_semver: parsed.semverStr,
              tag: String(rel.tag_name || `v${parsed.num}`),
              nome: String(rel.name || rel.tag_name || `v${parsed.num}`),
              publicado_em: String(rel.published_at || rel.created_at || ''),
              apk_nome: String(apk.name || ''),
              apk_tamanho: Number(apk.size || 0),
              apk_url: String(apk.browser_download_url || ''),
            };
          }
        }

        if (melhor) {
          return res.status(200).json({
            ok: true,
            versao_numero: melhor.versao_numero,
            versao_semver: melhor.versao_semver,
            tag: melhor.tag,
            nome: melhor.nome,
            publicado_em: melhor.publicado_em,
            apk_nome: melhor.apk_nome,
            apk_tamanho: melhor.apk_tamanho,
            apk_url: melhor.apk_url,
            total_releases_analisadas: releases.length,
            fonte: 'vercel_github_releases_list',
            consultado_em: new Date().toISOString(),
          });
        }
      }
    }

    // 2) Fallback no servidor via version.json da release latest (nao sofre rate limit da API)
    const rJson = await fetch(`https://github.com/${repo}/releases/latest/download/version.json`, {
      headers: { 'User-Agent': 'EletroHeinzen-VersionServer' },
      redirect: 'follow',
    });
    if (rJson.ok) {
      const txt = await rJson.text();
      const d = JSON.parse(txt);
      const n = Number(d.version_code || 0);
      if (n > 0 && d.apk_url) {
        return res.status(200).json({
          ok: true,
          versao_numero: n,
          versao_semver: `1.0.${n}`,
          tag: String(d.tag || `v${n}`),
          nome: String(d.name || `Eletro Heinzen v${n}`),
          publicado_em: '',
          apk_nome: String(d.apk_name || ''),
          apk_tamanho: 0,
          apk_url: String(d.apk_url),
          fonte: 'vercel_version_json_fallback',
          consultado_em: new Date().toISOString(),
        });
      }
    }

    return res.status(502).json({
      ok: false,
      erro: `Falha ao consultar GitHub Releases (HTTP ${rList.status})`,
      consultado_em: new Date().toISOString(),
    });
  } catch (e) {
    return res.status(500).json({
      ok: false,
      erro: String(e),
      consultado_em: new Date().toISOString(),
    });
  }
}