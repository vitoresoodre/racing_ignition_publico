/**
 * Lobby privado e lobby exclusivo (seção 60): o que mostrar a quem vê o lobby mas não pode correr.
 * Quem é de fora do paddock vê primeiro "Entrar no paddock" (no paddock aberto, entra ali mesmo);
 * o membro que não é apoiador, no exclusivo, vê o link de apoio do paddock ou, sem link, o recado
 * para falar com o líder. Quem barra é o banco (`exigir_membro_paddock`); aqui só o texto.
 * Parte pura, testada em `tests/exclusivo.test.ts`.
 */

export type AcaoBloqueio = 'entrar_paddock_aberto' | 'ver_paddock' | 'link_apoio';

export type Bloqueio = { acao: AcaoBloqueio; texto: string; nota: string };

/** Pode correr no exclusivo: líder, moderador ou apoiador do paddock (o administrador, sempre). */
export function podeCorrerExclusivo(m: { papel: string; apoiador_em: string | null } | null | undefined): boolean {
  return !!m && (m.papel === 'lider' || m.papel === 'moderador' || !!m.apoiador_em);
}

export function bloqueioDoLobby(o: {
  exclusivo: boolean; souMembro: boolean; paddockAberto: boolean; linkApoio: string | null | undefined; sigla?: string;
}): Bloqueio {
  const doPaddock = o.sigla ? ` do paddock ${o.sigla}` : '';
  if (!o.souMembro) {
    return {
      acao: o.paddockAberto ? 'entrar_paddock_aberto' : 'ver_paddock',
      texto: 'Entrar no paddock',
      nota: o.exclusivo
        ? `Lobby exclusivo${doPaddock}: só os pilotos apoiadores participam. Entre no paddock e torne-se apoiador para correr.`
        : `Lobby privado${doPaddock}: só os membros participam. ${o.paddockAberto
          ? 'O paddock é aberto: entre e já pode correr.' : 'Entre no paddock para correr.'}`,
    };
  }
  if (o.linkApoio) {
    return { acao: 'link_apoio', texto: 'Para correr, torne-se apoiador do canal', nota: `Lobby exclusivo para os pilotos apoiadores${doPaddock}.` };
  }
  return {
    acao: 'ver_paddock',
    texto: 'Ver o paddock',
    nota: `Lobby exclusivo para os pilotos apoiadores${doPaddock}. Fale com o líder para virar apoiador.`,
  };
}
