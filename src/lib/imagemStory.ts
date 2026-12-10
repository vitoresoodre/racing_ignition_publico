import { domToBlob } from 'modern-screenshot';

/**
 * Imagem de um cartão da retrospectiva para compartilhar (seção 69.5): uma "foto" do cartão
 * como está na tela, em 1080 de largura (9:16, como os stories), feita no aparelho.
 * A carta da Carta do Piloto tem o seu desenho em canvas (`imagemCarta.tsx`); aqui o cartão é
 * HTML e SVG, então a foto é do próprio HTML (modern-screenshot).
 */

export const LARGURA_STORY = 1080;

/** "retrospectiva-vitorsoodre-turno1-rival.png": só letras, números, - e _. */
export function nomeArquivoStory(psn: string, turno: number, cartao: string): string {
  const limpo = (t: string) => t.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')
    .replace(/[^a-z0-9_-]+/g, '-').replace(/^-+|-+$/g, '');
  return `retrospectiva-${limpo(psn) || 'piloto'}-turno${turno}-${limpo(cartao) || 'cartao'}.png`;
}

export const TEXTO_COMPARTILHAR_RETROSPECTIVA = (turno: number) =>
  `A minha retrospectiva do Turno ${turno} no Racing Ignition https://racingignition.com.br`;

/**
 * Fotografa o palco dos stories. As cópias ficam sem animação (senão recomeçam do zero na
 * imagem e as peças que entram com opacidade 0 somem). O endereço do site entra embaixo.
 */
export async function gerarImagemStory(palco: HTMLElement): Promise<Blob> {
  // O palco vai para o estado final das animações (`.rt-final`), para a foto não pegar peça
  // no meio da entrada (ou ainda invisível); volta ao normal no fim.
  palco.classList.add('rt-final');
  try {
    await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    return await fotografar(palco);
  } finally {
    palco.classList.remove('rt-final');
  }
}

async function fotografar(palco: HTMLElement): Promise<Blob> {
  const largura = palco.getBoundingClientRect().width || 360;
  const blob = await domToBlob(palco, {
    scale: LARGURA_STORY / largura,
    type: 'image/png',
    backgroundColor: '#221911',
    // Fora da imagem: os botões de toque, a pausa, as barras e a raposa que corre pelo traçado
    // e pela curva (SMIL): sem a animação, ela ficaria parada no canto.
    filter: (n) => !(n instanceof Element && (n.matches('.rt-toque, .rt-topo button, .rt-barras')
      || ['animate', 'animateMotion', 'animateTransform', 'set'].includes(n.localName)
      || !!n.querySelector(':scope > animateMotion'))),
    fetch: { bypassingCache: true },
    onCloneEachNode: (copia) => {
      if (copia instanceof HTMLElement || copia instanceof SVGElement) {
        copia.style.animation = 'none';
        copia.style.transition = 'none';
      }
    },
    onCloneNode: (copia) => {
      if (!(copia instanceof HTMLElement)) return;
      const site = document.createElement('div');
      site.textContent = 'racingignition.com.br';
      site.setAttribute('style', 'position:absolute;left:0;right:0;bottom:10px;text-align:center;font-size:11px;'
        + 'letter-spacing:.08em;color:rgba(246,238,227,.6);z-index:9;font-weight:600;');
      copia.appendChild(site);
    },
  });
  if (!blob) throw new Error('Não deu para gerar a imagem.');
  return blob;
}
