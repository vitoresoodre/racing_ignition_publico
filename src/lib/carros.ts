import { EQUIPES_F1 } from './f1';

/**
 * Carros Gr.3 do GT7 (52, conforme a Gran Turismo Wiki em 27/08/2026; conferir no jogo a cada
 * atualização). Usados nos carros permitidos do Criar lobby e na escolha do carro da dupla
 * (seção 36 da especificação). Os nomes são gravados como estão aqui.
 */
export const CARROS_GR3: string[] = [
  'Alfa Romeo 4C Gr.3',
  "Aston Martin DBR9 GT1 '10",
  "Aston Martin V12 Vantage GT3 '12",
  "Audi R8 LMS '15",
  "Audi R8 LMS Evo '19",
  "BMW M3 GT '11",
  "BMW M6 GT3 Endurance Model '16",
  "BMW M6 GT3 Sprint Model '16",
  "BMW Z4 GT3 '11",
  'Chevrolet Corvette C7 Gr.3',
  'Citroën GT by Citroën Race Car (Gr.3)',
  "Dodge Viper SRT GT3-R '15",
  "Ferrari 296 GT3 '23",
  "Ferrari 458 Italia GT3 '13",
  'Ford GT LM Race Car Spec II',
  'Ford GT LM Spec II Test Car',
  "Ford GT Race Car '18",
  'Ford Mustang Gr.3',
  'Genesis X GR3',
  "Honda NSX GT500 '00",
  'Honda NSX Gr.3',
  'Hyundai Genesis Gr.3',
  'Jaguar F-type Gr.3',
  "Lamborghini Huracán GT3 '15",
  "Lexus RC F GT3 '17",
  "Lexus RC F GT3 prototype '16",
  'Mazda Atenza Gr.3',
  'Mazda RX-Vision GT3 Concept',
  'Mazda RX-Vision GT3 Concept Stealth Model',
  "McLaren 650S GT3 '15",
  "McLaren F1 GTR - BMW '95",
  "Mercedes-AMG GT3 '16",
  "Mercedes-AMG GT3 '20",
  "Mercedes-Benz SLS AMG GT3 '11",
  'Mitsubishi Lancer Evolution Final Edition Gr.3',
  "Nissan GT-R GT500 '99",
  "Nissan GT-R NISMO GT3 '13",
  "Nissan GT-R NISMO GT3 '18",
  "Nissan Skyline Super Silhouette Group 5 '84",
  'Peugeot RCZ Gr.3',
  'Peugeot Vision Gran Turismo (Gr.3)',
  "Porsche 911 GT3 R (992) '22",
  "Porsche 911 RSR (991) '17",
  "Renault Sport R.S.01 GT3 '16",
  "Subaru BRZ GT300 '21",
  'Subaru WRX Gr.3',
  'Suzuki Vision Gran Turismo (Gr.3 Version)',
  'Toyota FT-1 Vision Gran Turismo (Gr.3)',
  "Toyota GR Supra Racing Concept '18",
  "Toyota Supra GT500 '97",
  'Volkswagen Beetle Gr.3',
  'Volkswagen GTI Vision Gran Turismo (Gr.3)',
];

/** Lista de carros da categoria, quando o app tem (Gr.3; na F1, as equipes). */
export function carrosDaCategoria(categoria: string | null | undefined): string[] | null {
  // Na F1 (seção 62), o "carro" da dupla é a equipe.
  return categoria === 'Gr.3' ? CARROS_GR3 : categoria === 'F1' ? EQUIPES_F1 : null;
}

/** Limites dos carros permitidos e do PP máximo (os mesmos de `validar_configuracoes`, no banco). */
export const CARROS_PERMITIDOS_MAX = 100;
export const CARRO_MAX_CARACTERES = 80;
export const PP_MINIMO = 100;
export const PP_MAXIMO = 2000;

/**
 * Modelos digitados pelo host nas categorias sem lista no app (seção 41): um por linha,
 * sem espaços sobrando, linhas vazias nem repetição.
 */
export function modelosDigitados(texto: string): string[] {
  return [...new Set(texto.split('\n').map((l) => l.replace(/\s+/g, ' ').trim()).filter(Boolean))];
}

/** Marca do carro (primeira palavra; "Mercedes-AMG"/"Mercedes-Benz" viram "Mercedes"), para agrupar. */
export function marcaDoCarro(carro: string): string {
  const primeira = carro.split(' ')[0];
  return primeira.startsWith('Mercedes') ? 'Mercedes' : primeira;
}

/**
 * Carros que valem no lobby: a lista do host (`carros_permitidos`) ou, sem ela, todos da
 * categoria. null = carro livre (sem lista).
 */
export function carrosPermitidos(categoria: string | null | undefined, lista: string[] | undefined): string[] | null {
  if (lista?.length) return lista;
  return carrosDaCategoria(categoria);
}

/**
 * Competitiva com carro livre (seção 75): sem categoria, BoP sempre ligado e quatro limites
 * obrigatórios, que o host cobra na sala (acima/fora deles, DSQ no resultado). Os mesmos
 * limites de `carro_livre_conferir`, no banco.
 */
export interface CarroLivre {
  /** Peso mínimo do carro, em kg. */
  peso_min: number;
  /** PP máximo do carro. */
  pp_max: number;
  /** Potência máxima, em cv. */
  potencia_max: number;
  /** Período dos carros: ano do modelo, de/até (inclusive). */
  ano_de: number;
  ano_ate: number;
  /** Até 3 carros que o host sugere (seção 75.1); opcional. */
  sugestoes?: string[];
}
/** Os cinco números dos limites (sem as sugestões). */
export type ChaveLimite = Exclude<keyof CarroLivre, 'sugestoes'>;
export type TextosCarroLivre = Record<ChaveLimite, string>;
export const CARRO_LIVRE_SUGESTOES_MAX = 3;
export const CARRO_LIVRE_LIMITES: Record<ChaveLimite, [number, number]> = {
  peso_min: [300, 3000],
  pp_max: [PP_MINIMO, PP_MAXIMO],
  potencia_max: [50, 2000],
  ano_de: [1900, 2100],
  ano_ate: [1900, 2100],
};
const NOMES_CARRO_LIVRE: Record<ChaveLimite, string> = {
  peso_min: 'Peso mínimo', pp_max: 'PP máximo', potencia_max: 'Potência máxima', ano_de: 'Ano inicial', ano_ate: 'Ano final',
};
export const CARRO_LIVRE_VAZIO: TextosCarroLivre = { peso_min: '', pp_max: '', potencia_max: '', ano_de: '', ano_ate: '' };

export function textosDoCarroLivre(cl: CarroLivre | null | undefined): TextosCarroLivre {
  if (!cl) return { ...CARRO_LIVRE_VAZIO };
  return Object.fromEntries((Object.keys(CARRO_LIVRE_VAZIO) as ChaveLimite[])
    .map((k) => [k, cl[k] != null ? String(cl[k]) : ''])) as TextosCarroLivre;
}

/**
 * Confere os quatro limites digitados. `vazio` = nada preenchido (só o administrador pode
 * deixar assim: a competitiva livre da seção 43); senão, ou o valor pronto ou o erro.
 */
export function conferirCarroLivre(t: TextosCarroLivre): { vazio: boolean; valor: CarroLivre | null; erro: string | null } {
  const chaves = Object.keys(CARRO_LIVRE_VAZIO) as ChaveLimite[];
  if (chaves.every((k) => t[k].trim() === '')) return { vazio: true, valor: null, erro: 'Preencha os quatro limites do carro livre.' };
  const valor = {} as CarroLivre;
  for (const k of chaves) {
    const n = Number(t[k].trim().replace(/\./g, '').replace(',', '.'));
    const [min, max] = CARRO_LIVRE_LIMITES[k];
    if (t[k].trim() === '') return { vazio: false, valor: null, erro: `Falta: ${NOMES_CARRO_LIVRE[k].toLowerCase()}.` };
    if (!Number.isInteger(n) || n < min || n > max) {
      return { vazio: false, valor: null, erro: `${NOMES_CARRO_LIVRE[k]}: número inteiro de ${min} a ${max}.` };
    }
    valor[k] = n;
  }
  if (valor.ano_de > valor.ano_ate) return { vazio: false, valor: null, erro: 'O ano inicial precisa ser até o ano final.' };
  return { vazio: false, valor, erro: null };
}

/** Texto curto dos limites: "até 600 PP · até 400 cv · mín. 1.100 kg · 1990 a 2005". */
export function textoCarroLivre(cl: CarroLivre): string {
  const mil = (n: number) => n.toLocaleString('pt-BR');
  const periodo = cl.ano_de === cl.ano_ate ? `${cl.ano_de}` : `${cl.ano_de} a ${cl.ano_ate}`;
  return `até ${cl.pp_max} PP · até ${mil(cl.potencia_max)} cv · mín. ${mil(cl.peso_min)} kg · ${periodo}`;
}

/** Os quatro limites em blocos (aba Configuração do lobby): rótulo e valor. */
export function itensCarroLivre(cl: CarroLivre): [string, string][] {
  const mil = (n: number) => n.toLocaleString('pt-BR');
  return [
    ['PP máximo', `${cl.pp_max} PP`],
    ['Potência máxima', `${mil(cl.potencia_max)} cv`],
    ['Peso mínimo', `${mil(cl.peso_min)} kg`],
    ['Período', cl.ano_de === cl.ano_ate ? `${cl.ano_de}` : `${cl.ano_de} a ${cl.ano_ate}`],
  ];
}

/** Etiquetas curtas dos limites ("1990 a 2005", "até 600 PP"...), para o cartão "Seu carro" e a folha de entrar. */
export function etiquetasCarroLivre(cl: CarroLivre): string[] {
  const mil = (n: number) => n.toLocaleString('pt-BR');
  return [
    cl.ano_de === cl.ano_ate ? `${cl.ano_de}` : `${cl.ano_de} a ${cl.ano_ate}`,
    `até ${cl.pp_max} PP`, `até ${mil(cl.potencia_max)} cv`, `mín. ${mil(cl.peso_min)} kg`,
  ];
}

/** Sugestões digitadas (uma por linha): sem espaços sobrando, vazias nem repetição. */
export function sugestoesDigitadas(texto: string): string[] {
  return [...new Set(texto.split('\n').map((l) => l.replace(/\s+/g, ' ').trim()).filter(Boolean))];
}

/** Motivos prontos do DSQ (seção 75.1): os quatro limites só no carro livre. */
export function motivosDsq(carroLivre: boolean): string[] {
  return [
    ...(carroLivre ? ['Potência acima do limite', 'PP acima do limite', 'Peso abaixo do limite', 'Carro fora do período'] : []),
    'Regra do host',
  ];
}
