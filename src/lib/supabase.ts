import { createClient, type PostgrestError } from '@supabase/supabase-js';

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const chave = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined;

if (!url || !chave) {
  throw new Error('Configure VITE_SUPABASE_URL e VITE_SUPABASE_ANON_KEY no arquivo .env.local (veja .env.example).');
}

/**
 * Erro trazido por um link de e-mail (#error_code=...), lido antes de o Supabase
 * limpar o endereço. Ex.: link de nova senha vencido ou já usado.
 */
export const erroDoLink: string | null = (() => {
  const p = new URLSearchParams(window.location.hash.slice(1));
  const q = new URLSearchParams(window.location.search);
  const codigo = p.get('error_code') ?? q.get('error_code');
  if (!codigo && !p.get('error') && !q.get('error')) return null;
  return codigo === 'otp_expired'
    ? 'Este link expirou ou já foi usado. Cada pedido novo cancela o anterior: peça outro e abra o e-mail mais recente.'
    : 'Não foi possível usar este link. Peça um novo.';
})();

export const supabase = createClient(url, chave);

const TRADUCOES: [RegExp, string][] = [
  [/Invalid login credentials/i, 'E-mail ou senha incorretos.'],
  [/Email not confirmed/i, 'Confirme seu e-mail antes de entrar. O link foi enviado no cadastro.'],
  [/User already registered/i, 'Já existe uma conta com esse e-mail.'],
  [/Database error saving new user/i, 'Não foi possível criar a conta: esse ID da PSN (ou Gamertag) já está em uso ou tem formato inválido.'],
  [/Password should be at least/i, 'A senha precisa ter pelo menos 6 caracteres.'],
  [/rate limit|too many requests/i, 'Muitas tentativas seguidas. Espere alguns minutos e tente de novo.'],
  [/Failed to fetch|NetworkError/i, 'Sem conexão com o servidor. Verifique sua internet.'],
];

/** Avisa a sessão que o banco pediu o aceite dos termos (conta antiga com o app já aberto). */
export const EVENTO_TERMOS_PENDENTES = 'ri:termos-pendentes';

/** Mensagem legível para a tela. Os erros das funções do banco já vêm em português. */
export function mensagemDeErro(erro: unknown): string {
  const texto =
    erro instanceof Error ? erro.message
    : typeof erro === 'object' && erro && 'message' in erro ? String((erro as { message: unknown }).message)
    : String(erro);
  // O banco recusou por falta do aceite dos termos: o site abre a tela de aceite.
  if (/Aceite os Termos de uso/i.test(texto)) window.dispatchEvent(new Event(EVENTO_TERMOS_PENDENTES));
  for (const [padrao, traducao] of TRADUCOES) if (padrao.test(texto)) return traducao;
  return texto;
}

/** Desembrulha a resposta do Supabase: devolve os dados ou lança o erro. */
export function dados<T>(resposta: { data: T | null; error: PostgrestError | null }): T {
  if (resposta.error) throw new Error(resposta.error.message);
  return resposta.data as T;
}

/** Chama uma função do banco (RPC). */
export async function rpc<T = void>(nome: string, argumentos?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(nome, argumentos);
  if (error) throw new Error(error.message);
  return data as T;
}

/** Aciona a fila do PI depois de publicar ou corrigir. Falha aqui não desfaz a publicação. */
export async function processarFilaPi(): Promise<boolean> {
  const { error } = await supabase.functions.invoke('processar-pi');
  return !error;
}
