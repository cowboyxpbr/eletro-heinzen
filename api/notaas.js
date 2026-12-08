export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, x-api-key, x-target-url, Authorization');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  // Suporte a link direto clicavel no E-mail / WhatsApp: /api/notaas?dl=pdf&id=INVOICE_ID&k=BASE64_KEY
  if (req.method === 'GET' && req.query && req.query.dl && req.query.id && req.query.k) {
    try {
      const apiKey = Buffer.from(String(req.query.k), 'base64').toString('utf8').trim();
      const tipo = String(req.query.dl).toLowerCase() === 'xml' ? 'xml' : 'pdf';
      const idLimpo = String(req.query.id).replace(/[^a-zA-Z0-9_-]/g, '');
      const urlDl = `https://platform.notaas.com.br/api/v1/invoices/${idLimpo}/${tipo}`;
      const upDl = await fetch(urlDl, { headers: { 'x-api-key': apiKey } });
      const bufDl = Buffer.from(await upDl.arrayBuffer());
      res.setHeader('Content-Type', tipo === 'xml' ? 'application/xml' : 'application/pdf');
      res.setHeader('Content-Disposition', `inline; filename="NFSe_${idLimpo}.${tipo}"`);
      return res.status(upDl.status).send(bufDl);
    } catch (e) {
      return res.status(502).send(`Erro ao baixar arquivo oficial: ${e.message}`);
    }
  }

  const targetUrl = req.headers['x-target-url'] || 'https://platform.notaas.com.br/api/v1/emitir';
  const permitido =
    targetUrl.startsWith('https://platform.notaas.com.br/') ||
    targetUrl.startsWith('https://api.notaas.com.br/') ||
    targetUrl.startsWith('https://api-parceiro.sicredi.com.br/');

  if (!permitido) {
    return res.status(403).json({ error: 'Dominio de destino nao permitido no proxy.' });
  }

  try {
    const headersOut = {
      'Content-Type': req.headers['content-type'] || 'application/json',
    };
    if (req.headers['x-api-key']) headersOut['x-api-key'] = req.headers['x-api-key'];
    if (req.headers['authorization']) headersOut['Authorization'] = req.headers['authorization'];

    const fetchOpts = {
      method: req.method,
      headers: headersOut,
    };

    if (req.method !== 'GET' && req.method !== 'HEAD' && req.body) {
      fetchOpts.body = typeof req.body === 'string' ? req.body : JSON.stringify(req.body);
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