/**
 * Onde é o lobby (seção 60.6, nota de tela de 23/10): público (verde), privado num paddock (roxo) ou
 * exclusivo dos apoiadores (dourado). As mesmas cores e rótulos no Criar lobby, na lista de Lobbies,
 * na prévia e na página do lobby. Só texto: quem barra é o banco. Testada em `tests/ondeLobby.test.ts`.
 */

export type ModoOnde = 'publico' | 'privado' | 'exclusivo';

/** Modo de um lobby já criado. */
export function modoDoLobby(l: { paddock_id?: string | null; configuracoes?: { exclusivo?: boolean } | null }): ModoOnde {
  return !l.paddock_id ? 'publico' : l.configuracoes?.exclusivo ? 'exclusivo' : 'privado';
}

/** "🌐 PÚBLICO", "🔒 PRIVADO · VITU", "★ EXCLUSIVO · VITU" (sem sigla, só o nome do modo). */
export function rotuloOnde(modo: ModoOnde, sigla?: string | null): string {
  if (modo === 'publico') return '🌐 PÚBLICO';
  return `${modo === 'exclusivo' ? '★ EXCLUSIVO' : '🔒 PRIVADO'}${sigla ? ` · ${sigla}` : ''}`;
}

/** Etiqueta curta dos lobbies: "🔒 VITU", "★ Exclusivo · VITU"; o público só onde há etiquetas de sobra. */
export function etiquetaOnde(modo: ModoOnde, sigla?: string | null): string {
  if (modo === 'publico') return '🌐 Público';
  return modo === 'exclusivo' ? `★ Exclusivo${sigla ? ` · ${sigla}` : ''}` : `🔒 ${sigla || 'Paddock'}`;
}

/** Texto da faixa de confirmação do Criar lobby (sem o "Não muda depois de criado."). */
export function textoOnde(modo: ModoOnde, nomePaddock?: string | null): string {
  if (modo === 'publico') return 'Qualquer piloto da plataforma pode entrar no grid.';
  if (!nomePaddock) return 'Escolha acima em qual paddock vai ser o lobby.';
  return modo === 'exclusivo'
    ? `Só os apoiadores do ${nomePaddock}, os moderadores e você correm. Os outros veem o lobby com cadeado e o botão "Torne-se apoiador do canal".`
    : `Só os membros do ${nomePaddock} entram no grid. Os outros veem e podem entrar no paddock.`;
}

/** Texto do botão de criar: "Criar lobby público" / "privado" / "exclusivo". */
export function botaoOnde(modo: ModoOnde): string {
  return `Criar lobby ${modo === 'publico' ? 'público' : modo}`;
}
