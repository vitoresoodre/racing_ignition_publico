import { useCallback, useEffect, useRef, useState } from 'react';
import { urlPintura, type Pintura } from '../lib/pinturas';

const DURACAO = 5000;

/**
 * Stories da exposição das pinturas (seção 79): tela cheia em pé, uma barrinha por foto, 5 s cada;
 * toque à direita avança, à esquerda volta, segurar pausa, dois toques vota. Depois da última foto,
 * o próximo piloto; depois do último, fecha. A foto deitada (16:9 do GT7) aparece inteira, com ela
 * mesma desfocada no fundo.
 */
export function StoriesPinturas({ lista, inicio, resultado, placar, meuVoto, pilotoId, votacaoAberta, enviando, aoVotar, aoVer, aoFechar, aoTirar }: {
  lista: Pintura[];
  inicio: number;
  /** Votação fechada: posição e votos de todos, sem botão de voto. */
  resultado: boolean;
  /** Mostrar os votos (fechada, ou o administrador durante a votação). */
  placar: boolean;
  meuVoto: string | null;
  pilotoId: string | null;
  votacaoAberta: boolean;
  enviando: boolean;
  aoVotar: (piloto: string | null) => void;
  aoVer: (piloto: string) => void;
  aoFechar: () => void;
  /** Só para o administrador: tira a pintura da exposição. */
  aoTirar?: (piloto: string) => void;
}) {
  const [ip, setIp] = useState(inicio);
  const [ifoto, setIfoto] = useState(0);
  const [pausado, setPausado] = useState(false);
  const [coracao, setCoracao] = useState(0);
  const barra = useRef<HTMLElement | null>(null);
  const decorrido = useRef(0);
  const x = lista[ip];

  const avancar = useCallback(() => {
    decorrido.current = 0;
    if (!x) return;
    if (ifoto < x.fotos.length - 1) setIfoto(ifoto + 1);
    else if (ip < lista.length - 1) { setIp(ip + 1); setIfoto(0); }
    else aoFechar();
  }, [x, ifoto, ip, lista.length, aoFechar]);

  const voltar = useCallback(() => {
    decorrido.current = 0;
    if (ifoto > 0) setIfoto(ifoto - 1);
    else if (ip > 0) { setIp(ip - 1); setIfoto(lista[ip - 1].fotos.length - 1); }
  }, [ifoto, ip, lista]);

  // Marca como visto e trava a rolagem da página por trás.
  useEffect(() => { if (x) aoVer(x.piloto_id); }, [x, aoVer]);
  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  // Relógio da barrinha (com "reduzir movimento" não passa sozinho).
  useEffect(() => {
    const parado = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
    let ultimo = performance.now();
    let id = 0;
    const quadro = (t: number) => {
      const dt = t - ultimo; ultimo = t;
      if (!pausado && !parado && !document.hidden) decorrido.current += dt;
      if (barra.current) barra.current.style.width = `${parado ? 100 : Math.min(100, (decorrido.current / DURACAO) * 100)}%`;
      if (decorrido.current >= DURACAO) avancar();
      else id = requestAnimationFrame(quadro);
    };
    id = requestAnimationFrame(quadro);
    return () => cancelAnimationFrame(id);
  }, [pausado, avancar]);

  useEffect(() => {
    const tecla = (e: KeyboardEvent) => {
      if (e.key === 'ArrowRight') avancar();
      else if (e.key === 'ArrowLeft') voltar();
      else if (e.key === 'Escape') aoFechar();
    };
    window.addEventListener('keydown', tecla);
    return () => window.removeEventListener('keydown', tecla);
  }, [avancar, voltar, aoFechar]);

  const minha = x?.piloto_id === pilotoId;
  const meu = !!x && meuVoto === x.piloto_id;
  const podeVotar = !!x && votacaoAberta && !resultado && !minha;
  const votar = () => {
    if (!x || !podeVotar || enviando) return;
    if (!meu) setCoracao((c) => c + 1);
    aoVotar(meu ? null : x.piloto_id);
  };

  // Toque: curto passa, segurar pausa, dois toques vota.
  const toque = useToque(voltar, avancar, votar, setPausado);
  if (!x) return null;

  return (
    <div className={`st-tela${pausado ? ' pausado' : ''}`} role="dialog" aria-modal="true" aria-label={`Pintura de ${x.psn_id}`}>
      <div className="st-palco">
        <img className="st-borrado" src={urlPintura(x.fotos[ifoto])} alt="" aria-hidden />
        <img className="st-foto" src={urlPintura(x.fotos[ifoto])} alt={`Pintura de ${x.psn_id}, foto ${ifoto + 1}`} />
        {lista[ip + 1] && <link rel="preload" as="image" href={urlPintura(lista[ip + 1].fotos[0])} />}
      </div>
      <div className="st-barras">
        {x.fotos.map((f, k) => (
          <i key={f}><b ref={k === ifoto ? (el) => { barra.current = el; } : undefined} style={{ width: k < ifoto ? '100%' : '0%' }} /></i>
        ))}
      </div>
      <div className="st-cabeca">
        <span className="st-quem"><b>{x.psn_id}</b><small>{ip + 1} de {lista.length}</small></span>
        <button type="button" className="st-fechar" aria-label="Fechar" onClick={aoFechar}>×</button>
      </div>
      <button type="button" className="st-toque esq" aria-label="Voltar" {...toque('esq')} />
      <button type="button" className="st-toque dir" aria-label="Avançar" {...toque('dir')} />
      {coracao > 0 && <span key={coracao} className="st-coracao" aria-hidden>🧡</span>}
      <div className="st-pe">
        <div className="st-titulo">
          {placar && x.posicao != null && (
            <span className="st-posicao"><em className={x.posicao === 1 ? 'p1' : ''}>{x.posicao}º</em><strong>{x.votos} {x.votos === 1 ? 'voto' : 'votos'}</strong>
              {!resultado && <small>só você vê</small>}</span>
          )}
          {!placar && <span className="st-rotulo">Pintura</span>}
          <b>{x.nome ?? (minha ? 'Sua pintura' : 'Sem nome')}</b>
          {resultado && x.posicao === 1 && (x.votos ?? 0) > 0 && <small>🏆 Vencedor da exposição</small>}
        </div>
        {votacaoAberta && !resultado && (minha ? (
          <button type="button" className="st-votar sua" disabled>Sua pintura</button>
        ) : (
          <button type="button" className={`st-votar${meu ? ' meu' : ''}`} disabled={enviando} onClick={votar}>
            {meu ? '✓ Seu voto · tocar tira' : meuVoto ? 'Mudar meu voto para esta' : 'Votar nesta pintura'}
          </button>
        ))}
        {aoTirar && (
          <button type="button" className="st-tirar" disabled={enviando} onClick={() => aoTirar(x.piloto_id)}>Tirar da exposição (admin)</button>
        )}
      </div>
    </div>
  );
}

/** Liga os gestos de um lado da tela: toque curto, segurar (pausa) e dois toques (voto). */
function useToque(voltar: () => void, avancar: () => void, votar: () => void, setPausado: (p: boolean) => void) {
  const estado = useRef({ segurou: false, timerSegurar: 0, timerToque: 0, ultimo: 0 });
  useEffect(() => () => { clearTimeout(estado.current.timerSegurar); clearTimeout(estado.current.timerToque); }, []);
  return (lado: 'esq' | 'dir') => ({
    onPointerDown: () => {
      const e = estado.current;
      e.segurou = false;
      e.timerSegurar = window.setTimeout(() => { e.segurou = true; setPausado(true); }, 220);
    },
    onPointerUp: () => {
      const e = estado.current;
      clearTimeout(e.timerSegurar);
      if (e.segurou) { setPausado(false); return; }
      const agora = Date.now();
      if (agora - e.ultimo < 280) { clearTimeout(e.timerToque); e.ultimo = 0; votar(); return; }
      e.ultimo = agora;
      e.timerToque = window.setTimeout(() => (lado === 'esq' ? voltar() : avancar()), 280);
    },
    onPointerLeave: () => {
      const e = estado.current;
      clearTimeout(e.timerSegurar);
      if (e.segurou) { e.segurou = false; setPausado(false); }
    },
    onContextMenu: (ev: { preventDefault: () => void }) => ev.preventDefault(),
  });
}
