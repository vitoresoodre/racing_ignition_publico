/**
 * Catálogo das pistas e dos traçados de cada uma (seção 66 da especificação): o Criar lobby
 * escolhe numa lista (pista → traçado, com a chavinha do sentido reverso) em vez de digitar,
 * e cada traçado mostra o seu desenho. O que vai para `lobby.pista` é o nome montado aqui
 * ("Nürburgring · 24h", "Kyoto Driving Park · Miyabi · reverso"); "Outra pista" continua
 * gravando o texto digitado.
 *
 * Os nomes montados seguem reconhecidos por `chaveDaPista` (foto, fundo) e por `pista_chave`
 * no banco (volta de referência da Agenda), então nada no banco muda.
 *
 * Traçado sem desenho próprio (`desenho: null`) mostra o desenho neutro, nunca o de outro
 * traçado da mesma pista. O sentido reverso usa o mesmo desenho.
 */
import { chaveDaPista, palavras, type ChavePista } from './pistas';
import { TRACADOS } from './tracados';

export type JogoPista = 'gt7' | 'f1';

export interface TracadoCatalogo {
  id: string;
  /** Nome do traçado, como vai no nome gravado ("24h", "Infield A"). */
  nome: string;
  /** Chave em TRACADOS; null = ainda sem desenho (mostra o neutro). */
  desenho: string | null;
  /** Tem o sentido reverso no jogo. */
  reverso?: boolean;
  /**
   * Como reconhecer este traçado num nome digitado (lobbies antigos e "Outra pista"): pedaço do
   * nome junto, sem acento e minúsculo ("trioval"); "=a" é uma palavra inteira; "x&y", os dois.
   */
  apelidos?: string[];
}

export interface PistaCatalogo {
  id: string;
  jogo: JogoPista;
  /** Nome completo (o gravado quando a pista tem um traçado só). */
  nome: string;
  /** Nome curto dos cartões. */
  curto: string;
  /** Chave da foto/fundo (pistas.ts), quando há. */
  chave: ChavePista | null;
  /** O primeiro é o principal: é o usado quando o nome digitado não diz qual. */
  tracados: TracadoCatalogo[];
  /** F1 25: nome gravado do traçado invertido (o que já se usava antes do catálogo). */
  nomeReverso?: string;
}

const t = (id: string, nome: string, desenho: string | null, extra: Partial<TracadoCatalogo> = {}): TracadoCatalogo =>
  ({ id, nome, desenho, ...extra });
const unico = (desenho: string | null, reverso = false) => [t('unico', '', desenho, { reverso })];

/**
 * Pistas do GT7 (lista montada pelo Claude, a conferir no jogo pelo Vitor; o que faltar entra por
 * "Outra pista" até ser acrescentado aqui). Terra e neve ficaram de fora.
 */
const GT7: Omit<PistaCatalogo, 'jogo'>[] = [
  { id: 'alsace', nome: 'Alsace', curto: 'Alsace', chave: null, tracados: [
    t('village', 'Village', 'alsace_village', { reverso: true, apelidos: ['village', 'vila'] }),
    t('test', 'Test Course', 'alsace_test', { reverso: true, apelidos: ['test', 'teste'] })] },
  { id: 'autopolis', nome: 'Autopolis International Racing Course', curto: 'Autopolis', chave: 'autopolis', tracados: [
    t('completo', 'Completo', 'autopolis'),
    t('curto', 'Curto', 'autopolis_curto', { apelidos: ['curto', 'curta', 'short'] })] },
  { id: 'interlagos', nome: 'Autodromo de Interlagos', curto: 'Interlagos', chave: 'interlagos', tracados: unico('interlagos') },
  { id: 'monza', nome: 'Autodromo Nazionale Monza', curto: 'Monza', chave: 'monza', tracados: [
    t('completo', 'Completo', 'monza'),
    t('sem_chicane', 'Sem chicane', 'monza_sem_chicane', { apelidos: ['semchicane', 'nochicane'] })] },
  { id: 'blue_moon', nome: 'Blue Moon Bay Speedway', curto: 'Blue Moon Bay', chave: 'blue_moon', tracados: [
    t('oval', 'Oval', 'blue_moon', { reverso: true, apelidos: ['oval'] }),
    t('infield_a', 'Infield A', 'blue_moon_infield_a', { reverso: true, apelidos: ['infielda', 'infield&=a'] }),
    t('infield_b', 'Infield B', 'blue_moon_infield_b', { reverso: true, apelidos: ['infieldb', 'infield&=b'] })] },
  { id: 'brands_hatch', nome: 'Brands Hatch', curto: 'Brands Hatch', chave: 'brands_hatch', tracados: [
    t('gp', 'Grand Prix', 'brands_hatch', { apelidos: ['grandprix', '=gp'] }),
    t('indy', 'Indy', 'brands_hatch_indy', { apelidos: ['indy'] })] },
  { id: 'catalunya', nome: 'Circuit de Barcelona-Catalunya', curto: 'Barcelona-Catalunya', chave: 'catalunya', tracados: [
    t('gp', 'GP', 'catalunya'),
    t('gp_sem_chicane', 'GP sem chicane', 'catalunya_sem_chicane', { apelidos: ['semchicane', 'nochicane'] }),
    t('nacional', 'Nacional', 'catalunya_nacional', { apelidos: ['nacional', 'national'] })] },
  { id: 'le_mans', nome: 'Circuit de la Sarthe', curto: 'Le Mans', chave: 'le_mans', tracados: [
    t('completo', 'Completo', 'le_mans'),
    // O desenho é simplificado (as chicanes da reta não aparecem): serve aos dois.
    t('sem_chicanes', 'Sem chicanes', 'le_mans', { apelidos: ['semchicane', 'nochicane'] })] },
  { id: 'sainte_croix', nome: 'Circuit de Sainte-Croix', curto: 'Sainte-Croix', chave: 'sainte_croix', tracados: [
    t('a', 'A', 'sainte_croix', { reverso: true, apelidos: ['=a'] }),
    t('b', 'B', 'sainte_croix_b', { reverso: true, apelidos: ['=b'] }),
    t('c', 'C', 'sainte_croix_c', { reverso: true, apelidos: ['=c'] })] },
  { id: 'spa', nome: 'Circuit de Spa-Francorchamps', curto: 'Spa-Francorchamps', chave: 'spa', tracados: [
    t('completo', 'Completo', 'spa'),
    // O traçado 24h de Spa é o mesmo circuito (muda o box e a largada): o mesmo desenho.
    t('24h', '24h', 'spa', { apelidos: ['24h', '24horas', 'resistencia'] })] },
  { id: 'gilles_villeneuve', nome: 'Circuit Gilles-Villeneuve', curto: 'Gilles-Villeneuve', chave: 'gilles_villeneuve', tracados: unico('gilles_villeneuve') },
  { id: 'daytona', nome: 'Daytona International Speedway', curto: 'Daytona', chave: 'daytona', tracados: [
    t('misto', 'Misto', 'daytona', { apelidos: ['roadcourse', 'misto'] }),
    t('tri_oval', 'Tri-Oval', 'daytona_oval', { apelidos: ['oval'] })] },
  { id: 'deep_forest', nome: 'Deep Forest Raceway', curto: 'Deep Forest', chave: 'deep_forest', tracados: unico('deep_forest', true) },
  { id: 'dragon_trail', nome: 'Dragon Trail', curto: 'Dragon Trail', chave: 'dragon_trail', tracados: [
    t('seaside', 'Seaside', 'dragon_trail', { reverso: true, apelidos: ['seaside'] }),
    t('gardens', 'Gardens', 'dragon_trail_gardens', { reverso: true, apelidos: ['gardens', 'jardins'] })] },
  { id: 'fuji', nome: 'Fuji International Speedway', curto: 'Fuji', chave: 'fuji', tracados: [
    t('completo', 'Completo', 'fuji'),
    t('curto', 'Curto', 'fuji_curto', { apelidos: ['curto', 'curta', 'short'] })] },
  { id: 'goodwood', nome: 'Goodwood Motor Circuit', curto: 'Goodwood', chave: null, tracados: unico('goodwood') },
  { id: 'grand_valley', nome: 'Grand Valley', curto: 'Grand Valley', chave: 'grand_valley', tracados: [
    t('highway', 'Highway 1', 'grand_valley', { reverso: true, apelidos: ['highway'] }),
    t('south', 'South', 'grand_valley_south', { reverso: true, apelidos: ['south', '=sul'] })] },
  { id: 'high_speed_ring', nome: 'High Speed Ring', curto: 'High Speed Ring', chave: null, tracados: unico('high_speed_ring', true) },
  { id: 'kyoto', nome: 'Kyoto Driving Park', curto: 'Kyoto', chave: 'kyoto', tracados: [
    t('yamagiwa_miyabi', 'Yamagiwa + Miyabi', 'kyoto', { reverso: true, apelidos: ['yamag&miyabi'] }),
    t('yamagiwa', 'Yamagiwa', 'kyoto_yamagiwa', { reverso: true, apelidos: ['yamag'] }),
    t('miyabi', 'Miyabi', 'kyoto_miyabi', { reverso: true, apelidos: ['miyabi'] })] },
  { id: 'lago_maggiore', nome: 'Lago Maggiore', curto: 'Lago Maggiore', chave: null, tracados: [
    t('full', 'Full Course', 'lago_maggiore', { reverso: true, apelidos: ['fullcourse', 'completo', '=gp'] }),
    t('centre', 'Centre', 'lago_maggiore_centre', { reverso: true, apelidos: ['centre', 'centro'] }),
    t('east', 'East', 'lago_maggiore_east', { reverso: true, apelidos: ['east', 'leste'] }),
    t('east_end', 'East End', null, { reverso: true, apelidos: ['east&end', 'leste&fim'] }),
    t('west', 'West', 'lago_maggiore_west', { reverso: true, apelidos: ['west', 'oeste'] }),
    t('west_end', 'West End', null, { reverso: true, apelidos: ['west&end', 'oeste&fim'] })] },
  { id: 'road_atlanta', nome: 'Michelin Raceway Road Atlanta', curto: 'Road Atlanta', chave: 'road_atlanta', tracados: unico('road_atlanta') },
  { id: 'mount_panorama', nome: 'Mount Panorama', curto: 'Mount Panorama', chave: 'mount_panorama', tracados: unico('mount_panorama') },
  { id: 'northern_isle', nome: 'Northern Isle Speedway', curto: 'Northern Isle', chave: null, tracados: unico('northern_isle') },
  { id: 'nurburgring', nome: 'Nürburgring', curto: 'Nürburgring', chave: 'nurburgring_gp', tracados: [
    t('gp', 'GP', 'nurburgring_gp', { apelidos: ['=gp'] }),
    t('nordschleife', 'Nordschleife', 'nordschleife', { apelidos: ['nordschleife'] }),
    t('24h', '24h', 'nurburgring_24h', { apelidos: ['24h', '24horas', 'resistencia'] }),
    t('endurance', 'Endurance', 'nurburgring_endurance', { apelidos: ['endurance'] }),
    t('sprint', 'Sprint', 'nurburgring_sprint', { apelidos: ['sprint'] }),
    // A Tourist é a Nordschleife de ponte a ponte: o desenho é praticamente o mesmo.
    t('tourist', 'Nordschleife Tourist', 'nordschleife', { apelidos: ['tourist', 'turista'] })] },
  { id: 'red_bull_ring', nome: 'Red Bull Ring', curto: 'Red Bull Ring', chave: 'red_bull_ring', tracados: [
    t('completo', 'Completo', 'red_bull_ring'),
    t('curto', 'Curto', 'red_bull_ring_curto', { apelidos: ['curto', 'curta', 'short'] })] },
  { id: 'sardegna', nome: 'Sardegna Road Track', curto: 'Sardegna', chave: 'sardegna', tracados: [
    t('a', 'A', 'sardegna', { reverso: true, apelidos: ['=a'] }),
    t('b', 'B', 'sardegna_b', { reverso: true, apelidos: ['=b'] }),
    t('c', 'C', 'sardegna_c', { reverso: true, apelidos: ['=c'] })] },
  { id: 'route_x', nome: 'Special Stage Route X', curto: 'Route X', chave: null, tracados: unico('route_x') },
  { id: 'sugo', nome: 'Sportsland SUGO', curto: 'SUGO', chave: 'sugo', tracados: unico('sugo') },
  { id: 'suzuka', nome: 'Suzuka Circuit', curto: 'Suzuka', chave: 'suzuka', tracados: [
    t('completo', 'Completo', 'suzuka'),
    t('east', 'East Course', 'suzuka_east', { apelidos: ['east', 'leste'] })] },
  { id: 'tokyo', nome: 'Tokyo Expressway', curto: 'Tokyo Expressway', chave: null, tracados: [
    t('central', 'Central', 'tokyo_central', { reverso: true, apelidos: ['central'] }),
    t('east', 'East', 'tokyo_east', { reverso: true, apelidos: ['east', 'leste'] }),
    t('south', 'South', 'tokyo_south', { reverso: true, apelidos: ['south', '=sul'] })] },
  { id: 'trial_mountain', nome: 'Trial Mountain Circuit', curto: 'Trial Mountain', chave: 'trial_mountain', tracados: unico('trial_mountain', true) },
  { id: 'tsukuba', nome: 'Tsukuba Circuit', curto: 'Tsukuba', chave: 'tsukuba', tracados: unico('tsukuba') },
  { id: 'watkins_glen', nome: 'Watkins Glen', curto: 'Watkins Glen', chave: 'watkins_glen', tracados: [
    t('long', 'Long Course', 'watkins_glen', { apelidos: ['long', 'longo'] }),
    t('short', 'Short Course', 'watkins_glen_short', { apelidos: ['short', 'curto', 'curta'] })] },
  { id: 'laguna_seca', nome: 'WeatherTech Raceway Laguna Seca', curto: 'Laguna Seca', chave: 'laguna_seca', tracados: unico('laguna_seca') },
  { id: 'willow_springs', nome: 'Willow Springs', curto: 'Willow Springs', chave: 'willow_springs', tracados: [
    t('big_willow', 'Big Willow', 'willow_springs', { apelidos: ['bigwillow'] }),
    t('streets', 'Streets of Willow Springs', 'willow_streets', { reverso: true, apelidos: ['streets', 'street'] }),
    t('horse_thief', 'Horse Thief Mile', 'willow_horse_thief', { reverso: true, apelidos: ['horsethief'] })] },
  { id: 'yas_marina', nome: 'Yas Marina Circuit', curto: 'Yas Marina', chave: 'yas_marina', tracados: unico('yas_marina') },
];

/** Circuitos do F1 25 (os nomes de antes do catálogo, para os lobbies já criados baterem). */
const F1: Omit<PistaCatalogo, 'jogo'>[] = [
  { id: 'albert_park', nome: 'Albert Park (Austrália)', curto: 'Albert Park', chave: 'albert_park', tracados: unico('albert_park') },
  { id: 'shanghai', nome: 'Shanghai International Circuit (China)', curto: 'Xangai', chave: 'shanghai', tracados: unico('shanghai') },
  { id: 'suzuka', nome: 'Suzuka Circuit (Japão)', curto: 'Suzuka', chave: 'suzuka', tracados: unico('suzuka') },
  { id: 'bahrain', nome: 'Bahrain International Circuit', curto: 'Bahrein', chave: 'bahrain', tracados: unico('bahrain') },
  { id: 'jeddah', nome: 'Jeddah Corniche Circuit (Arábia Saudita)', curto: 'Jeddah', chave: 'jeddah', tracados: unico('jeddah') },
  { id: 'miami', nome: 'Miami International Autodrome', curto: 'Miami', chave: 'miami', tracados: unico('miami') },
  { id: 'imola', nome: 'Imola (Emília-Romanha)', curto: 'Imola', chave: 'imola', tracados: unico('imola') },
  { id: 'monaco', nome: 'Circuit de Monaco', curto: 'Mônaco', chave: 'monaco', tracados: unico('monaco') },
  { id: 'catalunya', nome: 'Circuit de Barcelona-Catalunya (Espanha)', curto: 'Barcelona-Catalunya', chave: 'catalunya', tracados: unico('catalunya') },
  { id: 'gilles_villeneuve', nome: 'Circuit Gilles-Villeneuve (Canadá)', curto: 'Gilles-Villeneuve', chave: 'gilles_villeneuve', tracados: unico('gilles_villeneuve') },
  { id: 'red_bull_ring', nome: 'Red Bull Ring (Áustria)', curto: 'Red Bull Ring', chave: 'red_bull_ring', tracados: unico('red_bull_ring', true), nomeReverso: 'Red Bull Ring invertida' },
  { id: 'silverstone', nome: 'Silverstone Circuit (Grã-Bretanha)', curto: 'Silverstone', chave: 'silverstone', tracados: unico('silverstone', true), nomeReverso: 'Silverstone invertida' },
  { id: 'spa', nome: 'Circuit de Spa-Francorchamps (Bélgica)', curto: 'Spa-Francorchamps', chave: 'spa', tracados: unico('spa') },
  { id: 'hungaroring', nome: 'Hungaroring (Hungria)', curto: 'Hungaroring', chave: 'hungaroring', tracados: unico('hungaroring') },
  { id: 'zandvoort', nome: 'Circuit Zandvoort (Holanda)', curto: 'Zandvoort', chave: 'zandvoort', tracados: unico('zandvoort', true), nomeReverso: 'Zandvoort invertida' },
  { id: 'monza', nome: 'Autodromo Nazionale Monza (Itália)', curto: 'Monza', chave: 'monza', tracados: unico('monza') },
  { id: 'baku', nome: 'Baku City Circuit (Azerbaijão)', curto: 'Baku', chave: 'baku', tracados: unico('baku') },
  { id: 'marina_bay', nome: 'Marina Bay Street Circuit (Singapura)', curto: 'Marina Bay', chave: 'marina_bay', tracados: unico('marina_bay') },
  { id: 'cota', nome: 'Circuit of the Americas (Estados Unidos)', curto: 'Circuit of the Americas', chave: 'cota', tracados: unico('cota') },
  { id: 'hermanos_rodriguez', nome: 'Autódromo Hermanos Rodríguez (México)', curto: 'Hermanos Rodríguez', chave: 'hermanos_rodriguez', tracados: unico('hermanos_rodriguez') },
  { id: 'interlagos', nome: 'Autódromo de Interlagos (São Paulo)', curto: 'Interlagos', chave: 'interlagos', tracados: unico('interlagos') },
  { id: 'las_vegas', nome: 'Las Vegas Strip Circuit', curto: 'Las Vegas', chave: 'las_vegas', tracados: unico('las_vegas') },
  { id: 'lusail', nome: 'Lusail International Circuit (Catar)', curto: 'Lusail', chave: 'lusail', tracados: unico('lusail') },
  { id: 'yas_marina', nome: 'Yas Marina Circuit (Abu Dhabi)', curto: 'Yas Marina', chave: 'yas_marina', tracados: unico('yas_marina') },
];

export const CATALOGO: Record<JogoPista, PistaCatalogo[]> = {
  gt7: GT7.map((p) => ({ ...p, jogo: 'gt7' as const })),
  f1: F1.map((p) => ({ ...p, jogo: 'f1' as const })),
};

/** Uma escolha completa: pista, traçado e sentido. */
export interface EscolhaPista {
  pista: PistaCatalogo;
  tracado: TracadoCatalogo;
  reverso: boolean;
  /** Só em `escolhaProvavel`: o traçado veio do nome digitado (não é só o principal, por falta de pista). */
  deduzido?: boolean;
}

/** A pista tem mais de um traçado (o nome gravado leva o do traçado). */
export const temVariosTracados = (p: PistaCatalogo) => p.tracados.length > 1;
/** A pista tem o que escolher na segunda tela (traçado ou sentido). */
export const temEscolha = (p: PistaCatalogo) => temVariosTracados(p) || p.tracados.some((x) => x.reverso);

/** O nome que vai para `lobby.pista`. */
export function nomeDaEscolha({ pista, tracado, reverso }: EscolhaPista): string {
  const comReverso = reverso && !!tracado.reverso;
  if (comReverso && pista.nomeReverso) return pista.nomeReverso;
  const partes = [pista.nome];
  if (temVariosTracados(pista)) partes.push(tracado.nome);
  if (comReverso) partes.push('reverso');
  return partes.join(' · ');
}

/** Nome curto dos cartões: "Nürburgring · 24h", "Kyoto · Miyabi · reverso", "Silverstone invertida". */
export function nomeCurtoDaEscolha({ pista, tracado, reverso }: EscolhaPista): string {
  const comReverso = reverso && !!tracado.reverso;
  if (pista.jogo === 'f1') return comReverso ? `${pista.curto} invertida` : pista.curto;
  const partes = [pista.curto];
  if (temVariosTracados(pista)) partes.push(tracado.nome);
  if (comReverso) partes.push('reverso');
  return partes.join(' · ');
}

const normal = (s: string) => palavras(s).join(' ');

/**
 * Todos os nomes gravados possíveis, para achar a escolha de volta pelo texto do lobby. Montado na
 * primeira leitura (pistas.ts e este arquivo se importam: nada daqui roda na carga do módulo).
 */
let cacheNomes: Map<string, EscolhaPista> | null = null;
function peloNome(): Map<string, EscolhaPista> {
  if (cacheNomes) return cacheNomes;
  const mapa = new Map<string, EscolhaPista>();
  for (const jogo of ['gt7', 'f1'] as const) {
    for (const pista of CATALOGO[jogo]) {
      for (const tracado of pista.tracados) {
        for (const reverso of tracado.reverso ? [false, true] : [false]) {
          const e = { pista, tracado, reverso };
          const chave = normal(nomeDaEscolha(e));
          if (!mapa.has(chave)) mapa.set(chave, e);
        }
      }
    }
  }
  return (cacheNomes = mapa);
}

/** O texto do lobby é um nome do catálogo? Devolve a escolha (o nome só da pista vale como o traçado principal). */
export function escolhaDoNome(texto: string, jogo?: JogoPista): EscolhaPista | null {
  const n = normal(texto);
  if (!n) return null;
  const e = peloNome().get(n);
  if (e && (!jogo || e.pista.jogo === jogo)) return e;
  const pista = CATALOGO[jogo ?? 'gt7'].find((p) => normal(p.nome) === n);
  return pista ? { pista, tracado: pista.tracados[0], reverso: false } : null;
}

/** O apelido aparece no nome digitado? */
function bate(apelido: string, junto: string, ps: string[]): boolean {
  return apelido.split('&').every((a) => (a.startsWith('=') ? ps.includes(a.slice(1)) : junto.includes(a)));
}

const PALAVRAS_REVERSO = ['reverso', 'reversa', 'reverse', 'invertida', 'invertido'];

/**
 * Nome digitado (lobby antigo ou "Outra pista") → a escolha mais provável: a pista pela chave e o
 * traçado pelos apelidos; sem apelido, o traçado principal. Null se não reconhecer a pista.
 */
export function escolhaProvavel(texto: string): EscolhaPista | null {
  const exata = escolhaDoNome(texto);
  if (exata) return exata;
  const chave = chaveDaPista(texto);
  const ps = palavras(texto);
  const junto = ps.join('');
  // Pista sem chave de foto (Tokyo, Lago Maggiore, Alsace...): pelo nome curto dentro do texto.
  const pista = !chave
    ? CATALOGO.gt7.find((p) => !p.chave && junto.includes(palavras(p.curto).join('')))
    : chave === 'nordschleife'
      ? CATALOGO.gt7.find((p) => p.id === 'nurburgring')
      : CATALOGO.gt7.find((p) => p.chave === chave) ?? CATALOGO.f1.find((p) => p.chave === chave);
  if (!pista) return null;
  // Apelidos com mais de uma parte primeiro (Yamagiwa + Miyabi antes de Yamagiwa); no Nürburgring,
  // o 24h, a Tourist, o Endurance e o Sprint antes da Nordschleife (os nomes deles também a citam); o resto, na ordem.
  const ordem = (x: TracadoCatalogo) => (['24h', 'tourist', 'endurance', 'sprint'].includes(x.id) ? 0 : 1);
  const candidatos = pista.tracados.flatMap((x) => (x.apelidos ?? []).map((a) => ({ x, a })))
    .sort((a, b) => b.a.split('&').length - a.a.split('&').length || ordem(a.x) - ordem(b.x));
  const pelo = candidatos.find(({ a }) => bate(a, junto, ps))?.x
    ?? (chave === 'nordschleife' ? pista.tracados.find((x) => x.id === 'nordschleife') : undefined);
  const achado = pelo ?? pista.tracados[0];
  const reverso = !!achado.reverso && ps.some((w) => PALAVRAS_REVERSO.includes(w));
  return { pista, tracado: achado, reverso, deduzido: !!pelo };
}

/**
 * Chave do desenho em TRACADOS para o texto do lobby: o do traçado escolhido (null se ele ainda
 * não tem desenho); pista que o catálogo não conhece cai na chave da pista, como antes.
 */
export function desenhoDaPista(texto: string): string | null {
  const e = escolhaProvavel(texto);
  if (e) return e.tracado.desenho && TRACADOS[e.tracado.desenho] ? e.tracado.desenho : null;
  const chave = chaveDaPista(texto);
  return chave && TRACADOS[chave] ? chave : null;
}

/** Nomes do catálogo de um jogo, sem o reverso (listas simples, como a do campeonato). */
export function nomesDoCatalogo(jogo: JogoPista): string[] {
  return CATALOGO[jogo].flatMap((pista) => pista.tracados.map((tracado) => nomeDaEscolha({ pista, tracado, reverso: false })));
}

/** Busca na lista de pistas: pelo nome, pelo curto e pelos traçados, sem acento. */
export function buscarPistas(jogo: JogoPista, busca: string): PistaCatalogo[] {
  const q = palavras(busca).join('');
  if (!q) return CATALOGO[jogo];
  return CATALOGO[jogo].filter((p) =>
    [p.nome, p.curto, ...p.tracados.map((x) => x.nome)].some((s) => palavras(s).join('').includes(q)));
}
