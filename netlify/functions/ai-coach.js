// Netlify Function: /.netlify/functions/ai-coach
// Oculta tu GEMINI_API_KEY en el servidor, valida sesión y cuota en Supabase,
// y aplica motor Anti-503 con timeout corto (4.5s) para nunca pasarse de los 10s gratis de Netlify.

const MODELS = [
  'gemini-2.5-flash-lite',
  'gemini-2.5-flash',
  'gemini-2.0-flash-lite'
];

function jsonRes(statusCode, obj) {
  return {
    statusCode,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store'
    },
    body: JSON.stringify(obj)
  };
}

async function fetchWithTimeout(url, options, timeoutMs) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const res = await fetch(url, { ...options, signal: ctrl.signal });
    clearTimeout(timer);
    return res;
  } catch (err) {
    clearTimeout(timer);
    throw err;
  }
}

exports.handler = async function (event) {
  if (event.httpMethod === 'OPTIONS') {
    return jsonRes(200, { ok: true });
  }
  if (event.httpMethod !== 'POST') {
    return jsonRes(405, { error: 'Método no permitido' });
  }

  const GEMINI_API_KEY = (process.env.GEMINI_API_KEY || '').trim();
  const SUPABASE_URL = (process.env.SUPABASE_URL || '').trim().replace(/\/+$/, '');
  const SUPABASE_ANON_KEY = (process.env.SUPABASE_ANON_KEY || '').trim();

  if (!GEMINI_API_KEY || !SUPABASE_URL || !SUPABASE_ANON_KEY) {
    return jsonRes(500, {
      error: 'Faltan variables de entorno en Netlify (GEMINI_API_KEY, SUPABASE_URL o SUPABASE_ANON_KEY).'
    });
  }

  // 1. Verificar JWT de Supabase enviado por el usuario
  const authHeader = event.headers.authorization || event.headers.Authorization || '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    return jsonRes(401, { error: 'Inicia sesión para usar MaxFit AI.' });
  }

  // 2. Validar permisos y consumir 1 consulta vía RPC atómica en Supabase
  const monthKey = new Date().toISOString().slice(0, 7);
  let quota;
  try {
    const qRes = await fetchWithTimeout(
      SUPABASE_URL + '/rest/v1/rpc/consume_ai_quota',
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'apikey': SUPABASE_ANON_KEY,
          'Authorization': 'Bearer ' + token
        },
        body: JSON.stringify({ p_month: monthKey })
      },
      3000
    );

    if (!qRes.ok) {
      const txt = await qRes.text();
      return jsonRes(401, { error: 'Sesión expirada o sin permisos (' + qRes.status + '): ' + txt.slice(0, 120) });
    }
    quota = await qRes.json();
    if (!quota || !quota.allowed) {
      return jsonRes(403, { error: (quota && quota.reason) || 'Acceso a MaxFit AI no disponible en tu plan.', quota });
    }
  } catch (err) {
    return jsonRes(502, { error: 'No se pudo validar tu sesión con Supabase. Intenta de nuevo.' });
  }

  // 3. Parsear cuerpo de la petición
  let body;
  try {
    body = JSON.parse(event.body || '{}');
  } catch (e) {
    return jsonRes(400, { error: 'JSON inválido.' });
  }

  const contents = Array.isArray(body.contents) ? body.contents.slice(-12) : [];
  if (!contents.length) {
    return jsonRes(400, { error: 'Mensaje vacío.' });
  }

  const payload = { contents };
  if (body.systemInstruction) {
    payload.systemInstruction = body.systemInstruction;
  }

  // 4. Cascada Anti-503 con timeout seguro por modelo (máx ~8.5s totales)
  const attempts = [];
  for (let i = 0; i < MODELS.length; i++) {
    const model = MODELS[i];
    const url = 'https://generativelanguage.googleapis.com/v1beta/models/' + encodeURIComponent(model) + ':generateContent';
    try {
      const gRes = await fetchWithTimeout(
        url,
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'X-goog-api-key': GEMINI_API_KEY
          },
          body: JSON.stringify(payload)
        },
        4200
      );

      if (gRes.ok) {
        const data = await gRes.json();
        const c0 = data && data.candidates && data.candidates[0];
        const reply = (c0 && c0.content && c0.content.parts && c0.content.parts[0] && c0.content.parts[0].text)
          ? c0.content.parts[0].text
          : 'No recibí respuesta del modelo.';
        return jsonRes(200, {
          ok: true,
          reply,
          model,
          quota: { used: quota.used, limit: quota.limit }
        });
      }

      const rawErr = await gRes.text();
      attempts.push(model + ': HTTP ' + gRes.status);
      if (gRes.status !== 503 && gRes.status !== 429 && gRes.status !== 404) {
        return jsonRes(502, { error: 'Gemini respondió HTTP ' + gRes.status + ': ' + rawErr.slice(0, 140) });
      }
    } catch (fe) {
      attempts.push(model + ': timeout');
    }
  }

  return jsonRes(503, {
    error: 'Los servidores de Gemini están saturados en este segundo (' + attempts.join(' · ') + '). Intenta de nuevo en unos segundos.'
  });
};
