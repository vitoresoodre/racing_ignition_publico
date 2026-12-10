/**
 * Lobby de F1 (seção 62 da especificação, etapa 1): listas do Criar lobby da F1 e o texto da
 * configuração na página do lobby. As opções são as de `validar_configuracoes_f1`, no banco:
 * mudou aqui, muda lá (migration nova).
 */
import type { Configuracoes } from './tipos';
import { nomeCurtoDaPista } from './pistas';

/** Jogo do lobby (o ACC, seção 71, desde 05/11). */
export type Jogo = 'gt7' | 'f1' | 'acc';

/** Nome do jogo na tela. */
export const NOME_JOGO: Record<Jogo, string> = { gt7: 'Gran Turismo 7', f1: 'F1 25', acc: 'Assetto Corsa Competizione' };
export const SIGLA_JOGO: Record<Jogo, string> = { gt7: 'GT7', f1: 'F1 25', acc: 'ACC' };

export const jogoDo = (l: { jogo?: Jogo | null }): Jogo => (l.jogo === 'f1' || l.jogo === 'acc' ? l.jogo : 'gt7');

/** Vagas máximas por jogo (as mesmas do `lobby_vagas_check`; no ACC, o teto do dia a dia é `acc_vagas_max`). */
export const VAGAS_MAX: Record<Jogo, number> = { gt7: 16, f1: 20, acc: 30 };

/**
 * Circuitos do F1 25 (calendário de 2025 e os três traçados invertidos). Os nomes das pistas que
 * o GT7 também tem seguem o reconhecimento de `chaveDaPista` (foto e traçado aparecem).
 */
export const PISTAS_F1 = [
  'Albert Park (Austrália)', 'Shanghai International Circuit (China)', 'Suzuka Circuit (Japão)',
  'Bahrain International Circuit', 'Jeddah Corniche Circuit (Arábia Saudita)', 'Miami International Autodrome',
  'Imola (Emília-Romanha)', 'Circuit de Monaco', 'Circuit de Barcelona-Catalunya (Espanha)',
  'Circuit Gilles-Villeneuve (Canadá)', 'Red Bull Ring (Áustria)', 'Silverstone Circuit (Grã-Bretanha)',
  'Circuit de Spa-Francorchamps (Bélgica)', 'Hungaroring (Hungria)', 'Circuit Zandvoort (Holanda)',
  'Autodromo Nazionale Monza (Itália)', 'Baku City Circuit (Azerbaijão)', 'Marina Bay Street Circuit (Singapura)',
  'Circuit of the Americas (Estados Unidos)', 'Autódromo Hermanos Rodríguez (México)',
  'Autódromo de Interlagos (São Paulo)', 'Las Vegas Strip Circuit', 'Lusail International Circuit (Catar)',
  'Yas Marina Circuit (Abu Dhabi)',
  'Silverstone invertida', 'Red Bull Ring invertida', 'Zandvoort invertida',
];

/** Atalhos embaixo do campo Pista. */
export const PISTAS_F1_RAPIDAS = ['Autódromo de Interlagos (São Paulo)', 'Circuit de Spa-Francorchamps (Bélgica)',
  'Silverstone Circuit (Grã-Bretanha)', 'Autodromo Nazionale Monza (Itália)'];

/** Categoria do lobby de F1 (coluna `categoria`): o carro de todo o grid. */
export const CATEGORIAS_F1 = ['F1', 'F2', 'F1 World'] as const;
export const NOME_CATEGORIA_F1: Record<string, string> = {
  F1: 'Carros da F1 (temporada 2025)', F2: 'Carros da F2', 'F1 World': 'F1 World (carros montados)',
};

/** Equipes da F1 em 2025: na corrida em dupla, cada dupla escolhe a sua (o "carro da dupla", seção 36). */
export const EQUIPES_F1 = [
  'McLaren', 'Ferrari', 'Red Bull Racing', 'Mercedes', 'Aston Martin', 'Alpine', 'Haas', 'Racing Bulls', 'Williams', 'Kick Sauber',
];

/** Opções da configuração (texto gravado = texto na tela). */
export const QUALIFICACAO_F1 = ['Sem qualificação', 'One-shot', 'Curta', 'Completa'] as const;
/** Minutos de cada qualificação, gravados em `qualificacao_min` para a Agenda (seção 59). */
export const QUALIFICACAO_F1_MIN: Record<string, number | null> = { 'Sem qualificação': null, 'One-shot': 10, Curta: 18, Completa: 60 };
export const DISTANCIA_F1 = ['3 voltas', '5 voltas', '25%', '35%', '50%', '100%'] as const;
export const CLIMA_F1 = ['Dinâmico', 'Seco', 'Chuva'] as const;
export const DANO_F1 = ['Desligado', 'Reduzido', 'Padrão', 'Simulação'] as const;
export const SAFETY_CAR_F1 = ['Desligado', 'Reduzido', 'Padrão'] as const;
export const COLISOES_F1 = ['Ligadas', 'Desligadas para quem atrapalha', 'Desligadas'] as const;
export const CORTE_CURVA_F1 = ['Normal', 'Rígido'] as const;
export const ASSISTENCIAS_F1 = ['Liberadas', 'Limitadas', 'Proibidas'] as const;

/** Chaves do formulário da F1 (as outras de `configuracoes` são mantidas ao editar). */
export const CHAVES_F1 = ['fast_lobby', 'f1_qualificacao', 'qualificacao_min', 'f1_distancia', 'clima', 'dano', 'f1_safety_car', 'f1_colisoes',
  'f1_corte_curva', 'f1_assistencias', 'f1_parc_ferme', 'f1_volta_formacao', 'crossplay', 'fantasma', 'regras_host',
  'corrida_apos_min', 'carros_permitidos', 'discord', 'f1_corridas'];

/** Lobby de F1 com mais de uma corrida (seção 62.10): até 3 (parâmetro `f1_corridas_max` no banco). */
export const F1_CORRIDAS_MAX = 3;

export interface CorridaF1 { numero: number; pista: string; distancia: string | null }

/** As corridas do lobby, na ordem: a 1 é a pista do lobby; as outras vêm de `f1_corridas`. Fora da F1, só a 1. */
export function corridasDoLobby(l: { pista: string; jogo?: Jogo | null; configuracoes?: Configuracoes | null }): CorridaF1[] {
  const cfg = l.configuracoes ?? {};
  const extras = jogoDo(l) === 'f1' ? cfg.f1_corridas ?? [] : [];
  return [{ numero: 1, pista: l.pista, distancia: cfg.f1_distancia ?? null },
    ...extras.map((c, i) => ({ numero: i + 2, pista: c.pista, distancia: c.distancia ?? null }))];
}

/** "50%" → "50% da distância"; "5 voltas" fica como está. */
export function textoDistancia(d: string | undefined): string | null {
  if (!d) return null;
  return d.endsWith('%') ? `${d} da distância` : d;
}

const simNao = (v: boolean | undefined, sim: string, nao: string) => (v == null ? null : v ? sim : nao);

/** Performance dos carros: na F1 a coluna `bop` guarda a "performance igual". */
export const textoPerformance = (bop: boolean) => (bop ? 'Performance igual' : 'Performance realista');

/**
 * Configuração da F1 para a página do lobby, na ordem da tela; o que não foi informado fica de fora.
 * Os principais vão no cartão da pista; o resto, na aba Configuração.
 */
export function especificacoesF1(cfg: Configuracoes): { principais: [string, string][]; outras: [string, string][] } {
  const par = (rotulo: string, valor: string | null | undefined): [string, string][] => (valor ? [[rotulo, valor]] : []);
  return {
    principais: [
      // Mais de uma corrida (seção 62.10): as corridas a mais, com a distância de cada uma.
      ...(cfg.f1_corridas?.length ? par('Corridas', cfg.f1_corridas.map((c, i) =>
        `${i + 2}ª ${nomeCurtoDaPista(c.pista)}${c.distancia ? ` (${c.distancia})` : ''}`).join(' · ')) : []),
      ...par('Qualificação', cfg.f1_qualificacao),
      ...par(cfg.f1_corridas?.length ? 'Distância da 1ª' : 'Distância', textoDistancia(cfg.f1_distancia)),
      ...par('Clima', cfg.clima),
      ...par('Crossplay', simNao(cfg.crossplay, 'Ligado (PS5, Xbox e PC)', 'Desligado')),
    ],
    outras: [
      ...par('Danos', cfg.dano),
      ...par('Safety car', cfg.f1_safety_car),
      ...par('Colisões', cfg.f1_colisoes),
      ...par('Fantasma', simNao(cfg.fantasma, 'Com fantasma', 'Sem fantasma')),
      ...par('Corte de curva', cfg.f1_corte_curva),
      ...par('Assistências', cfg.f1_assistencias),
      ...par('Parc fermé', simNao(cfg.f1_parc_ferme, 'Sim', 'Não')),
      ...par('Volta de formação', simNao(cfg.f1_volta_formacao, 'Sim', 'Não')),
    ],
  };
}

/**
 * Gamertag do Xbox (seção 62.8): nome de 1 a 15 letras, números e espaços (sem começar ou terminar
 * com espaço) e, se o Xbox pôs, o sufixo "#" com até 14 números ("Major Nelson#881"). Vírgula não.
 * A mesma regra de `piloto_psn_id_check` no banco.
 */
const FORMATO_GAMERTAG = /^[\p{L}\p{N}](?:[\p{L}\p{N} ]{0,13}[\p{L}\p{N}])?(?:#\d{1,14})?$/u;

export function normalizarGamertag(texto: string): string {
  return texto.replace(/\s+/g, ' ').trim();
}

export function gamertagValida(texto: string): boolean {
  return FORMATO_GAMERTAG.test(normalizarGamertag(texto));
}

/** Lista de requisitos para a tela de cadastro (o mesmo formato dos requisitos do ID da PSN). */
export function requisitosGamertag(texto: string): { texto: string; ok: boolean }[] {
  const v = normalizarGamertag(texto);
  const nome = v.split('#')[0];
  return [
    { texto: 'Nome de 1 a 15 caracteres', ok: nome.length >= 1 && nome.length <= 15 },
    { texto: 'Letras, números e espaço; o número depois do # se o Xbox mostrar', ok: v.length > 0 && FORMATO_GAMERTAG.test(v) },
  ];
}

/** EA ID digitado: sem espaços sobrando; vazio = sem EA ID. A mesma regra de `definir_ea_id`. */
export function normalizarEaId(texto: string): string {
  return texto.replace(/\s+/g, ' ').trim();
}

export function erroDoEaId(texto: string): string | null {
  const v = normalizarEaId(texto);
  if (!v) return null;
  if (v.length < 2 || v.length > 30) return 'O EA ID tem de 2 a 30 caracteres.';
  if (/[;,]/.test(v)) return 'O EA ID não pode ter vírgula nem ponto e vírgula.';
  return null;
}
