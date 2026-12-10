// Edge Function admin-usuarios: o administrador inclui ou exclui contas, confirma e-mails,
// define uma senha nova e troca o e-mail de login.
// Contas de login só podem ser criadas ou apagadas com a chave de serviço do
// Auth, que não pode ficar no site. A função confere, com o login de quem
// chamou, se é administrador antes de agir.
//
// Corpo: { acao: 'criar', psn_id, nome_gt7, email, senha } | { acao: 'excluir', id } (apaga ou anonimiza) | { acao: 'confirmar_email', id }
//      | { acao: 'definir_senha', id, senha } | { acao: 'trocar_email', id, email }
// Resposta: { ok: true } ou { erro: 'mensagem' } (sempre 200, exceto login ausente).

import { createClient } from 'npm:@supabase/supabase-js@2';
import { excluirConta } from '../_contas/excluirConta.ts';
import { comCors } from '../_shared/cors.ts';

const URL_PROJETO = Deno.env.get('SUPABASE_URL')!;
const servico = createClient(URL_PROJETO, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

const FORMATO_PSN = /^[A-Za-z][A-Za-z0-9_-]{2,15}$/;
const FORMATO_EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

const cors = {
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

function responder(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
}

function senhaValida(senha: string): boolean {
  return senha.length >= 8 && /[A-Za-z]/.test(senha) && /\d/.test(senha);
}

Deno.serve(comCors(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const { data: quem } = await servico.auth.getUser(token);
  if (!quem?.user) return responder({ erro: 'Faça login para continuar.' }, 401);

  // Consulta como o próprio usuário: eh_administrador usa auth.uid().
  const comoUsuario = createClient(URL_PROJETO, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: admin } = await comoUsuario.rpc('eh_administrador');
  if (!admin) return responder({ erro: 'Só administradores podem gerenciar usuários.' });

  const corpo = await req.json().catch(() => ({}));

  if (corpo.acao === 'criar') {
    const psn = String(corpo.psn_id ?? '').trim();
    const nomeGt7 = String(corpo.nome_gt7 ?? '').replace(/\s+/g, ' ').trim();
    const email = String(corpo.email ?? '').trim().toLowerCase();
    const senha = String(corpo.senha ?? '');
    if (!FORMATO_PSN.test(psn)) return responder({ erro: 'ID da PSN inválido: 3 a 16 caracteres, começando com letra; só letras, números, - e _.' });
    if (!nomeGt7 || nomeGt7.length > 30 || /[;,]/.test(nomeGt7)) return responder({ erro: 'Nome no GT7 inválido: 1 a 30 caracteres, sem ponto e vírgula nem vírgula.' });
    if (!FORMATO_EMAIL.test(email)) return responder({ erro: 'Digite um e-mail válido, como nome@exemplo.com.' });
    if (!senhaValida(senha)) return responder({ erro: 'A senha precisa de pelo menos 8 caracteres, com uma letra e um número.' });

    const { data: livre } = await comoUsuario.rpc('psn_disponivel', { p_psn: psn });
    if (!livre) return responder({ erro: 'Esse ID da PSN já tem conta no Racing Ignition.' });

    const { error } = await servico.auth.admin.createUser({
      email, password: senha, email_confirm: true, user_metadata: { psn_id: psn, nome_gt7: nomeGt7, criado_pelo_admin: true },
    });
    if (error) {
      if (/already been registered|already exists/i.test(error.message)) return responder({ erro: 'Já existe uma conta com esse e-mail.' });
      return responder({ erro: `Não foi possível criar a conta: ${error.message}` });
    }
    return responder({ ok: true });
  }

  if (corpo.acao === 'excluir') {
    const id = String(corpo.id ?? '');
    if (id === quem.user.id) return responder({ erro: 'Você não pode excluir a sua própria conta.' });

    const erro = await excluirConta(servico, id);
    return responder(erro ? { erro } : { ok: true });
  }

  // Para quem não consegue abrir o link de confirmação (spam, e-mail digitado errado etc.).
  if (corpo.acao === 'confirmar_email') {
    const id = String(corpo.id ?? '');
    const { error } = await servico.auth.admin.updateUserById(id, { email_confirm: true });
    if (error) return responder({ erro: `Não foi possível confirmar o e-mail: ${error.message}` });
    return responder({ ok: true });
  }

  // Piloto esqueceu a senha e não consegue usar o "Esqueci a senha".
  if (corpo.acao === 'definir_senha') {
    const id = String(corpo.id ?? '');
    const senha = String(corpo.senha ?? '');
    if (!senhaValida(senha)) return responder({ erro: 'A senha precisa de pelo menos 8 caracteres, com uma letra e um número.' });
    const { error } = await servico.auth.admin.updateUserById(id, { password: senha });
    if (error) return responder({ erro: `Não foi possível definir a senha: ${error.message}` });
    return responder({ ok: true });
  }

  // E-mail digitado errado no cadastro: o novo já fica confirmado.
  if (corpo.acao === 'trocar_email') {
    const id = String(corpo.id ?? '');
    const email = String(corpo.email ?? '').trim().toLowerCase();
    if (!FORMATO_EMAIL.test(email)) return responder({ erro: 'Digite um e-mail válido, como nome@exemplo.com.' });
    const { error } = await servico.auth.admin.updateUserById(id, { email, email_confirm: true });
    if (error) {
      if (/already been registered|already exists|email_exists/i.test(error.message)) return responder({ erro: 'Já existe uma conta com esse e-mail.' });
      return responder({ erro: `Não foi possível trocar o e-mail: ${error.message}` });
    }
    return responder({ ok: true });
  }

  return responder({ erro: 'Ação desconhecida.' });
}));
