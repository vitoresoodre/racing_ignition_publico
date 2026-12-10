// Cálculo do PI: pontos de 25 a 0 por posição (seção 31, desde 05/10) ou Elo em
// pares (seção 10, modelo antigo, modo_pontos = 0); divisões (seções 13 e 30).
//
// Funções puras: sem banco e sem relógio. O mesmo arquivo é usado pelo site
// (prévia na conferência do resultado) e pela Edge Function processar-pi
// (cálculo oficial), então não pode importar nada específico de Deno ou do Vite.

export type StatusResultado = 'FIN' | 'DNF' | 'DSQ' | 'DNS';
export type StatusPi = 'provisorio' | 'estabelecido';
export type Divisao = 'faisca' | 'chama' | 'combustao' | 'ignicao';

export interface ParametrosPI {
  kProvisorio: number;
  kEstabelecido: number;
  pesoEstabelecidoVsProvisorio: number;
  penalidadeDnf: number;
  penalidadeDsq: number;
  penalidadeDns: number;
  corridasAteEstabelecido: number;
  limiteChama: number;
  limiteCombustao: number;
  limiteIgnicao: number;
  margemDescida: number;
  /**
   * 0 = divisão pela faixa do PI com margem, recalculada a cada corrida (modelo antigo, até 05/10);
   * 1 = divisão por decil no fechamento do turno (seção 30): a corrida não mexe na divisão.
   */
  modoDivisao: 0 | 1;
  piInicial: number;
  /** Reinício suave a cada turno: PI_novo = piInicial + compressão × (PI − piInicial). */
  turnoCompressao: number;
  /** Fatias do fechamento do turno, em %, de cima para baixo. */
  fatiaIgnicao: number;
  fatiaCombustao: number;
  fatiaChama: number;
  fatiaFaisca: number;
  /**
   * 0 = Elo em pares (seção 10, até 05/10); 1 = pontos de 25 (1º) a 0 (último) entre todos que
   * correram, DNF e DSQ no fim da ordem (seção 31, cálculo 3.x); 2 = os 25 a 0 só entre quem
   * terminou, DNF e DSQ com desconto fixo (seção 32, cálculo 4.0).
   */
  modoPontos: 0 | 1 | 2;
  /** Pontos do 1º colocado no modo 1 (o último leva 0). */
  pontosMaximo: number;
  /** Modos 1 e 2: quem estava no lobby e não correu (DNS). */
  pontosDns: number;
  /** Modo 2: quem largou e não terminou (DNF) e o desclassificado (DSQ). */
  pontosDnf: number;
  pontosDsq: number;
  /**
   * Classificação (seção 46, cálculo 4.3), só quando a corrida traz a ordem de largada:
   * bônus de quem largou em 1º (pole) e por posição ganha entre a largada e a chegada, com teto.
   */
  pontosPole: number;
  pontosPosicaoGanha: number;
  pontosPosicoesTeto: number;
  /**
   * Fator do grid (seção 68.2, cálculo 5.0), só no modo 2 e só para quem terminou: os pontos da
   * posição × (1 − fatorGridPor100/100 × (PI − média de quem ficou atrás) ÷ 100), entre o piso e 1.
   * 0 = desligado.
   */
  fatorGridPor100: number;
  fatorGridPiso: number;
  /** Novato (menos competitivas que isto antes da corrida) conta na média como max(PI, fatorGridPiNovato). */
  fatorGridCorridasNovato: number;
  fatorGridPiNovato: number;
  /**
   * Bônus de superação (seção 68.3, cálculo 5.0), só no modo 2 e só para quem terminou: por degrau
   * de divisão de cada piloto de divisão acima que ficou atrás, conforme a divisão de quem ganha
   * (sem divisão = Faísca), até o teto. 0 = desligado.
   */
  superacaoFaisca: number;
  superacaoChama: number;
  superacaoCombustao: number;
  superacaoTeto: number;
}

export const PARAMETROS_PADRAO: ParametrosPI = {
  kProvisorio: 64,
  kEstabelecido: 32,
  pesoEstabelecidoVsProvisorio: 0.5,
  penalidadeDnf: -3,
  penalidadeDsq: -10,
  penalidadeDns: -2,
  corridasAteEstabelecido: 8,
  limiteChama: 1400,
  limiteCombustao: 1600,
  limiteIgnicao: 1800,
  margemDescida: 20,
  modoDivisao: 1,
  piInicial: 1300,
  turnoCompressao: 0.5,
  fatiaIgnicao: 10,
  fatiaCombustao: 20,
  fatiaChama: 30,
  fatiaFaisca: 40,
  modoPontos: 2,
  pontosMaximo: 25,
  pontosDns: -25,
  pontosDnf: -15,
  pontosDsq: -15,
  pontosPole: 2,
  pontosPosicaoGanha: 0.5,
  pontosPosicoesTeto: 3,
  // Cálculo 5.0 desligado por padrão (os exemplos das versões 4.x continuam valendo).
  fatorGridPor100: 0,
  fatorGridPiso: 1,
  fatorGridCorridasNovato: 5,
  fatorGridPiNovato: 1300,
  superacaoFaisca: 0,
  superacaoChama: 0,
  superacaoCombustao: 0,
  superacaoTeto: 0,
};

/** Valores da seção 68 (variação V8, decidida em 04/11; superação pela metade no cálculo 5.2, 06/11).
 * No banco, o fator do grid está desligado desde o cálculo 5.3 (10/11); aqui ficam os valores de quando valeu. */
export const PARAMETROS_CALCULO_5: Pick<ParametrosPI,
  'fatorGridPor100' | 'fatorGridPiso' | 'fatorGridCorridasNovato' | 'fatorGridPiNovato'
  | 'superacaoFaisca' | 'superacaoChama' | 'superacaoCombustao' | 'superacaoTeto'> = {
  fatorGridPor100: 5,
  fatorGridPiso: 0.85,
  fatorGridCorridasNovato: 5,
  fatorGridPiNovato: 1300,
  superacaoFaisca: 2,
  superacaoChama: 1.5,
  superacaoCombustao: 1,
  superacaoTeto: 6,
};

/** Converte a tabela `parametros` do banco (chave → valor). */
export function parametrosDoBanco(valores: Record<string, number>): ParametrosPI {
  const ler = (chave: string): number => {
    const valor = valores[chave];
    if (valor === undefined || valor === null) throw new Error(`Parâmetro ausente: ${chave}`);
    return Number(valor);
  };
  return {
    kProvisorio: ler('k_provisorio'),
    kEstabelecido: ler('k_estabelecido'),
    pesoEstabelecidoVsProvisorio: ler('peso_estabelecido_vs_provisorio'),
    penalidadeDnf: ler('penalidade_dnf'),
    penalidadeDsq: ler('penalidade_dsq'),
    penalidadeDns: ler('penalidade_dns'),
    corridasAteEstabelecido: ler('corridas_ate_estabelecido'),
    limiteChama: ler('limite_chama'),
    limiteCombustao: ler('limite_combustao'),
    limiteIgnicao: ler('limite_ignicao'),
    margemDescida: ler('margem_descida'),
    // Parâmetros da seção 30: sem eles (banco antes da migration), vale o modelo antigo.
    modoDivisao: valores.modo_divisao === undefined ? 0 : Number(valores.modo_divisao) === 1 ? 1 : 0,
    piInicial: Number(valores.pi_inicial ?? 1500),
    turnoCompressao: Number(valores.turno_compressao ?? 1),
    fatiaIgnicao: Number(valores.turno_fatia_ignicao ?? 10),
    fatiaCombustao: Number(valores.turno_fatia_combustao ?? 20),
    fatiaChama: Number(valores.turno_fatia_chama ?? 30),
    fatiaFaisca: Number(valores.turno_fatia_faisca ?? 40),
    // Seção 31: sem os parâmetros (banco antes da migration), vale o Elo.
    modoPontos: ([0, 1, 2].includes(Number(valores.modo_pontos)) ? Number(valores.modo_pontos) : 0) as 0 | 1 | 2,
    pontosMaximo: Number(valores.pontos_maximo ?? 25),
    pontosDns: Number(valores.pontos_dns ?? -25),
    pontosDnf: Number(valores.pontos_dnf ?? -15),
    pontosDsq: Number(valores.pontos_dsq ?? -15),
    // Seção 46: sem os parâmetros (banco antes da migration), a classificação não dá bônus.
    pontosPole: Number(valores.pontos_pole ?? 0),
    pontosPosicaoGanha: Number(valores.pontos_posicao_ganha ?? 0),
    pontosPosicoesTeto: Number(valores.pontos_posicoes_teto ?? 0),
    // Seção 68: sem os parâmetros (banco antes da migration), o cálculo 5.0 fica desligado.
    fatorGridPor100: Number(valores.fator_grid_por_100 ?? 0),
    fatorGridPiso: Number(valores.fator_grid_piso ?? 1),
    fatorGridCorridasNovato: Number(valores.fator_grid_corridas_novato ?? 5),
    fatorGridPiNovato: Number(valores.fator_grid_pi_novato ?? 1300),
    superacaoFaisca: Number(valores.bonus_superacao_faisca ?? 0),
    superacaoChama: Number(valores.bonus_superacao_chama ?? 0),
    superacaoCombustao: Number(valores.bonus_superacao_combustao ?? 0),
    superacaoTeto: Number(valores.bonus_superacao_teto ?? 0),
  };
}

export interface EstadoPiloto {
  pi: number;
  corridasCompetitivas: number;
  statusPi: StatusPi;
  divisao: Divisao | null;
  faltas: number;
}

export interface Participante {
  pilotoId: string;
  status: StatusResultado;
  /** Posição de chegada; obrigatória para FIN, ignorada nos demais. */
  posicao: number | null;
  /** Estado antes da corrida (snapshot). */
  estado: EstadoPiloto;
  /**
   * DNS que aparece no print (correu sem estar na lista do lobby na largada): no modo 1
   * fica com 0, sem falta, como quem correu fora da lista (seção 31).
   */
  correuForaDaLista?: boolean;
  /** Posição de largada (classificação, seção 46); null ou ausente quando não foi informada. */
  posicaoLargada?: number | null;
  /** Lobby multiclasse (seção 55): a classe do piloto (Gr.1 ou Gr.3); ausente nos outros lobbies. */
  classe?: string | null;
  /** Multiclasse: a classe dele chegou ao mínimo de pilotos e vale PI (senão, só os DNS contam). */
  classeValePi?: boolean;
}

export interface VariacaoPI {
  pilotoId: string;
  status: StatusResultado;
  /** null para DNS (fora dos confrontos) e no modo de pontos. */
  kUsado: number | null;
  mediaConfrontos: number | null;
  deltaConfrontos: number;
  penalidade: number;
  /** Bônus da classificação (seção 46), já somados em deltaTotal. */
  bonusPole: number;
  bonusPosicoes: number;
  /** Cálculo 5.0 (seção 68): o fator do grid aplicado aos pontos da posição (1 = sem corte) e o bônus de superação. */
  fatorGrid: number;
  bonusSuperacao: number;
  deltaTotal: number;
  estadoAntes: EstadoPiloto;
  estadoDepois: EstadoPiloto;
}

/** Arredonda para 2 casas, metade para longe do zero. */
export function arredondar2(x: number): number {
  return (Math.sign(x) * Math.round(Math.abs(x) * 100 + 1e-9)) / 100 + 0;
}

/** Probabilidade de A terminar à frente de B (seção 10.3). */
export function expectativa(piA: number, piB: number): number {
  return 1 / (1 + 10 ** ((piB - piA) / 400));
}

const ORDEM_DIVISOES: Divisao[] = ['faisca', 'chama', 'combustao', 'ignicao'];

/** Divisão pela faixa do PI, sem margem. */
export function divisaoPorFaixa(pi: number, p: ParametrosPI): Divisao {
  if (pi >= p.limiteIgnicao) return 'ignicao';
  if (pi >= p.limiteCombustao) return 'combustao';
  if (pi >= p.limiteChama) return 'chama';
  return 'faisca';
}

/** Sobe ao atingir o limite; só desce `margemDescida` abaixo dele (seção 13). */
export function divisaoComMargem(pi: number, atual: Divisao, p: ParametrosPI): Divisao {
  const pelaFaixa = divisaoPorFaixa(pi, p);
  const indiceAtual = ORDEM_DIVISOES.indexOf(atual);
  if (ORDEM_DIVISOES.indexOf(pelaFaixa) >= indiceAtual) return pelaFaixa;
  const comMargem = ORDEM_DIVISOES.indexOf(divisaoPorFaixa(pi + p.margemDescida, p));
  return ORDEM_DIVISOES[Math.min(indiceAtual, comMargem)];
}

function penalidadeDoStatus(status: StatusResultado, p: ParametrosPI): number {
  switch (status) {
    case 'DNF': return p.penalidadeDnf;
    case 'DSQ': return p.penalidadeDsq;
    case 'DNS': return p.penalidadeDns;
    default: return 0;
  }
}

/** Estado do piloto depois da corrida (seções 10.6 e 12). */
function estadoApos(antes: EstadoPiloto, deltaTotal: number, correu: boolean, p: ParametrosPI): EstadoPiloto {
  const pi = arredondar2(antes.pi + deltaTotal);
  const corridasCompetitivas = antes.corridasCompetitivas + (correu ? 1 : 0);
  const faltas = antes.faltas + (correu ? 0 : 1);

  if (p.modoDivisao === 1) {
    // Modelo por turno (seção 30): a divisão só muda no fechamento do turno.
    const statusPi = antes.statusPi === 'provisorio' && corridasCompetitivas < p.corridasAteEstabelecido ? 'provisorio' : 'estabelecido';
    return { pi, corridasCompetitivas, faltas, statusPi, divisao: antes.divisao };
  }

  // Modelo por faixa (modo_divisao = 0), como até 05/10.
  if (antes.statusPi === 'provisorio') {
    if (corridasCompetitivas >= p.corridasAteEstabelecido) {
      // Ao virar estabelecido, entra na divisão da faixa, sem margem.
      return { pi, corridasCompetitivas, faltas, statusPi: 'estabelecido', divisao: divisaoPorFaixa(pi, p) };
    }
    return { pi, corridasCompetitivas, faltas, statusPi: 'provisorio', divisao: null };
  }

  const divisao = divisaoComMargem(pi, antes.divisao ?? divisaoPorFaixa(antes.pi, p), p);
  return { pi, corridasCompetitivas, faltas, statusPi: 'estabelecido', divisao };
}

/** Chave de ordenação: FIN pela posição → DNF (empatados) → DSQ (empatados). */
function chaveDeChegada(participante: Participante): number {
  switch (participante.status) {
    case 'FIN': return participante.posicao!;
    case 'DNF': return 1e9;
    case 'DSQ': return 2e9;
    default: throw new Error('DNS não entra nos confrontos.');
  }
}

function validar(participantes: Participante[]): void {
  const ids = new Set<string>();
  for (const participante of participantes) {
    if (ids.has(participante.pilotoId)) throw new Error(`Piloto repetido: ${participante.pilotoId}`);
    ids.add(participante.pilotoId);
    if (participante.status === 'FIN' && (participante.posicao === null || participante.posicao < 1)) {
      throw new Error(`FIN sem posição: ${participante.pilotoId}`);
    }
  }
}

function variacaoDns(participante: Participante, p: ParametrosPI): VariacaoPI {
  if (p.modoPontos >= 1 && participante.correuForaDaLista) {
    // Correu, mas fora da lista do lobby: 0 e sem falta (seção 31).
    return {
      pilotoId: participante.pilotoId,
      status: 'DNS',
      kUsado: null,
      mediaConfrontos: null,
      deltaConfrontos: 0,
      penalidade: 0,
      bonusPole: 0,
      bonusPosicoes: 0,
      fatorGrid: 1,
      bonusSuperacao: 0,
      deltaTotal: 0,
      estadoAntes: participante.estado,
      estadoDepois: { ...participante.estado },
    };
  }
  const penalidade = p.modoPontos >= 1 ? p.pontosDns : p.penalidadeDns;
  return {
    pilotoId: participante.pilotoId,
    status: 'DNS',
    kUsado: null,
    mediaConfrontos: null,
    deltaConfrontos: 0,
    penalidade,
    bonusPole: 0,
    bonusPosicoes: 0,
    fatorGrid: 1,
    bonusSuperacao: 0,
    deltaTotal: penalidade,
    estadoAntes: participante.estado,
    estadoDepois: estadoApos(participante.estado, penalidade, false, p),
  };
}

/**
 * Corrida competitiva completa: confrontos em pares com snapshot, média
 * ponderada, K por piloto e penalidades de status (seções 10.1 a 10.6).
 */
export function calcularCorrida(participantes: Participante[], p: ParametrosPI = PARAMETROS_PADRAO): VariacaoPI[] {
  validar(participantes);
  if (p.modoPontos >= 1) return calcularPontos(participantes, p);
  const correram = participantes.filter((x) => x.status !== 'DNS');

  return participantes.map((a): VariacaoPI => {
    if (a.status === 'DNS') return variacaoDns(a, p);

    const aEstabelecido = a.estado.statusPi === 'estabelecido';
    let somaPonderada = 0;
    let somaPesos = 0;

    for (const b of correram) {
      if (b.pilotoId === a.pilotoId) continue;
      const chaveA = chaveDeChegada(a);
      const chaveB = chaveDeChegada(b);
      const s = chaveA < chaveB ? 1 : chaveA === chaveB ? 0.5 : 0;
      const e = expectativa(a.estado.pi, b.estado.pi);
      const peso = aEstabelecido && b.estado.statusPi === 'provisorio' ? p.pesoEstabelecidoVsProvisorio : 1;
      somaPonderada += peso * (s - e);
      somaPesos += peso;
    }

    const media = somaPesos > 0 ? somaPonderada / somaPesos : 0;
    const k = aEstabelecido ? p.kEstabelecido : p.kProvisorio;
    const deltaConfrontos = arredondar2(k * media);
    const penalidade = penalidadeDoStatus(a.status, p);
    const deltaTotal = arredondar2(deltaConfrontos + penalidade);

    return {
      pilotoId: a.pilotoId,
      status: a.status,
      kUsado: k,
      mediaConfrontos: media,
      deltaConfrontos,
      penalidade,
      bonusPole: 0,
      bonusPosicoes: 0,
      fatorGrid: 1,
      bonusSuperacao: 0,
      deltaTotal,
      estadoAntes: a.estado,
      estadoDepois: estadoApos(a.estado, deltaTotal, true, p),
    };
  });
}

/**
 * Pontos da posição (seção 31): entre N que correram, o 1º leva `pontosMaximo` e o último 0,
 * proporcionalmente: pontos = máximo × (N − posição) ÷ (N − 1). Ordem FIN (posição) → DNF → DSQ;
 * quem empata (DNFs entre si, DSQs entre si) divide a média das posições que ocupa.
 * Sem penalidade para DNF e DSQ; DNS perde `pontosDns` (exceto quem correu fora da lista).
 */
export function pontosPorPosicao(posicao: number, total: number, p: ParametrosPI = PARAMETROS_PADRAO): number {
  if (total <= 1) return p.pontosMaximo;
  return arredondar2((p.pontosMaximo * (total - posicao)) / (total - 1));
}

/** Bônus da pole (seção 46): quem largou em 1º, tendo terminado ou não (DSQ e DNS ficam sem). */
function bonusDaPole(a: Participante, p: ParametrosPI): number {
  return a.posicaoLargada === 1 ? p.pontosPole : 0;
}

/**
 * Bônus das posições ganhas (seção 46): largada − chegada, só para quem terminou e só quando
 * subiu; cada posição vale `pontosPosicaoGanha`, até `pontosPosicoesTeto`. Perder posição não tira ponto.
 */
export function bonusDasPosicoes(largada: number | null | undefined, chegada: number, p: ParametrosPI = PARAMETROS_PADRAO): number {
  if (largada == null || largada <= chegada) return 0;
  return arredondar2(Math.min(p.pontosPosicoesTeto, (largada - chegada) * p.pontosPosicaoGanha));
}

/** Nível da divisão: Faísca 1 a Ignição 4; sem divisão (ou em avaliação) conta como Faísca (seção 68.3). */
export function nivelDivisao(d: Divisao | null | undefined): number {
  return d ? ORDEM_DIVISOES.indexOf(d) + 1 : 1;
}

/** PI de quem ficou atrás na média do fator do grid: o novato conta como pelo menos fatorGridPiNovato. */
function piParaFatorGrid(x: Participante, p: ParametrosPI): number {
  return x.estado.corridasCompetitivas < p.fatorGridCorridasNovato ? Math.max(x.estado.pi, p.fatorGridPiNovato) : x.estado.pi;
}

/**
 * Fator do grid (seção 68.2): 1 − por100/100 × (PI − média de quem ficou atrás) ÷ 100, entre o
 * piso e 1, com 4 casas. Sem ninguém atrás (ou desligado), 1.
 */
export function fatorDoGrid(pi: number, piAtras: number[], p: ParametrosPI = PARAMETROS_PADRAO): number {
  if (p.fatorGridPor100 <= 0 || piAtras.length === 0) return 1;
  const media = piAtras.reduce((s, x) => s + x, 0) / piAtras.length;
  const fator = 1 - (p.fatorGridPor100 / 100) * ((pi - media) / 100);
  return Math.round(Math.min(1, Math.max(p.fatorGridPiso, fator)) * 10000) / 10000;
}

/**
 * Bônus de superação (seção 68.3): soma dos degraus de cada piloto de divisão acima que ficou
 * atrás × o valor por degrau da divisão de quem ganha, até o teto.
 */
export function bonusDeSuperacao(divisao: Divisao | null | undefined, divisoesAtras: (Divisao | null | undefined)[],
                                 p: ParametrosPI = PARAMETROS_PADRAO): number {
  const nivel = nivelDivisao(divisao);
  const porDegrau = [0, p.superacaoFaisca, p.superacaoChama, p.superacaoCombustao, 0][nivel] ?? 0;
  if (porDegrau <= 0 || p.superacaoTeto <= 0) return 0;
  const degraus = divisoesAtras.reduce((s, d) => s + Math.max(0, nivelDivisao(d) - nivel), 0);
  return arredondar2(Math.min(p.superacaoTeto, degraus * porDegrau));
}

/** Quem ficou atrás de quem terminou (seção 68.2): os que terminaram atrás e os DNF e DSQ. */
function ficaramAtras(a: Participante, participantes: Participante[]): Participante[] {
  return participantes.filter((b) => b.pilotoId !== a.pilotoId
    && (b.status === 'DNF' || b.status === 'DSQ' || (b.status === 'FIN' && b.posicao! > a.posicao!)));
}

function calcularPontos(participantes: Participante[], p: ParametrosPI): VariacaoPI[] {
  // Modo 2 (cálculo 4.0): os pontos da posição são só de quem terminou; DNF e DSQ têm desconto fixo.
  const naOrdem = (x: Participante) => (p.modoPontos === 2 ? x.status === 'FIN' : x.status !== 'DNS');
  const correram = participantes.filter(naOrdem).sort((a, b) => chaveDeChegada(a) - chaveDeChegada(b));
  const total = correram.length;
  // Posição média de cada grupo empatado (mesma chave de chegada).
  const posicaoMedia = new Map<string, number>();
  for (let i = 0; i < total;) {
    let j = i;
    while (j + 1 < total && chaveDeChegada(correram[j + 1]) === chaveDeChegada(correram[i])) j++;
    const media = (i + 1 + j + 1) / 2;
    for (let k = i; k <= j; k++) posicaoMedia.set(correram[k].pilotoId, media);
    i = j + 1;
  }

  return participantes.map((a): VariacaoPI => {
    if (a.status === 'DNS') return variacaoDns(a, p);
    if (!naOrdem(a)) {
      // DNF ou DSQ no modo 2: conta como corrida, sem pontos da posição, com o desconto.
      const desconto = a.status === 'DNF' ? p.pontosDnf : p.pontosDsq;
      const bonusPole = a.status === 'DNF' ? bonusDaPole(a, p) : 0;
      const deltaTotal = arredondar2(desconto + bonusPole);
      return {
        pilotoId: a.pilotoId, status: a.status, kUsado: null, mediaConfrontos: null,
        deltaConfrontos: 0, penalidade: desconto, bonusPole, bonusPosicoes: 0, fatorGrid: 1, bonusSuperacao: 0, deltaTotal,
        estadoAntes: a.estado, estadoDepois: estadoApos(a.estado, deltaTotal, true, p),
      };
    }
    const chegada = posicaoMedia.get(a.pilotoId)!;
    // Cálculo 5.0 (seção 68): só no modo 2 e só para quem terminou.
    const atras = p.modoPontos === 2 && a.status === 'FIN' ? ficaramAtras(a, participantes) : [];
    const fatorGrid = fatorDoGrid(a.estado.pi, atras.map((b) => piParaFatorGrid(b, p)), p);
    const pontos = arredondar2(pontosPorPosicao(chegada, total, p) * fatorGrid);
    const bonusSuperacao = bonusDeSuperacao(a.estado.divisao, atras.map((b) => b.estado.divisao), p);
    const bonusPole = a.status === 'DSQ' ? 0 : bonusDaPole(a, p);
    const bonusPosicoes = a.status === 'FIN' ? bonusDasPosicoes(a.posicaoLargada, chegada, p) : 0;
    const deltaTotal = arredondar2(pontos + bonusPole + bonusPosicoes + bonusSuperacao);
    return {
      pilotoId: a.pilotoId,
      status: a.status,
      kUsado: null,
      mediaConfrontos: null,
      deltaConfrontos: pontos,
      penalidade: 0,
      bonusPole,
      bonusPosicoes,
      fatorGrid,
      bonusSuperacao,
      deltaTotal,
      estadoAntes: a.estado,
      estadoDepois: estadoApos(a.estado, deltaTotal, true, p),
    };
  });
}

/**
 * Competitiva que virou amistosa por não cumprir os requisitos:
 * só os DNS têm efeito (−2 PI e falta). Os demais não aparecem no retorno.
 */
export function calcularSoDns(participantes: Participante[], p: ParametrosPI = PARAMETROS_PADRAO): VariacaoPI[] {
  validar(participantes);
  return participantes.filter((x) => x.status === 'DNS').map((x) => variacaoDns(x, p));
}

/**
 * Lobby multiclasse (seção 55): cada classe é uma corrida à parte, com o seu 1º e o seu último
 * (e a sua pole). A classe que não chegou ao mínimo de pilotos (`classeValePi` = false) fica só
 * com os DNS, como a competitiva que virou amistosa. Sem classe, é a corrida de sempre.
 */
export function calcularPorClasse(participantes: Participante[], p: ParametrosPI = PARAMETROS_PADRAO): VariacaoPI[] {
  if (!participantes.some((x) => x.classe)) return calcularCorrida(participantes, p);
  const grupos = new Map<string, Participante[]>();
  for (const x of participantes) {
    const chave = x.classe ?? '';
    if (!grupos.has(chave)) grupos.set(chave, []);
    grupos.get(chave)!.push(x);
  }
  return [...grupos.values()].flatMap((g) => (g[0].classeValePi === false ? calcularSoDns(g, p) : calcularCorrida(g, p)));
}

// ---------------------------------------------------------------------------
// Turnos (seção 30): divisões por decil no fechamento e reinício suave do PI.
// O banco (turno_fechar, divisao_por_decil, pi_aplicar_evento) faz a mesma conta
// em SQL; os testes de tests/pi.test.ts e supabase/tests/turno_decil.sql usam os
// mesmos casos.
// ---------------------------------------------------------------------------

/** Reinício suave: aproxima do PI inicial mantendo a ordem (1700 → 1500 com 1300 e 0,5). */
export function reinicioSuave(pi: number, p: ParametrosPI = PARAMETROS_PADRAO): number {
  return arredondar2(p.piInicial + p.turnoCompressao * (pi - p.piInicial));
}

/**
 * Cortes do fechamento: quantos pilotos ficam até o fim da Ignição, da Combustão e
 * da Chama (o resto é Faísca). Arredonda para o mais próximo (metade para cima) e,
 * com 4 ou mais pilotos, garante ao menos 1 em cada divisão.
 */
export function cortesDecil(total: number, p: ParametrosPI = PARAMETROS_PADRAO): [number, number, number] {
  const soma = p.fatiaIgnicao + p.fatiaCombustao + p.fatiaChama + p.fatiaFaisca;
  const acumuladas = [p.fatiaIgnicao, p.fatiaIgnicao + p.fatiaCombustao, p.fatiaIgnicao + p.fatiaCombustao + p.fatiaChama];
  const cortes: number[] = [];
  acumuladas.forEach((fatia, i) => {
    let corte = Math.floor((total * fatia * 2 + soma) / (2 * soma)); // round half up, só com inteiros
    if (total >= 4) {
      corte = Math.max(corte, i + 1, i > 0 ? cortes[i - 1] + 1 : 0);
      corte = Math.min(corte, total - (3 - i));
    }
    cortes.push(Math.min(Math.max(corte, 0), total));
  });
  return cortes as [number, number, number];
}

/** Divisão de quem ficou na posição `posicao` (1 = maior PI) entre `total` pilotos. */
export function divisaoPorPosicao(posicao: number, total: number, p: ParametrosPI = PARAMETROS_PADRAO): Divisao {
  const [ignicao, combustao, chama] = cortesDecil(total, p);
  if (posicao <= ignicao) return 'ignicao';
  if (posicao <= combustao) return 'combustao';
  if (posicao <= chama) return 'chama';
  return 'faisca';
}

export interface PilotoNoFechamento {
  pilotoId: string;
  pi: number;
  /** Competitivas corridas no turno (desempate a). */
  corridasNoTurno: number;
  /** Média de posição/participantes no turno; menor é melhor; null sem corrida no turno (desempate b). */
  resultadoMedio: number | null;
  /** Quando chegou ao PI atual, em ms (desempate c: quem chegou antes fica na frente). */
  piDesde: number;
}

export interface ClassificacaoTurno {
  pilotoId: string;
  posicao: number;
  total: number;
  /** 1 a 10. */
  decil: number;
  /** "Top X%": a posição em percentual, arredondada para cima. */
  percentual: number;
  divisao: Divisao;
}

/** Ordem do fechamento: PI, mais corridas no turno, melhor resultado médio, quem chegou antes ao PI. */
export function ordenarFechamento(pilotos: PilotoNoFechamento[]): PilotoNoFechamento[] {
  return [...pilotos].sort((a, b) =>
    b.pi - a.pi
    || b.corridasNoTurno - a.corridasNoTurno
    || (a.resultadoMedio ?? Infinity) - (b.resultadoMedio ?? Infinity)
    || a.piDesde - b.piDesde
    || (a.pilotoId < b.pilotoId ? -1 : a.pilotoId > b.pilotoId ? 1 : 0));
}

/** Fechamento do turno: só quem está no ranking entra; quem está fora fica sem divisão. */
export function divisoesPorDecil(pilotos: PilotoNoFechamento[], p: ParametrosPI = PARAMETROS_PADRAO): ClassificacaoTurno[] {
  const total = pilotos.length;
  return ordenarFechamento(pilotos).map((x, i) => ({
    pilotoId: x.pilotoId,
    posicao: i + 1,
    total,
    decil: Math.ceil(((i + 1) * 10) / total),
    percentual: Math.ceil(((i + 1) * 100) / total),
    divisao: divisaoPorPosicao(i + 1, total, p),
  }));
}
