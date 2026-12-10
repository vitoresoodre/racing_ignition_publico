import { Link } from 'react-router-dom';
import { formatarVolta, ordenarResultado } from '@shared/csv.ts';
import { textoDistancia, type CorridaF1 } from '../lib/f1';
import { nomeCurtoDaPista } from '../lib/pistas';
import type { ResultadoCorridaExtra } from '../lib/tipos';
import { LinkPiloto } from './comuns';
import { TracadoPista } from './TracadoPista';

/** Endereço do envio do resultado de cada corrida (a 1 é o de sempre). */
export const linkResultadoCorrida = (lobbyId: string, numero: number) =>
  numero === 1 ? `/lobby/${lobbyId}/resultado` : `/lobby/${lobbyId}/resultado?corrida=${numero}`;

/**
 * Lobby de F1 com mais de uma corrida (seção 62.10): as corridas na ordem, cada uma com o circuito,
 * a distância e, das corridas 2 e 3, o resultado publicado. O da corrida 1 fica na aba Resultado.
 */
export function CorridasF1({ lobbyId, corridas, publicadas, resultados, podeEnviar, meuId }: {
  lobbyId: string;
  corridas: CorridaF1[];
  /** Corridas com resultado publicado (a 1 conta pela tabela de sempre). */
  publicadas: Set<number>;
  resultados: Map<number, ResultadoCorridaExtra[]>;
  podeEnviar: boolean;
  meuId?: string;
}) {
  return (
    <section className="cf1" aria-label="Corridas do lobby">
      <p className="cf1-titulo"><b>{corridas.length} corridas</b> na mesma sala, uma depois da outra</p>
      <ol className="cf1-corridas">
        {corridas.map((c) => {
          const linhas = resultados.get(c.numero) ?? [];
          const publicada = publicadas.has(c.numero);
          return (
            <li key={c.numero}>
              <div className="cf1-cab">
                <TracadoPista pista={c.pista} tamanho={34} />
                <span className="cf1-pista">
                  <small>Corrida {c.numero}</small>
                  <b title={c.pista}>{nomeCurtoDaPista(c.pista)}</b>
                  <span>{textoDistancia(c.distancia ?? undefined) ?? 'Distância não informada'}</span>
                </span>
                {podeEnviar ? (
                  <Link to={linkResultadoCorrida(lobbyId, c.numero)} className="botao secundario pequeno">
                    {publicada ? 'Corrigir' : 'Enviar resultado'}
                  </Link>
                ) : publicada && <span className="selo">com resultado</span>}
              </div>
              {c.numero === 1 && publicada && <small className="cf1-nota">Resultado na aba Resultado, abaixo.</small>}
              {linhas.length > 0 && (
                <ol className="cf1-lista">
                  {ordenarResultado(linhas.map((r) => ({
                    pilotoId: r.piloto_id, nome: r.nome_informado, nomeOriginal: r.nome_informado,
                    posicao: r.posicao, status: r.status, melhorVoltaMs: r.melhor_volta_ms,
                  }))).map((r) => {
                    const fin = r.status === 'FIN';
                    return (
                      <li key={`${r.pilotoId}-${r.nome}`} className={r.pilotoId && r.pilotoId === meuId ? 'eu' : undefined}>
                        <span className={`ld-num ${fin ? (r.posicao && r.posicao <= 3 ? `p${r.posicao}` : '') : `st ${r.status.toLowerCase()}`}`}>
                          {fin ? `${r.posicao}º` : r.status}
                        </span>
                        <span className="cf1-nome"><LinkPiloto id={r.pilotoId} psn={r.nome} /></span>
                        <span className="cf1-volta">
                          {r.melhorVoltaMs ? formatarVolta(r.melhorVoltaMs) : !fin && (r.status === 'DNF' ? 'Não terminou' : 'Desclassificado')}
                        </span>
                      </li>
                    );
                  })}
                </ol>
              )}
            </li>
          );
        })}
      </ol>
      {podeEnviar && <small className="cf1-nota">O resultado de cada corrida é opcional e não vale PI. Envie antes de o lobby encerrar.</small>}
    </section>
  );
}
