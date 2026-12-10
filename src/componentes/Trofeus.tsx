import { useEffect, useRef, useState, type CSSProperties } from 'react';
import { Link } from 'react-router-dom';
import {
  COR_DIVISAO, divisaoDoVortice, legendaTrofeu, METAL_DA_POSICAO, NOME_CATEGORIA, type Metal, type Trofeu,
} from '../lib/trofeus';

/** Imagem leve do troféu (render do Blender, fundo transparente). */
export function ImagemTrofeu({ metal, className }: { metal: Metal; className?: string }) {
  return <img src={`/trofeus/trofeu-${metal}.webp`} alt={`Troféu de ${metal}`} className={className} loading="lazy" decoding="async" />;
}

/** Estilo com a cor da aura/vórtice do troféu. */
export function corDoTrofeu(t: Pick<Trofeu, 'divisao' | 'piloto'>): CSSProperties {
  return { '--cor': COR_DIVISAO[divisaoDoVortice(t)] } as CSSProperties;
}

/** Espaço vazio da prateleira ("Ainda não conquistado"). */
export function VagaTrofeu({ texto = 'Ainda não\nconquistado' }: { texto?: string }) {
  return (
    <div className="tf-vaga" aria-hidden>
      <span className="tf-silhueta">?</span>
      <small>{texto}</small>
    </div>
  );
}

/**
 * O troféu aberto em tela cheia: o 3D com o vórtice (Three.js por import dinâmico). Com "reduzir
 * movimento" ou sem WebGL, fica a imagem parada com a aura.
 */
export function DetalheTrofeu({ trofeu, onFechar }: { trofeu: Trofeu; onFechar: () => void }) {
  const palco = useRef<HTMLDivElement>(null);
  const [calmo] = useState(() => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false);
  const [sem3d, setSem3d] = useState(calmo);
  const [copiado, setCopiado] = useState(false);
  const metal = METAL_DA_POSICAO[trofeu.posicao];
  const nome = trofeu.piloto?.psn_id ?? 'Piloto';
  const legenda = legendaTrofeu(trofeu);

  useEffect(() => {
    if (calmo || !palco.current) return;
    let destruir: (() => void) | null = null, vivo = true;
    import('../lib/trofeu3d')
      .then(({ montarTrofeu }) => {
        if (!vivo || !palco.current) return;
        destruir = montarTrofeu(palco.current, { metal, cor: COR_DIVISAO[divisaoDoVortice(trofeu)], nome, legenda }).destruir;
      })
      .catch(() => { if (vivo) setSem3d(true); });
    return () => { vivo = false; destruir?.(); };
  }, [calmo, trofeu, metal, nome, legenda]);

  useEffect(() => {
    const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') onFechar(); };
    window.addEventListener('keydown', esc);
    document.body.style.overflow = 'hidden';
    return () => { window.removeEventListener('keydown', esc); document.body.style.overflow = ''; };
  }, [onFechar]);

  const compartilhar = async () => {
    const url = `${location.origin}/trofeus?piloto=${trofeu.piloto_id}`;
    const texto = `🏆 ${nome}: ${legenda} no Racing Ignition`;
    try {
      if (navigator.share) { await navigator.share({ title: 'Sala de Troféus', text: texto, url }); return; }
      await navigator.clipboard.writeText(`${texto} ${url}`); setCopiado(true);
    } catch { /* cancelado */ }
  };

  return (
    <div className="tf-detalhe" role="dialog" aria-modal="true" aria-label={`${legenda}: ${nome}`} style={corDoTrofeu(trofeu)}>
      <div className="tf-palco" ref={palco}>
        {sem3d && <div className="tf-parado"><ImagemTrofeu metal={metal} /></div>}
      </div>
      <div className="tf-det-cima">
        <button type="button" className="tf-fechar" aria-label="Fechar" onClick={onFechar}>✕</button>
        <div className="tf-det-legenda"><small>{legenda}</small><b>{nome}</b></div>
      </div>
      {!sem3d && <p className="tf-det-dica">Arraste para girar · toque para liberar a energia</p>}
      <div className="tf-det-baixo">
        <Link to={`/piloto/${trofeu.piloto_id}`} className="botao secundario" onClick={onFechar}>Ver perfil</Link>
        <button type="button" className="botao" onClick={compartilhar}>{copiado ? 'Link copiado' : 'Compartilhar'}</button>
      </div>
    </div>
  );
}

/** Rótulo curto da plaquinha da prateleira: "1º · Chama". */
export function placaCurta(t: Pick<Trofeu, 'posicao' | 'categoria'>): string {
  return `${t.posicao}º · ${NOME_CATEGORIA[t.categoria]}`;
}
