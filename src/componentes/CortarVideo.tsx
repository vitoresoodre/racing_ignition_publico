/**
 * Corte do vídeo do incidente (seção 26.8c): quando o vídeo escolhido passa do máximo, o piloto
 * arrasta o começo do trecho, vê o trecho tocando e corta no próprio aparelho.
 */
import { useEffect, useRef, useState } from 'react';
import { tempoCurto, trechoDoCorte } from '../lib/incidentesRegras';

export default function CortarVideo({ arquivo, duracao, maxSegundos, onPronto, onCancelar }: {
  arquivo: File; duracao: number; maxSegundos: number;
  onPronto: (cortado: File) => void; onCancelar: () => void;
}) {
  const [url] = useState(() => URL.createObjectURL(arquivo));
  const video = useRef<HTMLVideoElement>(null);
  const [inicio, setInicio] = useState(0);
  const [semPrevia, setSemPrevia] = useState(false);
  const [progresso, setProgresso] = useState<number | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const trecho = trechoDoCorte(duracao, inicio, maxSegundos);
  const ultimo = Math.max(0, duracao - maxSegundos);

  useEffect(() => () => URL.revokeObjectURL(url), [url]);

  // Para no fim do trecho quando está tocando.
  const aoTocar = () => {
    const v = video.current;
    if (v && v.currentTime >= trecho.fim) { v.pause(); v.currentTime = trecho.inicio; }
  };

  const mover = (s: number) => {
    setInicio(s);
    const v = video.current;
    if (v) { v.pause(); v.currentTime = trechoDoCorte(duracao, s, maxSegundos).inicio; }
  };

  const verTrecho = () => {
    const v = video.current;
    if (!v) return;
    v.currentTime = trecho.inicio;
    void v.play().catch(() => setSemPrevia(true));
  };

  const cortar = async () => {
    video.current?.pause();
    setErro(null);
    setProgresso(0);
    try {
      const { cortarVideo } = await import('../lib/cortarVideo');
      onPronto(await cortarVideo(arquivo, trecho.inicio, trecho.fim, setProgresso));
    } catch (e) {
      setErro(e instanceof Error && e.message ? e.message : 'Não deu para cortar o vídeo.');
      setProgresso(null);
    }
  };

  const cortando = progresso !== null;
  return (
    <div className="cortar-video">
      <div className="cortar-topo">
        <b>✂ Corte o lance</b>
        <small>O vídeo tem {tempoCurto(duracao)}. Escolha os {maxSegundos} segundos do lance.</small>
      </div>
      {!semPrevia ? (
        <video ref={video} src={url} playsInline muted preload="metadata" onTimeUpdate={aoTocar}
          onLoadedMetadata={() => { if (video.current) video.current.currentTime = trecho.inicio; }}
          onError={() => setSemPrevia(true)} />
      ) : (
        <small className="muito-fraco">Este aparelho não mostra a prévia deste vídeo, mas o corte funciona: use o tempo abaixo.</small>
      )}
      <div className="cortar-faixa" aria-hidden>
        <span style={{ left: `${(trecho.inicio / duracao) * 100}%`, width: `${((trecho.fim - trecho.inicio) / duracao) * 100}%` }} />
      </div>
      <input type="range" min={0} max={ultimo} step={0.1} value={trecho.inicio} disabled={cortando}
        aria-label="Começo do trecho" onChange={(e) => mover(Number(e.target.value))} />
      <div className="cortar-tempos">
        <span>de <b>{tempoCurto(trecho.inicio)}</b></span>
        <span className="cortar-ajuste">
          <button type="button" className="cl-chip" disabled={cortando} onClick={() => mover(trecho.inicio - 1)}>−1 s</button>
          <button type="button" className="cl-chip" disabled={cortando} onClick={() => mover(trecho.inicio + 1)}>+1 s</button>
        </span>
        <span>até <b>{tempoCurto(trecho.fim)}</b></span>
      </div>
      {erro && <small className="erro-campo">{erro}</small>}
      {cortando ? (
        <div className="cortar-progresso">
          <span style={{ width: `${Math.round(progresso * 100)}%` }} />
          <small>Cortando… {Math.round(progresso * 100)}%. Não feche esta tela.</small>
        </div>
      ) : (
        <div className="cortar-botoes">
          {!semPrevia && <button type="button" className="botao secundario" onClick={verTrecho}>▶ Ver o trecho</button>}
          <button type="button" className="botao" onClick={cortar}>Cortar e usar</button>
          <button type="button" className="link-botao" onClick={onCancelar}>Escolher outro vídeo</button>
        </div>
      )}
    </div>
  );
}
