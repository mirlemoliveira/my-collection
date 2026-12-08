// my collection: identificação automática de photocards com o Claude.
// A chave da Anthropic fica guardada nos segredos do Supabase (ANTHROPIC_API_KEY), nunca no site.
// Limite por pessoa por MÊS, contado por card conferido pela IA: IA_LIMITE_MES (padrão 10); apoiadoras: IA_LIMITE_APOIADORA (padrão: 10 a mais). Administradoras não têm limite.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const MODELO = Deno.env.get('IA_MODELO') || 'claude-sonnet-5-5';
const MAX_PESSOAS = Number(Deno.env.get('IA_MAX_PESSOAS') || 600); // pessoas por mês com identificação automática (apoiadoras e administradoras sempre entram)
const LIMITE_BASE = Number(Deno.env.get('IA_LIMITE_MES') || 10), LIMITE_APOIO = Number(Deno.env.get('IA_LIMITE_APOIADORA') || LIMITE_BASE + 10);
const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const resp = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return resp({ erro: 'método' }, 405);
  const key = Deno.env.get('ANTHROPIC_API_KEY');
  if (!key) return resp({ erro: 'sem_chave' }, 503);

  const url = Deno.env.get('SUPABASE_URL')!, admin = createClient(url, (Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || Deno.env.get('SUPABASE_SECRET_KEY'))!, { db: { schema: 'colecao' }, auth: { persistSession: false } });
  const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  const { data: u } = await admin.auth.getUser(jwt);
  const user = u?.user; if (!user) return resp({ erro: 'login' }, 401);

  let body: { tipo?: string; prompt?: string; imagem?: string; status?: boolean; novo?: boolean };
  try { body = await req.json(); } catch { return resp({ erro: 'json' }, 400); }

  const { data: adm } = await admin.from('admins').select('email').eq('email', (user.email || '').toLowerCase()).maybeSingle();
  const ilimitado = !!adm;
  const { data: apo } = await admin.from('apoiadoras').select('user_id').eq('user_id', user.id).maybeSingle();
  const LIMITE = apo ? LIMITE_APOIO : LIMITE_BASE;
  const dia = new Date(Date.now() - 3 * 3600e3).toISOString().slice(0, 7) + '-01'; // mês no horário de Brasília (guardado como dia 1º)
  const { data: uso } = await admin.from('ia_uso').select('fotos, conferir').eq('user_id', user.id).eq('dia', dia).maybeSingle();
  const fotos = uso?.fotos || 0, conferir = uso?.conferir || 0; // fotos = cards contados no mês
  let restante = ilimitado ? 999 : Math.max(0, LIMITE - fotos), vagas = false;
  if (!ilimitado && !apo && !uso) {
    const { count } = await admin.from('ia_uso').select('user_id', { count: 'exact', head: true }).eq('dia', dia);
    if ((count || 0) >= MAX_PESSOAS) { vagas = true; restante = 0; }
  }
  if (body.status) return resp({ restante, limite: ilimitado ? null : LIMITE, vagas });
  if (vagas) return resp({ erro: 'limite', restante: 0, limite: LIMITE, vagas: true }, 429);

  const tipo = body.tipo === 'cards' ? 'cards' : 'conferir', conta = tipo === 'conferir' && !!body.novo;
  if (!ilimitado) {
    if ((tipo === 'cards' || conta) && fotos >= LIMITE) return resp({ erro: 'limite', restante: 0, limite: LIMITE }, 429);
    if (tipo === 'conferir' && !conta && conferir >= fotos * 6 + 12) return resp({ erro: 'limite', restante, limite: LIMITE }, 429);
  }
  const prompt = String(body.prompt || '').slice(0, 4000), img = String(body.imagem || '');
  const m = img.match(/^data:(image\/(?:jpeg|png|webp));base64,(.+)$/);
  if (!prompt || !m || img.length > 6_000_000) return resp({ erro: 'entrada' }, 400);

  const r = await fetch('https://api.anthropic.com/v1/messages', {
    method: 'POST',
    headers: { 'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
    body: JSON.stringify({ model: MODELO, max_tokens: 1500, messages: [{ role: 'user', content: [{ type: 'image', source: { type: 'base64', media_type: m[1], data: m[2] } }, { type: 'text', text: prompt }] }] }),
  });
  if (!r.ok) { const t = await r.text(); return resp({ erro: 'ia', status: r.status, detalhe: t.slice(0, 300) }, r.status === 429 ? 503 : 502); }
  const j = await r.json(); const texto = (j.content || []).map((c: { text?: string }) => c.text || '').join('');

  await admin.from('ia_uso').upsert({ user_id: user.id, dia, fotos: fotos + (conta ? 1 : 0), conferir: conferir + (tipo === 'conferir' ? 1 : 0) });
  let dados: unknown = null; const a = texto.indexOf('{'), b = texto.lastIndexOf('}');
  if (a >= 0 && b > a) { try { dados = JSON.parse(texto.slice(a, b + 1)); } catch { /* */ } }
  return resp({ dados, restante: ilimitado ? 999 : Math.max(0, LIMITE - fotos - (conta ? 1 : 0)), limite: ilimitado ? null : LIMITE });
});
