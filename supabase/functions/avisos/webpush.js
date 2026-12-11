// Web Push sem biblioteca: VAPID (RFC 8292) + criptografia aes128gcm (RFC 8291/8188).
// Só usa WebCrypto, então roda igual no Deno (Edge Function) e no Node (teste).
const te = new TextEncoder();

export function b64u(buf) {
  const b = buf instanceof Uint8Array ? buf : new Uint8Array(buf);
  let s = "";
  for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
export function deb64u(str) {
  const s = str.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((str.length + 3) % 4);
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
function concat(...partes) {
  const out = new Uint8Array(partes.reduce((n, p) => n + p.length, 0));
  let o = 0;
  for (const p of partes) { out.set(p, o); o += p.length; }
  return out;
}

/** Gera um par de chaves VAPID. Devolve { publica (b64url, ponto não comprimido), privadaJwk }. */
export async function gerarVapid() {
  const par = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const publica = new Uint8Array(await crypto.subtle.exportKey("raw", par.publicKey));
  const privadaJwk = await crypto.subtle.exportKey("jwk", par.privateKey);
  return { publica: b64u(publica), privadaJwk };
}

async function hkdf(salt, ikm, info, tamanho) {
  const chave = await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, chave, tamanho * 8);
  return new Uint8Array(bits);
}

/** Criptografa o conteúdo para a inscrição (aes128gcm, um único registro). */
export async function criptografar(payload, p256dhB64, authB64, opcoes = {}) {
  const uaPublica = deb64u(p256dhB64);
  const authSecret = deb64u(authB64);
  const as = opcoes.parLocal || await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const asPublica = new Uint8Array(await crypto.subtle.exportKey("raw", as.publicKey));
  const uaChave = await crypto.subtle.importKey("raw", uaPublica, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const ecdh = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: uaChave }, as.privateKey, 256));
  const keyInfo = concat(te.encode("WebPush: info\0"), uaPublica, asPublica);
  const ikm = await hkdf(authSecret, ecdh, keyInfo, 32);
  const salt = opcoes.salt || crypto.getRandomValues(new Uint8Array(16));
  const cek = await hkdf(salt, ikm, te.encode("Content-Encoding: aes128gcm\0"), 16);
  const nonce = await hkdf(salt, ikm, te.encode("Content-Encoding: nonce\0"), 12);
  const texto = concat(te.encode(payload), new Uint8Array([2])); // delimitador do último registro
  const chaveAes = await crypto.subtle.importKey("raw", cek, "AES-GCM", false, ["encrypt"]);
  const cifrado = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, chaveAes, texto));
  const rs = new Uint8Array(4);
  new DataView(rs.buffer).setUint32(0, 4096);
  return concat(salt, rs, new Uint8Array([asPublica.length]), asPublica, cifrado);
}

/** Cabeçalho Authorization VAPID para o servidor de push do endpoint. */
export async function cabecalhoVapid(endpoint, publicaB64, privadaJwk, contato) {
  const aud = new URL(endpoint).origin;
  const cab = b64u(te.encode(JSON.stringify({ typ: "JWT", alg: "ES256" })));
  const exp = Math.floor(Date.now() / 1000) + 12 * 3600;
  const corpo = b64u(te.encode(JSON.stringify({ aud, exp, sub: contato })));
  const chave = await crypto.subtle.importKey("jwk", privadaJwk, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const ass = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, chave, te.encode(cab + "." + corpo)));
  return `vapid t=${cab}.${corpo}.${b64u(ass)}, k=${publicaB64}`;
}

/** Envia uma notificação. Devolve o status HTTP do servidor de push. */
export async function enviarPush(insc, payload, vapid, ttl = 86400) {
  const corpo = await criptografar(payload, insc.p256dh, insc.auth);
  const r = await fetch(insc.endpoint, {
    method: "POST",
    headers: {
      "Content-Encoding": "aes128gcm",
      "Content-Type": "application/octet-stream",
      TTL: String(ttl),
      Urgency: "normal",
      Authorization: await cabecalhoVapid(insc.endpoint, vapid.publica, vapid.privadaJwk, vapid.contato),
    },
    body: corpo,
  });
  return r.status;
}
