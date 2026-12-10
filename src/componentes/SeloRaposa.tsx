import type { Divisao } from '../lib/tipos';
import { INFO_SELO, nomeDoNivel, type Nivel, type Selo } from '../lib/selos';

/** O que vai no rosto da raposa: um dos 9 marcos ou um título. */
export type SimboloSelo = Selo | 'campeao' | 'ignicao' | 'zebra' | 'progressao' | 'evento';

/** Traços do símbolo, numa grade de 24 × 24 (os mesmos do esboço `docs/prototipo/selos-raposa.html`). */
const SIMBOLO: Record<SimboloSelo, string> = {
  largada: 'M5 21V4M5 4h11l-2 4 2 4H5',
  vencedor: 'M8 21h8M12 17v4M7 4h10v5a5 5 0 0 1-10 0zM17 5h3v2a3 3 0 0 1-3 3M7 5H4v2a3 3 0 0 0 3 3',
  podio: 'M3 20v-6h6v6M9 20V9h6v11M15 20v-8h6v8M3 20h18',
  sequencia: 'M12 3l7 3v6c0 4.5-3 7.5-7 9-4-1.5-7-4.5-7-9V6zM9 12l2 2 4-4',
  volta: 'M12 21a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM12 9v4l2.5 2.5M10 2h4',
  viajante: 'M12 21s-6-5.5-6-10a6 6 0 0 1 12 0c0 4.5-6 10-6 10zM12 13a2 2 0 1 0 0-4 2 2 0 0 0 0 4z',
  anfitriao: 'M4 11l8-7 8 7M6 10v10h12V10M10 20v-6h4v6',
  presenca: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM8 12l3 3 5-6',
  dupla: 'M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3 20c0-3 2.5-5 6-5s6 2 6 5M16 5.5a3 3 0 0 1 0 5.5M18 15c2 .6 3 2.2 3 5',
  campeao: 'M8 21h8M12 17v4M7 4h10v5a5 5 0 0 1-10 0zM17 5h3v2a3 3 0 0 1-3 3M7 5H4v2a3 3 0 0 0 3 3',
  ignicao: 'M12 3c1 3.5 5 5 5 9.5a5 5 0 0 1-10 0c0-2 1-3 1.5-4.5 1 1 1.5 2 2.5 2C12 8 11 5.5 12 3z',
  zebra: 'M5 8l5 5M9 4l8 8M5 14l5 5M14 14l5 5',
  progressao: 'M4 17l6-6 4 4 6-8M15 7h5v5',
  evento: 'M12 3l2.7 5.6 6.1.8-4.5 4.3 1.1 6.1L12 16.9l-5.4 2.9 1.1-6.1L3.2 9.4l6.1-.8z',
};

const NOME_TITULO: Partial<Record<SimboloSelo, string>> = {
  campeao: 'Campeão', ignicao: 'Ignição', zebra: 'Zebra', progressao: 'Maior progressão', evento: 'Evento',
};

const NOME_DIVISAO: Record<Divisao, string> = { ignicao: 'Ignição', combustao: 'Combustão', chama: 'Chama', faisca: 'Faísca' };

const BREU = '#17110C';
const CREME = '#F6EEE3';

/** Cor do corpo, da sombra do lado direito e do traço claro. */
type Metal = { base: string; escuro: string; claro: string };

/** Nível pelo metal (seção 40.6a): Bronze, Prata, Ouro e Lenda. */
const METAL: Metal[] = [
  { base: '#C98A4B', escuro: '#6E4520', claro: '#F0C79A' },
  { base: '#D8D2C8', escuro: '#77726A', claro: '#FFFFFF' },
  { base: '#E2B84A', escuro: '#8A6414', claro: '#FFE9A6' },
  { base: '#FF7A45', escuro: '#A8300F', claro: '#FFE1B0' },
];
const SEM_SELO: Metal = { base: '#3A2B1F', escuro: BREU, claro: '#8F7F6D' };
const MARCA: Metal = { base: '#EE8A2C', escuro: '#B3541A', claro: CREME };
/** Top 1 da divisão: a raposa na cor da divisão (seção 40.8). */
const COR_DIVISAO: Record<Divisao, Metal> = {
  ignicao: { base: '#FFF4E4', escuro: '#BFA98A', claro: '#FFFFFF' },
  combustao: { base: '#E0452B', escuro: '#8F2413', claro: '#FFC2B3' },
  chama: { base: '#EE8A2C', escuro: '#9A4F10', claro: '#FFD9A8' },
  faisca: { base: '#C9A227', escuro: '#7A5F0E', claro: '#F5E08A' },
};

/** As três caudas do logo, de cima para baixo; a do meio é a clara. */
const CAUDAS = [
  'M150,150 C205,142 232,104 230,54 C218,90 192,114 156,124 Z',
  'M156,170 C212,172 246,138 252,94 C236,128 206,146 162,148 Z',
  'M150,192 C198,204 234,184 248,150 C230,168 200,178 158,170 Z',
];

type Props = {
  /** Largura em px; a altura acompanha (256 × 240). */
  tamanho?: number;
  className?: string;
  /** Texto lido no lugar do padrão ("Insígnia Largada, nível Prata"). */
  rotulo?: string;
} & (
  | { simbolo: Selo; nivel: Nivel; titulo?: false; top1?: undefined }
  | { simbolo: SimboloSelo; titulo: true; nivel?: undefined; top1?: undefined }
  | { top1: Divisao; simbolo?: undefined; nivel?: undefined; titulo?: undefined }
);

/**
 * Selo em SVG com a forma da cabeça da raposa do logo (seção 40.6a).
 * - Marco: o símbolo no rosto, o nível pelo metal e pelas caudas (Bronze sem cauda,
 *   Prata 1, Ouro 2, Lenda 3, em brasa); `nivel` -1 é a raposa apagada, sem selo.
 * - Título: raposa nas cores da marca, com as três caudas.
 * - Top 1 da divisão: raposa na cor da divisão, com o número 1.
 */
export function SeloRaposa(props: Props) {
  const { tamanho = 64, className, rotulo } = props;
  const top1 = props.top1;
  const titulo = props.titulo === true;
  const nivel: Nivel = top1 || titulo ? 3 : props.nivel ?? -1;
  const metal = top1 ? COR_DIVISAO[top1] : titulo ? MARCA : nivel < 0 ? SEM_SELO : METAL[nivel];
  const caudas = top1 || titulo ? 3 : Math.max(0, nivel);
  const lenda = !top1 && !titulo && nivel === 3;

  const nome = top1
    ? `Insígnia Top 1 da ${NOME_DIVISAO[top1]}`
    : titulo
      ? `Insígnia ${NOME_TITULO[props.simbolo!] ?? INFO_SELO[props.simbolo as Selo].nome}`
      : `Insígnia ${INFO_SELO[props.simbolo as Selo].nome}, ${nivel < 0 ? 'ainda sem nível' : `nível ${nomeDoNivel(nivel)}`}`;

  return (
    <svg viewBox="0 0 256 240" width={tamanho} height={Math.round((tamanho * 240) / 256)} role="img"
      aria-label={rotulo ?? nome} className={className}
      style={lenda ? { filter: 'drop-shadow(0 0 6px rgba(255,122,69,.55))' } : undefined}>
      {CAUDAS.slice(0, caudas).map((d, i) => <path key={d} d={d} fill={i === 1 ? metal.claro : metal.base} />)}
      <g transform="translate(-26,0)">
        <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill={metal.base} />
        <polygon points="128,92 156,92 196,40 214,130 170,168 128,220" fill={metal.escuro} opacity="0.38" />
        <polygon points="66,60 94,92 56,112" fill={BREU} />
        <polygon points="190,60 162,92 200,112" fill={BREU} />
        {top1 ? (
          <>
            <polygon points="98,100 158,100 196,128 166,160 128,206 90,160 60,128" fill={BREU} />
            <text x="128" y="176" textAnchor="middle" fontFamily="Saira, sans-serif" fontSize="82" fontWeight="800" fill={metal.claro}>1</text>
          </>
        ) : (
          <>
            <polygon points="98,100 158,100 196,128 166,160 128,206 90,160 60,128" fill={titulo ? CREME : BREU}
              stroke={metal.claro} strokeWidth="2.5" strokeLinejoin="round" />
            <g transform="translate(89,98) scale(3.25)">
              <path d={SIMBOLO[props.simbolo!]} fill="none" stroke={titulo ? BREU : metal.claro} strokeWidth="1.9"
                strokeLinecap="round" strokeLinejoin="round" />
            </g>
          </>
        )}
      </g>
    </svg>
  );
}
