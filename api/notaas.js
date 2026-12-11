export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PATCH, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, x-api-key, x-target-url, Authorization, cooperativa, posto, context, codigobeneficiario');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  // 1. Link direto para baixar o arquivo .PDF oficial do BOLETO SICREDI
  if (req.method === 'GET' && req.query && req.query.dl === 'boleto' && req.query.ld && req.query.s) {
    try {
      const cfgJson = JSON.parse(Buffer.from(String(req.query.s), 'base64').toString('utf8'));
      const ehSandbox = cfgJson.amb !== 'producao';
      const baseUrl = ehSandbox ? 'https://api-parceiro.sicredi.com.br/sb' : 'https://api-parceiro.sicredi.com.br';
      const userAuth = ehSandbox ? '123456789' : (String(cfgJson.ben) + String(cfgJson.coop));
      const passAuth = ehSandbox ? 'teste123' : String(cfgJson.cod);
      const bodyAuth = `grant_type=password&username=${encodeURIComponent(userAuth)}&password=${encodeURIComponent(passAuth)}&scope=cobranca`;

      const authResp = await fetch(`${baseUrl}/auth/openapi/token`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'x-api-key': String(cfgJson.key),
          'context': 'COBRANCA',
        },
        body: bodyAuth,
      });
      if (!authResp.ok) {
        return res.status(authResp.status).send('Falha ao autenticar no Sicredi para baixar o PDF do boleto.');
      }
      const authData = await authResp.json();
      const accessToken = authData.access_token || '';
      const linhaDig = String(req.query.ld).trim();

      const pdfResp = await fetch(`${baseUrl}/cobranca/boleto/v1/boletos/pdf?linhaDigitavel=${encodeURIComponent(linhaDig)}`, {
        method: 'GET',
        headers: {
          'Authorization': `Bearer ${accessToken}`,
          'x-api-key': String(cfgJson.key),
        },
      });
      const bufBol = Buffer.from(await pdfResp.arrayBuffer());
      res.setHeader('Content-Type', 'application/pdf');
      res.setHeader('Content-Disposition', 'inline; filename="Boleto_Sicredi.pdf"');
      return res.status(pdfResp.ok ? 200 : pdfResp.status).send(bufBol);
    } catch (e) {
      return res.status(502).send(`Erro ao gerar PDF do boleto: ${e.message}`);
    }
  }

  // 2. Link direto para baixar o arquivo .PDF (DANFSe) ou .XML oficial da NOTA FISCAL
  if (req.method === 'GET' && req.query && (req.query.dl === 'pdf' || req.query.dl === 'xml') && req.query.id && req.query.k) {
    try {
      const apiKey = Buffer.from(String(req.query.k), 'base64').toString('utf8').trim();
      const tipo = String(req.query.dl).toLowerCase() === 'xml' ? 'xml' : 'pdf';
      const idLimpo = String(req.query.id).replace(/[^a-zA-Z0-9_-]/g, '');
      const urlDl = `https://platform.notaas.com.br/api/v1/invoices/${idLimpo}/${tipo}`;
      const upDl = await fetch(urlDl, { headers: { 'x-api-key': apiKey } });
      const bufDl = Buffer.from(await upDl.arrayBuffer());
      res.setHeader('Content-Type', tipo === 'xml' ? 'application/xml' : 'application/pdf');
      res.setHeader('Content-Disposition', `inline; filename="DANFSe_${idLimpo}.${tipo}"`);
      return res.status(upDl.status).send(bufDl);
    } catch (e) {
      return res.status(502).send(`Erro ao baixar PDF da Nota Fiscal: ${e.message}`);
    }
  }

  const targetUrl = req.headers['x-target-url'] || 'https://platform.notaas.com.br/api/v1/emitir';
  const permitido =
    targetUrl.startsWith('https://platform.notaas.com.br/') ||
    targetUrl.startsWith('https://api.notaas.com.br/') ||
    targetUrl.startsWith('https://api-parceiro.sicredi.com.br/') ||
    targetUrl.startsWith('https://storage.notaas.com.br/');

  if (!permitido) {
    return res.status(403).json({ error: 'Dominio de destino nao permitido no proxy.' });
  }

  try {
    const headersOut = {
      'Content-Type': req.headers['content-type'] || 'application/json',
    };
    if (req.headers['x-api-key']) headersOut['x-api-key'] = req.headers['x-api-key'];
    if (req.headers['authorization']) headersOut['Authorization'] = req.headers['authorization'];
    if (req.headers['cooperativa']) headersOut['cooperativa'] = req.headers['cooperativa'];
    if (req.headers['posto']) headersOut['posto'] = req.headers['posto'];
    if (req.headers['context']) headersOut['context'] = req.headers['context'];
    if (req.headers['codigobeneficiario']) headersOut['codigoBeneficiario'] = req.headers['codigobeneficiario'];

    const fetchOpts = {
      method: req.method,
      headers: headersOut,
    };

    if (req.method !== 'GET' && req.method !== 'HEAD' && req.body) {
      const ct = String(req.headers['content-type'] || '').toLowerCase();
      if (typeof req.body === 'string') {
        fetchOpts.body = req.body;
      } else if (ct.includes('x-www-form-urlencoded')) {
        fetchOpts.body = new URLSearchParams(req.body).toString();
      } else {
        fetchOpts.body = JSON.stringify(req.body);
      }
    }

    const upstream = await fetch(targetUrl, fetchOpts);
    const contentType = upstream.headers.get('content-type') || 'application/json';
    const buffer = Buffer.from(await upstream.arrayBuffer());

    res.setHeader('Content-Type', contentType);
    return res.status(upstream.status).send(buffer);
  } catch (err) {
    return res.status(502).json({ error: `Erro no proxy Vercel -> API Fiscal: ${err.message}` });
  }
}