/**
 * Pistas: reconhece o nome digitado no lobby (sem diferenciar acentos e maiúsculas)
 * e dá a chave usada pelo traçado (tracados.ts), pela foto (public/pistas/<chave>.webp)
 * e pelo fundo desenhado (seção 25 da especificação).
 */
import { escolhaDoNome, escolhaProvavel, nomeCurtoDaEscolha } from './catalogoPistas';

export type ChavePista =
  | 'interlagos' | 'monza' | 'spa' | 'nurburgring_gp' | 'nordschleife' | 'brands_hatch' | 'catalunya'
  | 'gilles_villeneuve' | 'daytona' | 'fuji' | 'red_bull_ring' | 'suzuka' | 'tsukuba' | 'watkins_glen'
  | 'laguna_seca' | 'willow_springs' | 'road_atlanta' | 'autopolis' | 'le_mans' | 'mount_panorama'
  | 'kyoto' | 'dragon_trail' | 'deep_forest' | 'trial_mountain' | 'blue_moon'
  | 'yas_marina' | 'imola' | 'sardegna' | 'sainte_croix' | 'grand_valley' | 'sugo'
  // Circuitos do F1 25 que o GT7 não tem (seção 62).
  | 'albert_park' | 'shanghai' | 'bahrain' | 'jeddah' | 'miami' | 'monaco' | 'silverstone' | 'hungaroring'
  | 'zandvoort' | 'baku' | 'marina_bay' | 'cota' | 'hermanos_rodriguez' | 'las_vegas' | 'lusail';

/** Palavras do nome, sem acento e minúsculas. */
export function palavras(texto: string): string[] {
  return texto.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().split(/[^a-z0-9]+/).filter(Boolean);
}

/**
 * Nome digitado → chave da pista (null se não reconhecer).
 * O banco tem a mesma regra em `pista_chave` (Agenda, seção 59): mudou aqui, muda lá (migration nova).
 * Exceção: os circuitos só do F1 25 (seção 62) não estão no banco; lá ficam sem chave e sem volta de
 * referência, como antes. O traçado invertido do F1 25 usa a chave da pista (mesma foto e mesmo desenho).
 */
export function chaveDaPista(pista: string): ChavePista | null {
  const p = palavras(pista);
  const junto = p.join('');
  const tem = (t: string) => junto.includes(t);
  if (p.includes('interlagos') || tem('josecarlospace')) return 'interlagos';
  if (p.includes('monza')) return 'monza';
  if (p.includes('spa') || tem('francorchamps')) return 'spa';
  // Nürburgring sem mais nada, ou GP; a Nordschleife (e a 24h) é outro traçado.
  if (tem('nurburgring') || tem('nordschleife')) return tem('nordschleife') || tem('24h') ? 'nordschleife' : 'nurburgring_gp';
  if (tem('brandshatch')) return 'brands_hatch';
  if (tem('catalunya') || p.includes('barcelona')) return 'catalunya';
  if (tem('gillesvilleneuve') || p.includes('montreal')) return 'gilles_villeneuve';
  if (p.includes('daytona')) return 'daytona';
  if (p.includes('fuji')) return 'fuji';
  if (tem('redbullring') || p.includes('spielberg')) return 'red_bull_ring';
  if (p.includes('suzuka')) return 'suzuka';
  if (p.includes('tsukuba')) return 'tsukuba';
  if (tem('watkinsglen')) return 'watkins_glen';
  if (tem('lagunaseca')) return 'laguna_seca';
  if (tem('willowsprings')) return 'willow_springs';
  if (tem('roadatlanta')) return 'road_atlanta';
  if (p.includes('autopolis')) return 'autopolis';
  if (p.includes('sarthe') || tem('lemans')) return 'le_mans';
  if (p.includes('panorama') || p.includes('bathurst')) return 'mount_panorama';
  if (p.includes('kyoto')) return 'kyoto';
  if (tem('dragontrail')) return 'dragon_trail';
  if (tem('deepforest')) return 'deep_forest';
  if (tem('trialmountain')) return 'trial_mountain';
  if (tem('bluemoon')) return 'blue_moon';
  if (p.includes('yas') || tem('abudhabi')) return 'yas_marina';
  if (p.includes('imola') || tem('enzoedinoferrari')) return 'imola';
  if (p.includes('sardegna') || p.includes('sardenha')) return 'sardegna';
  if (tem('saintecroix') || tem('stcroix')) return 'sainte_croix';
  if (tem('grandvalley') || tem('granvalley')) return 'grand_valley';
  if (p.includes('sugo')) return 'sugo';
  if (tem('albertpark') || p.includes('melbourne')) return 'albert_park';
  if (p.includes('shanghai') || p.includes('xangai')) return 'shanghai';
  if (p.includes('bahrain') || p.includes('bahrein') || p.includes('sakhir')) return 'bahrain';
  if (p.includes('jeddah') || p.includes('jedda')) return 'jeddah';
  if (p.includes('miami')) return 'miami';
  if (p.includes('monaco') || tem('montecarlo')) return 'monaco';
  if (p.includes('silverstone')) return 'silverstone';
  if (p.includes('hungaroring')) return 'hungaroring';
  if (p.includes('zandvoort')) return 'zandvoort';
  if (p.includes('baku')) return 'baku';
  if (tem('marinabay') || p.includes('singapura') || p.includes('singapore')) return 'marina_bay';
  if (tem('circuitoftheamericas') || p.includes('cota') || p.includes('austin')) return 'cota';
  if (tem('hermanosrodriguez')) return 'hermanos_rodriguez';
  if (tem('lasvegas')) return 'las_vegas';
  if (p.includes('lusail') || p.includes('losail') || p.includes('catar') || p.includes('qatar')) return 'lusail';
  return null;
}

/** Traçado invertido do F1 25 ("Silverstone invertida"): mesma pista, sentido contrário. */
const ehInvertida = (pista: string) => palavras(pista).some((w) => w === 'invertida' || w === 'reverse');

/** Nome curto para os cartões. */
export const NOME_CURTO: Record<ChavePista, string> = {
  interlagos: 'Interlagos', monza: 'Monza', spa: 'Spa-Francorchamps', nurburgring_gp: 'Nürburgring GP',
  nordschleife: 'Nordschleife', brands_hatch: 'Brands Hatch', catalunya: 'Barcelona-Catalunya',
  gilles_villeneuve: 'Gilles-Villeneuve', daytona: 'Daytona', fuji: 'Fuji', red_bull_ring: 'Red Bull Ring',
  suzuka: 'Suzuka', tsukuba: 'Tsukuba', watkins_glen: 'Watkins Glen', laguna_seca: 'Laguna Seca',
  willow_springs: 'Willow Springs', road_atlanta: 'Road Atlanta', autopolis: 'Autopolis', le_mans: 'Le Mans',
  mount_panorama: 'Mount Panorama', kyoto: 'Kyoto Driving Park', dragon_trail: 'Dragon Trail',
  deep_forest: 'Deep Forest', trial_mountain: 'Trial Mountain', blue_moon: 'Blue Moon Bay',
  yas_marina: 'Yas Marina', imola: 'Imola', sardegna: 'Sardegna', sainte_croix: 'Sainte-Croix', grand_valley: 'Grand Valley',
  sugo: 'SUGO',
  albert_park: 'Albert Park', shanghai: 'Xangai', bahrain: 'Bahrein', jeddah: 'Jeddah', miami: 'Miami',
  monaco: 'Mônaco', silverstone: 'Silverstone', hungaroring: 'Hungaroring', zandvoort: 'Zandvoort', baku: 'Baku',
  marina_bay: 'Marina Bay', cota: 'Circuit of the Americas', hermanos_rodriguez: 'Hermanos Rodríguez',
  las_vegas: 'Las Vegas', lusail: 'Lusail',
};

/**
 * Nome curto da pista do lobby (ou o próprio nome, se não reconhecer); o invertido leva o "invertida".
 * Nome do catálogo (seção 66), ou digitado com o traçado reconhecível: leva o traçado ("Nürburgring · 24h").
 */
export function nomeCurtoDaPista(pista: string): string {
  const escolha = escolhaProvavel(pista);
  if (escolha && (escolhaDoNome(pista) || escolha.deduzido)) return nomeCurtoDaEscolha(escolha);
  const chave = chaveDaPista(pista);
  if (!chave) return pista;
  return ehInvertida(pista) ? `${NOME_CURTO[chave]} invertida` : NOME_CURTO[chave];
}

/**
 * Foto da pista, processada para 1000×400 em public/pistas/: livre (Wikimedia Commons) ou,
 * nas pistas originais do GT7, imagem ilustrativa gerada por IA (sem nada do jogo).
 */
export interface FotoPista {
  arquivo: string;
  autor: string;
  licenca: string;
  /** Página do arquivo no Commons (vazio na imagem de IA). */
  fonte: string;
  /** Imagem ilustrativa gerada por IA (pista original do GT7). */
  ia?: boolean;
}

/** Fotos aprovadas (créditos também em docs/creditos-pistas.md). Pista sem foto usa o fundo desenhado. */
export const FOTOS: Partial<Record<ChavePista, FotoPista>> = {
  interlagos: { arquivo: 'interlagos.webp', autor: 'ProtoplasmaKid', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Vista_a%C3%A9rea_del_Aut%C3%B3dromo_Jos%C3%A9_Carlos_Pace_03.jpg' },
  brands_hatch: { arquivo: 'brands_hatch.webp', autor: 'TCExplorer', licenca: 'CC BY-SA 2.0', fonte: 'https://commons.wikimedia.org/wiki/File:Brands_Hatch_Indy_circuit_from_above_-_geograph.org.uk_-_7773314.jpg' },
  catalunya: { arquivo: 'catalunya.webp', autor: 'Wilnel José Verdú Guerrero', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Curvas_1-6_de_Circuit_de_Barcelona-Catalunya_Montmel%C3%B3_(2023).jpg' },
  spa: { arquivo: 'spa.webp', autor: 'Nathanael Majoros', licenca: 'CC BY-SA 2.0', fonte: 'https://commons.wikimedia.org/wiki/File:Spa-Francorchamps_overview.jpg' },
  monza: { arquivo: 'monza.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Autodromo_Nazionale_Monza,_April_22,_2018_SkySat_(cropped).jpg' },
  fuji: { arquivo: 'fuji.webp', autor: '国土地理院 (GSI, Japão)', licenca: 'CC BY 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Fuji_Speedway_Aerial_photograph_2007.jpg' },
  nurburgring_gp: { arquivo: 'nurburgring.webp', autor: 'Wolkenkratzer', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:N%C3%BCrburgring_111x.jpg' },
  red_bull_ring: { arquivo: 'red_bull_ring.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Red_Bull_Ring,_April_18,_2018_SkySat.jpg' },
  suzuka: { arquivo: 'suzuka.webp', autor: '国土交通省 (MLIT, Japão)', licenca: 'Atribuição', fonte: 'https://commons.wikimedia.org/wiki/File:Suzuka_Circuit_Aerial_photograph_1987.jpg' },
  tsukuba: { arquivo: 'tsukuba.webp', autor: '国土交通省 (MLIT, Japão)', licenca: 'Atribuição', fonte: 'https://commons.wikimedia.org/wiki/File:Tsukuba_Circuit_Aerial_photograph.2021.jpg' },
  laguna_seca: { arquivo: 'laguna_seca.webp', autor: '菅野崇 (Takashi Kanno)', licenca: 'CC BY-SA 3.0', fonte: 'https://commons.wikimedia.org/wiki/File:Laguna_Seca%27s_Corkscrew_-_2014_(2).jpg' },
  road_atlanta: { arquivo: 'road_atlanta.webp', autor: 'formulanone', licenca: 'CC BY-SA 2.0', fonte: 'https://commons.wikimedia.org/wiki/File:Road_Atlanta_Aerial_-_September_2016_(44744697301).jpg' },
  le_mans: { arquivo: 'le_mans.webp', autor: 'Mike Roberts', licenca: 'CC BY-SA 2.0', fonte: 'https://commons.wikimedia.org/wiki/File:Le_Mans_From_Above.jpg' },
  daytona: { arquivo: 'daytona.webp', autor: 'ImperialAssassin', licenca: 'Domínio público', fonte: 'https://commons.wikimedia.org/wiki/File:Daytona.jpg' },
  gilles_villeneuve: { arquivo: 'gilles_villeneuve.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Circuit_Gilles-Villeneuve,_May_29,_2018_SkySat_(cropped).jpg' },
  watkins_glen: { arquivo: 'watkins_glen.webp', autor: 'Cyberwolf', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:2025_Watkins_glen_imsa_race_turn_1_gtd.jpg' },
  autopolis: { arquivo: 'autopolis.webp', autor: 'Bobo12345', licenca: 'Domínio público', fonte: 'https://commons.wikimedia.org/wiki/File:Autopolis_racing_circuit_(Kamitsue,_Oita,_Japan).JPG' },
  willow_springs: { arquivo: 'willow_springs.webp', autor: 'Mrsacabral', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:WillowSprings2018.jpg' },
  kyoto: { arquivo: 'kyoto.webp', autor: 'Racing Ignition', licenca: 'Imagem gerada por IA', fonte: '', ia: true },
  dragon_trail: { arquivo: 'dragon_trail.webp', autor: 'Racing Ignition', licenca: 'Imagem gerada por IA', fonte: '', ia: true },
  trial_mountain: { arquivo: 'trial_mountain.webp', autor: 'Racing Ignition', licenca: 'Imagem gerada por IA', fonte: '', ia: true },
  deep_forest: { arquivo: 'deep_forest.webp', autor: 'Racing Ignition', licenca: 'Imagem gerada por IA', fonte: '', ia: true },
  blue_moon: { arquivo: 'blue_moon.webp', autor: 'Racing Ignition', licenca: 'Imagem gerada por IA', fonte: '', ia: true },
  yas_marina: { arquivo: 'yas_marina.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Yas_Marina_Circuit,_October_12,_2018_SkySat_(cropped).jpg' },
  imola: { arquivo: 'imola.webp', autor: 'Marpol', licenca: 'Domínio público', fonte: 'https://commons.wikimedia.org/wiki/File:Autodromo_aerea_poster.jpg' },
  sardegna: { arquivo: 'sardegna.webp', autor: 'Racing Ignition', licenca: 'Imagem gerada por IA', fonte: '', ia: true },
  sainte_croix: { arquivo: 'sainte_croix.webp', autor: 'Racing Ignition', licenca: 'Imagem gerada por IA', fonte: '', ia: true },
  grand_valley: { arquivo: 'grand_valley.webp', autor: 'Racing Ignition', licenca: 'Imagem gerada por IA', fonte: '', ia: true },
  mount_panorama: { arquivo: 'mount_panorama.webp', autor: 'Whats new?', licenca: 'Domínio público', fonte: 'https://commons.wikimedia.org/wiki/File:Mount_Panorama.JPG' },
  sugo: { arquivo: 'sugo.webp', autor: 'redlegsfan21', licenca: 'CC BY-SA 2.0', fonte: 'https://commons.wikimedia.org/wiki/File:Sportsland_SUGO_(27169582042).jpg' },
  // Circuitos do F1 25 que o GT7 não tem (seção 62), desde 27/10/2026.
  albert_park: { arquivo: 'albert_park.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Melbourne_Grand_Prix_Circuit,_March_22,_2018_SkySat_(cropped).jpg' },
  shanghai: { arquivo: 'shanghai.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Shanghai_International_Circuit,_April_7,_2018_SkySat.jpg' },
  bahrain: { arquivo: 'bahrain.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Bahrain_International_Circuit,_November_2,_2017_SkySat_(cropped).jpg' },
  jeddah: { arquivo: 'jeddah.webp', autor: 'GéoFr11', licenca: 'CC0', fonte: 'https://commons.wikimedia.org/wiki/File:Jeddah_Corniche_Circuit_viewed_from_above.png' },
  miami: { arquivo: 'miami.webp', autor: 'Bassfish22', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Miami_Grand_Prix_startfinish.jpg' },
  monaco: { arquivo: 'monaco.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Circuit_de_Monaco,_April_1,_2018_SkySat_(cropped).jpg' },
  silverstone: { arquivo: 'silverstone.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Silverstone_Circuit,_July_2,_2018_SkySat_(cropped).jpg' },
  hungaroring: { arquivo: 'hungaroring.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Hungaroring,_April_28,_2018_SkySat_(cropped).jpg' },
  zandvoort: { arquivo: 'zandvoort.webp', autor: 'dronepicr', licenca: 'CC BY 2.0', fonte: 'https://commons.wikimedia.org/wiki/File:Aerial_view_of_Motorsport_race_track_Circuit_Zandvoort_Formula_one_(40889997713).jpg' },
  baku: { arquivo: 'baku.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Baku_City_Circuit,_April_9,_2018_SkySat.jpg' },
  marina_bay: { arquivo: 'marina_bay.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Marina_Bay_Street_Circuit,_May_8,_2018_SkySat_(cropped).jpg' },
  cota: { arquivo: 'cota.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Circuit_of_the_Americas,_April_22,_2018_SkySat_(cropped2).jpg' },
  hermanos_rodriguez: { arquivo: 'hermanos_rodriguez.webp', autor: 'Planet Labs, Inc.', licenca: 'CC BY-SA 4.0', fonte: 'https://commons.wikimedia.org/wiki/File:Aut%C3%B3dromo_Hermanos_Rodr%C3%ADguez,_June_4,_2018_SkySat_(cropped).jpg' },
  las_vegas: { arquivo: 'las_vegas.webp', autor: 'Tomás Del Coro', licenca: 'CC BY-SA 2.0', fonte: 'https://commons.wikimedia.org/wiki/File:Bellagio_Fountain_Club_(2023).jpg' },
  lusail: { arquivo: 'lusail.webp', autor: 'daly3d (Doha, Catar)', licenca: 'CC BY 2.0', fonte: 'https://commons.wikimedia.org/wiki/File:Qatar_MotoGP_2010.jpg' },
};

/** A Nordschleife usa a foto do Nürburgring quando não tiver a própria. */
const FOTO_ALTERNATIVA: Partial<Record<ChavePista, ChavePista>> = { nordschleife: 'nurburgring_gp' };

export function fotoDaPista(pista: string): FotoPista | null {
  const chave = chaveDaPista(pista);
  if (!chave) return null;
  const alt = FOTO_ALTERNATIVA[chave];
  return FOTOS[chave] ?? (alt ? FOTOS[alt] : undefined) ?? null;
}

/** Crédito curto para o title e a linha "Foto: autor, licença". */
export const creditoFoto = (f: FotoPista) => (f.ia ? 'imagem ilustrativa gerada por IA' : `${f.autor}, ${f.licenca} (Wikimedia Commons)`);

/**
 * Fundo desenhado: três cores (brilho, meio, sombra) de um degradê por pista, no clima
 * de cada lugar. Padrão: as cores da marca.
 */
export const PALETA_PADRAO: [string, string, string] = ['#d9731a', '#5a2a0c', '#17110c'];
export const PALETAS: Partial<Record<ChavePista, [string, string, string]>> = {
  interlagos: ['#d9a35c', '#7a4a1f', '#1d140c'],
  monza: ['#c9c3a3', '#5d6b45', '#161a10'],
  spa: ['#6f8a5a', '#2a3a24', '#12160f'],
  nurburgring_gp: ['#8aa0a8', '#3b4d55', '#12181b'],
  nordschleife: ['#6f8f5f', '#2d4228', '#101710'],
  brands_hatch: ['#8fae7a', '#3d5a33', '#121a10'],
  catalunya: ['#e0b878', '#8a5a2e', '#1e140c'],
  gilles_villeneuve: ['#86b6d8', '#36597a', '#111a24'],
  daytona: ['#7fc6e6', '#2f6a8a', '#0f1a22'],
  fuji: ['#a9c4e0', '#4a6382', '#141b26'],
  red_bull_ring: ['#9cc28a', '#46663c', '#131c11'],
  suzuka: ['#8fb3d9', '#3a5576', '#141c27'],
  tsukuba: ['#b8c98a', '#5b6b3a', '#181c10'],
  watkins_glen: ['#c7a36a', '#6b5130', '#1b140c'],
  laguna_seca: ['#e3c27e', '#8a6a34', '#1e170c'],
  willow_springs: ['#e6b27a', '#9a5a32', '#21140c'],
  road_atlanta: ['#d0a070', '#7a4e2a', '#1d130b'],
  autopolis: ['#9ab8a0', '#405e48', '#111a14'],
  le_mans: ['#a6b4c8', '#4c5a70', '#13171e'],
  mount_panorama: ['#e0a86a', '#7a5226', '#1e140a'],
  kyoto: ['#a9b8a4', '#4b5a4f', '#141a17'],
  dragon_trail: ['#f0c27a', '#6e5844', '#1a1510'],
  deep_forest: ['#7fb07a', '#2f5a33', '#0e170f'],
  trial_mountain: ['#8fb6c8', '#2f5a3c', '#0f1812'],
  blue_moon: ['#7fa8e6', '#2b4a86', '#0e1524'],
  yas_marina: ['#7fc4d6', '#8a6a44', '#17140f'],
  imola: ['#9cc07a', '#4a6a34', '#131a0f'],
  sardegna: ['#e6b070', '#8a5a30', '#1e140c'],
  sainte_croix: ['#7fc8c0', '#6a6a34', '#12180f'],
  grand_valley: ['#8fb8d0', '#3f6a44', '#0f1712'],
  sugo: ['#9fc49a', '#3e6440', '#101810'],
  albert_park: ['#8fc0a0', '#3f6a50', '#111a14'],
  shanghai: ['#b8c0c8', '#55606a', '#14171a'],
  bahrain: ['#e6c58a', '#8a6a3a', '#1e170d'],
  jeddah: ['#7fc8d8', '#4a6a7a', '#10181c'],
  miami: ['#7fd0d8', '#2f6a7a', '#0f1a1e'],
  monaco: ['#7fb0e0', '#2f5a8a', '#0f1522'],
  silverstone: ['#9cb88a', '#4a5e3e', '#131a10'],
  hungaroring: ['#c8c08a', '#6a6a3a', '#181a0f'],
  zandvoort: ['#d8d0a0', '#7a8a5a', '#161a10'],
  baku: ['#d8b88a', '#6a5a4a', '#1a1510'],
  marina_bay: ['#8a9ae0', '#3a3f7a', '#0f1024'],
  cota: ['#c8b07a', '#6a5a34', '#1a150c'],
  hermanos_rodriguez: ['#e0a07a', '#7a4a3a', '#1e120e'],
  las_vegas: ['#c08ae0', '#5a2f7a', '#140f22'],
  lusail: ['#e0c88a', '#5a4a6a', '#14101c'],
};

export function paletaDaPista(pista: string): [string, string, string] {
  const chave = chaveDaPista(pista);
  return (chave && PALETAS[chave]) || PALETA_PADRAO;
}
