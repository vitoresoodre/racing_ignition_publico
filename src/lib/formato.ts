import type { Configuracoes, Divisao, EstadoContestacao, StatusLobby, StatusResultado, TipoContestacao } from './tipos';

/** PI armazenado com 2 casas; exibido arredondado (especificação 10.7). */
export function formatarPI(pi: number): string {
  return String(Math.round(pi));
}

/** Variação com sinal e uma casa: +9,7 · −26 · 0 */
export function formatarDelta(delta: number): string {
  const arredondado = Math.round(delta * 10) / 10;
  if (arredondado === 0) return '0';
  const texto = Math.abs(arredondado).toFixed(1).replace(/\.0$/, '').replace('.', ',');
  return (arredondado > 0 ? '+' : '−') + texto;
}

/** Pneus do GT7 por grupo, na ordem de exibição. Na competitiva, só os de Corrida.
 *  Intermediário e Chuva forte ficam fora: são sempre liberados, em qualquer corrida. */
export const PNEUS = [
  { grupo: 'Conforto', tipos: ['Duro', 'Médio', 'Macio'] },
  { grupo: 'Esportivo', tipos: ['Duro', 'Médio', 'Macio'] },
  { grupo: 'Corrida', tipos: ['Duro', 'Médio', 'Macio'] },
  { grupo: 'Terra e neve', tipos: ['Terra', 'Neve'] },
];

/**
 * ["Corrida|Duro", "Corrida|Macio", "Conforto|Macio"] → "Corrida: Duro e Macio · Conforto: Macio".
 * Curto (linha de regras): grupos separados por ";" e, na competitiva (só pneus de Corrida), sem o grupo.
 */
export function textoPneus(marcados: string[], curto?: { competitiva: boolean }): string {
  const lista = (itens: string[]) => (itens.length > 1 ? `${itens.slice(0, -1).join(', ')} e ${itens[itens.length - 1]}` : itens[0]);
  const semGrupo = curto?.competitiva && marcados.every((p) => p.startsWith('Corrida|'));
  return PNEUS.map(({ grupo, tipos }) => {
    const escolhidos = tipos.filter((t) => marcados.includes(`${grupo}|${t}`));
    if (!escolhidos.length) return '';
    return semGrupo ? lista(escolhidos) : `${grupo}: ${lista(escolhidos)}`;
  }).filter(Boolean).join(curto ? '; ' : ' · ');
}

/** Fichas dos pneus, na ordem do GT7; o obrigatório marcado. Na competitiva (só pneus de Corrida), sem o grupo. */
export function fichasDePneus(permitidos: string[], obrigatorios: string[], competitiva: boolean) {
  const todos = new Set([...permitidos, ...obrigatorios]);
  const semGrupo = competitiva && [...todos].every((p) => p.startsWith('Corrida|'));
  return PNEUS.flatMap(({ grupo, tipos }) => tipos
    .filter((t) => todos.has(`${grupo}|${t}`))
    .map((t) => ({
      chave: `${grupo}|${t}`,
      texto: semGrupo ? t : `${t} · ${grupo}`,
      obrigatorio: obrigatorios.includes(`${grupo}|${t}`),
    })));
}

/** Pneus permitidos de um lobby (listas novas ou texto livre dos antigos). */
export function pneusDoLobby(cfg: Configuracoes, curto?: { competitiva: boolean }): string | null {
  return cfg.pneus_permitidos?.length ? textoPneus(cfg.pneus_permitidos, curto) : cfg.pneus || null;
}

/** Paradas obrigatórias nos boxes: "Não" · "1 parada" · "2 paradas" */
export function textoParadas(n: number): string {
  return n === 0 ? 'Não' : n === 1 ? '1 parada' : `${n} paradas`;
}

export function classeDelta(delta: number): string {
  const arredondado = Math.round(delta * 10) / 10;
  return arredondado > 0 ? 'delta sobe' : arredondado < 0 ? 'delta desce' : 'delta zero';
}

export const NOME_DIVISAO: Record<Divisao, string> = {
  faisca: 'Faísca',
  chama: 'Chama',
  combustao: 'Combustão',
  ignicao: 'Ignição',
};

export const NOME_STATUS_LOBBY: Record<StatusLobby, string> = {
  aberto: 'Aberto',
  lotado: 'Lotado',
  na_pista: 'Na pista',
  aguardando_resultado: 'Aguardando resultado',
  com_supervisor: 'Com os comissários',
  publicado: 'Publicado',
  encerrado: 'Encerrado',
  cancelado: 'Cancelado',
};

export const NOME_STATUS_RESULTADO: Record<StatusResultado, string> = {
  FIN: 'Terminou',
  DNF: 'Não terminou',
  DSQ: 'Desclassificado',
  DNS: 'Não largou',
};

export const NOME_TIPO_CONTESTACAO: Record<TipoContestacao, string> = {
  ordem: 'Ordem errada',
  status: 'Status errado',
  outro: 'Outro',
};

export const NOME_ESTADO_CONTESTACAO: Record<EstadoContestacao, string> = {
  aberta: 'Aguardando o comissário',
  mantida: 'Resultado mantido',
  corrigida: 'Resultado corrigido',
};

export function formatarHora(iso: string): string {
  return new Date(iso).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
}

function mesmoDia(a: Date, b: Date): boolean {
  return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
}

/** Hoje · Amanhã · Ontem · sex., 27/09 */
export function formatarDia(iso: string): string {
  const data = new Date(iso);
  const hoje = new Date();
  const amanha = new Date(hoje); amanha.setDate(hoje.getDate() + 1);
  const ontem = new Date(hoje); ontem.setDate(hoje.getDate() - 1);
  if (mesmoDia(data, hoje)) return 'Hoje';
  if (mesmoDia(data, amanha)) return 'Amanhã';
  if (mesmoDia(data, ontem)) return 'Ontem';
  return data.toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit' });
}

export function formatarDataHora(iso: string): string {
  return `${formatarDia(iso)}, ${formatarHora(iso)}`;
}

/** em 25 min · em 2 h · há 5 min · agora */
export function tempoRelativo(iso: string, agora = Date.now()): string {
  const minutos = Math.round((new Date(iso).getTime() - agora) / 60000);
  const abs = Math.abs(minutos);
  if (abs < 1) return 'agora';
  const texto = abs < 60 ? `${abs} min` : abs < 48 * 60 ? `${Math.round(abs / 60)} h` : `${Math.round(abs / 1440)} dias`;
  return minutos > 0 ? `em ${texto}` : `há ${texto}`;
}

/** Converte ISO para o valor de um <input type="datetime-local"> no fuso do aparelho. */
export function paraCampoDataHora(iso: string): string {
  const d = new Date(iso);
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export function deCampoDataHora(valor: string): string {
  return new Date(valor).toISOString();
}

/** Regras do host digitadas uma por linha → lista sem linhas vazias. */
export function linhasDeRegras(texto: string): string[] {
  return texto.split(/\r?\n/).map((r) => r.replace(/\s+/g, ' ').trim()).filter(Boolean);
}

/** Início da corrida (só informativo): início do lobby + corrida_apos_min. */
export function inicioCorrida(lobby: { horario_largada: string; configuracoes: Configuracoes | null }): string | null {
  const apos = lobby.configuracoes?.corrida_apos_min;
  return apos == null ? null : new Date(new Date(lobby.horario_largada).getTime() + apos * 60000).toISOString();
}
