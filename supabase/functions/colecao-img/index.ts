// My Collection Kpop: busca a foto de um link (de outro site) pelo servidor e devolve a imagem.
// Assim o site consegue guardar uma cópia, mesmo quando o site de origem bloqueia o navegador.
// Aceita link direto da imagem ou link de página (pega a og:image / twitter:image).
// Só para quem está logado; só imagens; até 10 MB; não acessa endereços internos.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const resp = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
const MAX = 10 * 1024 * 1024;
const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36';

function urlOk(s: string): URL | null {
  let u: URL; try { u = new URL(s); } catch { return null; }
  if (!['http:', 'https:'].includes(u.protocol)) return null;
  const h = u.hostname.toLowerCase().replace(/^\[|\]$/g, '');
  if (h === 'localhost' || h.endsWith('.localhost') || h.endsWith('.local') || h.endsWith('.internal') || !h.includes('.') && !h.includes(':')) return null;
  if (/^(127\.|10\.|0\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.)/.test(h)) return null;
  if (h.includes(':') && (h === '::1' || h.startsWith('fc') || h.startsWith('fd') || h.startsWith('fe80') || h.startsWith('::ffff:'))) return null;
  return u;
}

async function pega(u: URL, refer?: string): Promise<Response> {
  const r = await fetch(u, { redirect: 'manual', headers: { 'User-Agent': UA, 'Accept': 'image/avif,image/webp,image/*,text/html;q=0.8,*/*;q=0.5', 'Accept-Language': 'pt-BR,pt;q=0.9,en;q=0.8', ...(refer ? { Referer: refer } : {}) }, signal: AbortSignal.timeout(15000) });
  return r;
}

// segue redirecionamentos checando cada endereço (para não cair em endereço interno)
async function busca(start: URL, refer?: string): Promise<{ r: Response; u: URL }> {
  let u = start;
  for (let i = 0; i < 5; i++) {
    const r = await pega(u, refer);
    if (r.status >= 300 && r.status < 400 && r.headers.get('location')) {
      const nx = urlOk(new URL(r.headers.get('location')!, u).toString()); if (!nx) throw new Error('bloqueado');
      u = nx; continue;
    }
    return { r, u };
  }
  throw new Error('redirecionamentos');
}

async function lerLimitado(r: Response): Promise<Uint8Array> {
  const rd = r.body!.getReader(), parts: Uint8Array[] = []; let n = 0;
  for (;;) { const { done, value } = await rd.read(); if (done) break; n += value.length; if (n > MAX) { rd.cancel(); throw new Error('grande'); } parts.push(value); }
  const out = new Uint8Array(n); let o = 0; for (const p of parts) { out.set(p, o); o += p.length; } return out;
}

function imagemDaPagina(html: string, base: URL): string | null {
  const metas = [...html.matchAll(/<meta\b[^>]*>/gi)].map(m => m[0]);
  const attr = (tag: string, a: string) => { const m = tag.match(new RegExp(`\\b${a}\\s*=\\s*("([^"]*)"|'([^']*)'|([^\\s>]+))`, 'i')); return m ? (m[2] ?? m[3] ?? m[4] ?? '') : ''; };
  for (const want of ['og:image:secure_url', 'og:image', 'twitter:image', 'twitter:image:src']) {
    for (const t of metas) { const k = (attr(t, 'property') || attr(t, 'name')).toLowerCase(); if (k === want) { const c = attr(t, 'content'); if (c) try { return new URL(c.replace(/&amp;/g, '&'), base).toString(); } catch { } } }
  }
  const l = html.match(/<link\b[^>]*rel\s*=\s*["']image_src["'][^>]*>/i); if (l) { const h = attr(l[0], 'href'); if (h) try { return new URL(h, base).toString(); } catch { } }
  return null;
}

Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return resp({ erro: 'método' }, 405);
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, (Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || Deno.env.get('SUPABASE_SECRET_KEY'))!, { auth: { persistSession: false } });
  const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  const { data: u } = await admin.auth.getUser(jwt); if (!u?.user) return resp({ erro: 'login' }, 401);
  let body: { url?: string }; try { body = await req.json(); } catch { return resp({ erro: 'json' }, 400); }
  const alvo = urlOk(String(body.url || '').trim()); if (!alvo) return resp({ erro: 'link' }, 400);
  try {
    let { r, u: fim } = await busca(alvo, alvo.origin + '/');
    let tipo = (r.headers.get('content-type') || '').toLowerCase();
    if (r.ok && tipo.includes('text/html')) { // link de página: pega a imagem principal
      const html = new TextDecoder().decode((await lerLimitado(r)).slice(0, 2_000_000));
      const im = imagemDaPagina(html, fim); const iu = im && urlOk(im); if (!iu) return resp({ erro: 'sem_imagem' }, 422);
      ({ r, u: fim } = await busca(iu, alvo.toString())); tipo = (r.headers.get('content-type') || '').toLowerCase();
    }
    if (!r.ok) return resp({ erro: 'origem', status: r.status }, 502);
    if (!tipo.startsWith('image/') || tipo.includes('svg')) return resp({ erro: 'nao_imagem' }, 422);
    const bytes = await lerLimitado(r);
    return new Response(bytes, { headers: { ...cors, 'Content-Type': tipo.split(';')[0], 'Cache-Control': 'no-store' } });
  } catch (e) {
    return resp({ erro: String((e as Error)?.message || e) === 'grande' ? 'grande' : 'falhou' }, 502);
  }
});
