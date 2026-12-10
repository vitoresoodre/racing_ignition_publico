/**
 * Link do Discord no lobby (seção 57): só convite do Discord, com as mesmas regras do gatilho
 * `validar_link_discord` do banco. Devolve o link completo, '' (vazio) ou null (inválido).
 */
export function normalizarDiscord(texto: string): string | null {
  let v = texto.trim();
  if (!v) return '';
  v = v.replace(/^(https?:\/\/)?(www\.)?/i, '').replace(/[?#].*$/, '').replace(/\/+$/, '');
  let m = /^discord\.gg\/([a-z0-9-]{2,64})$/i.exec(v);
  if (m) return `https://discord.gg/${m[1]}`;
  m = /^(?:discord|discordapp)\.com\/invite\/([a-z0-9-]{2,64})$/i.exec(v);
  if (m) return `https://discord.com/invite/${m[1]}`;
  return null;
}

/** O que aparece no botão: o convite sem o https://. */
export function textoDiscord(link: string): string {
  return link.replace(/^https:\/\//, '');
}
