import nodemailer from 'nodemailer';

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'Metodo nao permitido' });

  try {
    const payload = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
    const { to, subject, body, attachments } = payload;

    if (!to) {
      return res.status(400).json({ ok: false, error: 'Destinatario obrigatorio' });
    }

    const emailUser = process.env.GMAIL_USER || 'eletroheinzen@gmail.com';
    const emailPass = process.env.GMAIL_APP_PASSWORD || process.env.SMTP_PASS;

    if (!emailPass) {
      return res.status(503).json({
        ok: false,
        error: 'GMAIL_APP_PASSWORD nao configurada na Vercel. Configure a Senha de App em Vercel > Settings > Environment Variables.',
      });
    }

    const transporter = nodemailer.createTransport({
      host: 'smtp.gmail.com',
      port: 465,
      secure: true,
      auth: {
        user: emailUser,
        pass: emailPass.replace(/\s+/g, ''),
      },
    });

    const mailOptions = {
      from: `"Eletro Heinzen" <${emailUser}>`,
      to: Array.isArray(to) ? to.join(', ') : to,
      subject: subject || 'Documentos Fiscais - Eletro Heinzen',
      text: body || '',
      attachments: (attachments || []).map(a => ({
        filename: a.name || a.filename || 'documento.pdf',
        content: Buffer.from(a.base64 || a.content, 'base64'),
        contentType: a.mime || 'application/pdf',
      })),
    };

    const info = await transporter.sendMail(mailOptions);
    return res.status(200).json({
      ok: true,
      messageId: info.messageId,
      destinatarios: mailOptions.to,
      totalAnexos: mailOptions.attachments.length,
    });
  } catch (error) {
    return res.status(500).json({
      ok: false,
      error: error.message || String(error),
    });
  }
}