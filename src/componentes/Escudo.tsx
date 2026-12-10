import { useState } from 'react';
import { Link } from 'react-router-dom';
import { urlEscudo } from '../lib/paddock';
import { etiquetaOnde } from '../lib/ondeLobby';

/** Escudo do paddock (quadrado arredondado); sem escudo, a sigla. `previa` mostra um escudo ainda não salvo. */
export function Escudo({ caminho, sigla, tamanho = 40, previa }: {
  caminho: string | null | undefined; sigla: string; tamanho?: number; previa?: string | null;
}) {
  const [falhou, setFalhou] = useState(false);
  const url = previa ?? urlEscudo(caminho);
  const estilo = { width: tamanho, height: tamanho, fontSize: tamanho * (sigla.length > 2 ? 0.3 : 0.38) };
  if (url && !falhou) {
    return <img className="escudo" src={url} alt="" width={tamanho} height={tamanho} style={estilo} onError={() => setFalhou(true)} />;
  }
  return <span className="escudo sem-escudo" style={estilo} aria-hidden>{sigla || '?'}</span>;
}

/**
 * Selo do lobby de paddock (seção 60.6): "🔒 SIGLA" roxo no privado, "★ Exclusivo · SIGLA" dourado no
 * exclusivo; com `id`, leva para a página do paddock.
 */
export function SeloPaddock({ sigla, id, exclusivo = false }: { sigla: string | undefined; id?: string | null; exclusivo?: boolean }) {
  const modo = exclusivo ? 'exclusivo' : 'privado';
  const texto = etiquetaOnde(modo, sigla);
  const titulo = exclusivo ? 'Lobby exclusivo: só os pilotos apoiadores e os moderadores do paddock participam'
    : 'Lobby privado: só os membros do paddock participam';
  if (id) return <Link to={`/paddock/${id}`} className={`selo paddock onde-${modo}`} title={titulo}>{texto}</Link>;
  return <span className={`selo paddock onde-${modo}`} title={titulo}>{texto}</span>;
}
