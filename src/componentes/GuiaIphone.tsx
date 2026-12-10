import { useState } from 'react';

const CHAVE = 'guia-iphone-dispensado';

function ehIphoneForaDaTelaInicial(): boolean {
  const ios = /iPhone|iPad|iPod/.test(navigator.userAgent);
  const instalado = window.matchMedia('(display-mode: standalone)').matches
    || (navigator as Navigator & { standalone?: boolean }).standalone === true;
  return ios && !instalado;
}

/** Passo a passo só para iPhone: lá os avisos exigem o site na tela de início (especificação, seção 6). */
export function GuiaIphone() {
  const [visivel, setVisivel] = useState(() => {
    try {
      return ehIphoneForaDaTelaInicial() && localStorage.getItem(CHAVE) !== '1';
    } catch {
      return ehIphoneForaDaTelaInicial();
    }
  });
  if (!visivel) return null;

  const dispensar = () => {
    try { localStorage.setItem(CHAVE, '1'); } catch { /* sem armazenamento */ }
    setVisivel(false);
  };

  return (
    <aside className="aviso atencao pilha" style={{ marginBottom: '1.25rem' }}>
      <strong>No iPhone, instale o Racing Ignition para receber avisos</strong>
      <ol style={{ margin: 0, paddingLeft: '1.2rem' }}>
        <li>Toque em Compartilhar, na barra do Safari.</li>
        <li>Escolha Adicionar à Tela de Início.</li>
        <li>Abra o app pelo ícone da raposa.</li>
      </ol>
      <div><button type="button" className="botao secundario pequeno" onClick={dispensar}>Entendi</button></div>
    </aside>
  );
}
