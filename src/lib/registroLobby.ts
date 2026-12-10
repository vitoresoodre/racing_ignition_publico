import { dados, supabase } from './supabase';

/**
 * Registro do lobby para os comissários (seção 45.4): o que aconteceu no lobby, com o horário,
 * lido da tabela lobby_registro (só comissários e o administrador leem). As linhas ficam no banco
 * até `registro_banco_dias` depois de baixadas por `npm run registro`.
 */
export type LinhaRegistro = {
  id: number;
  em: string;
  evento: string;
  piloto_psn: string | null;
  autor_psn: string | null;
  detalhe: string | null;
};

export async function carregarRegistroLobby(lobbyId: string): Promise<LinhaRegistro[]> {
  return dados(await supabase.from('lobby_registro')
    .select('id, em, evento, piloto_psn, autor_psn, detalhe')
    .eq('lobby_id', lobbyId)
    .order('id')) as LinhaRegistro[];
}

/** O texto de um evento; o mesmo do arquivo de `npm run registro` (scripts/registro-lobbies.mjs, função linha). */
export function textoEvento(r: Omit<LinhaRegistro, 'id' | 'em'>): string {
  const quem = r.piloto_psn ?? '?';
  const detalhe = r.detalhe ? ` (${r.detalhe})` : '';
  // Quem fez, quando não foi o próprio piloto (o host, a organização, o administrador).
  const por = r.autor_psn && r.autor_psn !== r.piloto_psn ? ` — por ${r.autor_psn}` : '';
  const textos: Record<string, string> = {
    lobby_criado: `LOBBY CRIADO, host ${quem}${detalhe}`,
    adiado: `LOBBY ADIADO${detalhe}${r.autor_psn ? ` — por ${r.autor_psn}` : ''}`,
    cancelado: `LOBBY CANCELADO${detalhe}${r.autor_psn ? ` — por ${r.autor_psn}` : ''}`,
    host_trocado: `HOST TROCADO: agora é ${quem}${detalhe}`,
    entrou_grid: `${quem} entrou no grid${detalhe}${por}`,
    entrou_fila: `${quem} entrou na fila${detalhe}${por}`,
    subiu_da_fila: `${quem} subiu da fila para o grid${detalhe}`,
    saiu: `${quem} saiu${detalhe}${por}`,
    removido_host: `${quem} foi removido pelo host ou pela organização${detalhe}${por}`,
    perdeu_vaga: `${quem} perdeu a vaga por não confirmar a presença${detalhe}`,
    removido: `${quem} foi removido${detalhe}${por}`,
    fila_encerrada: `${quem} ficou na fila até a largada (fila encerrada)`,
    confirmou_presenca: `${quem} confirmou a presença${detalhe}${por}`,
    dns_retirado: `${quem} teve o DNS retirado: fora do resultado${detalhe}${por}`,
    dns_devolvido: `${quem} voltou a poder ser DNS${detalhe}${por}`,
    virou_amistosa: `VIROU AMISTOSA NA LARGADA${detalhe}`,
    sem_codigo: `CANCELADO NO INÍCIO: SALA SEM CÓDIGO${detalhe}`,
    secundario_criado: `${quem} criou o LOBBY SECUNDÁRIO a partir da fila${detalhe}`,
    foi_para_secundario: `${quem} saiu da fila para o lobby secundário`,
    escolheu_classe: `${quem} escolheu a classe${detalhe}`,
    trocou_classe: `${quem} trocou de classe${detalhe}`,
    substituto_print: `${quem} entrou no resultado como SUBSTITUTO pelo print${detalhe}${por}`,
    substituto_desfeito: `${quem} deixou de ser substituto no resultado${por}`,
    liberado_resultado: `${quem} foi liberado no resultado pelo administrador${detalhe}${por}`,
  };
  return textos[r.evento] ?? `${r.evento}: ${quem}${detalhe}${por}`;
}

/** Evento do lobby (em maiúsculas no texto), para destacar a linha. */
export function eventoDoLobby(evento: string): boolean {
  return ['lobby_criado', 'adiado', 'cancelado', 'host_trocado', 'virou_amistosa', 'sem_codigo'].includes(evento);
}

const HORARIO = new Intl.DateTimeFormat('pt-BR', {
  timeZone: 'America/Sao_Paulo', day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit',
});

/** "31/10 21:04:12", horário de Brasília, como no arquivo. */
export function horarioRegistro(iso: string): string {
  return HORARIO.format(new Date(iso)).replace(',', '');
}
