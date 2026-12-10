/**
 * Destaques da corrida na aba Resultado do lobby (seção 80): o Piloto do dia em cima e os outros
 * destaques em cartões menores, um por piloto (os outros destaques dele viram etiquetas).
 * Na Liga, o Piloto do dia tem a revelação com a carta (seção 80.7, `RevelacaoPilotoDoDia`).
 * Regras em `src/lib/destaques.ts`.
 */
import { useEffect, useState } from 'react';
import { formatarVolta } from '@shared/csv.ts';
import { RevelacaoPilotoDoDia } from './RevelacaoPilotoDoDia';
import { cartoesDaCorrida, type CartaoDestaque, type DestaquesDaCorrida, type TipoDestaque } from '../lib/destaques';
import { LinkPiloto } from './comuns';

const ROTULO: Record<TipoDestaque, string> = {
  hat_trick: 'Hat-trick',
  ponta_a_ponta: 'Ponta a ponta',
  rei_ultrapassagens: 'Rei das ultrapassagens',
  fundo_ao_podio: 'Do fundo ao pódio',
  volta_mais_rapida: 'Volta mais rápida',
};

const ICONE: Record<TipoDestaque, string> = {
  hat_trick: '3×', ponta_a_ponta: 'P1', rei_ultrapassagens: '▲', fundo_ao_podio: '↺', volta_mais_rapida: '⚡',
};

function Etiquetas({ tipos }: { tipos: TipoDestaque[] }) {
  if (!tipos.length) return null;
  return (
    <span className="dq-tags">
      {tipos.map((t) => <span key={t} className={`dq-tag dq-${t}`}>{ICONE[t]} {ROTULO[t]}</span>)}
    </span>
  );
}

function detalhe(d: CartaoDestaque): string | null {
  if (d.tipo === 'volta_mais_rapida') return d.voltaMs ? formatarVolta(d.voltaMs) : null;
  if (d.tipo === 'hat_trick') return 'Pole, vitória e volta mais rápida';
  if (d.tipo === 'ponta_a_ponta') return 'Largou em 1º e venceu';
  return d.largada && d.chegada ? `${d.largada}º → ${d.chegada}º` : null;
}

/** Já viu a revelação desta corrida (uma vez por corrida, neste aparelho). */
function jaViu(chave: string): boolean {
  try { return localStorage.getItem(chave) === '1'; } catch { return true; }
}
function marcarVisto(chave: string) {
  try { localStorage.setItem(chave, '1'); } catch { /* sem armazenamento: só não lembra */ }
}

/**
 * `revelar` (seção 80.7): a chave da corrida para a revelação do Piloto do dia com a carta.
 * Abre sozinha na primeira vez que o piloto vê o resultado; a estrela do cartão toca de novo.
 */
export function DestaquesCorrida({ dados, revelar }: { dados: DestaquesDaCorrida; revelar?: string }) {
  const { pilotoDoDia: pd, cartoes } = cartoesDaCorrida(dados);
  const chave = revelar && pd?.pilotoId ? `pdd:${revelar}` : null;
  const [aberta, setAberta] = useState(false);
  useEffect(() => {
    if (chave && !jaViu(chave)) { marcarVisto(chave); setAberta(true); }
  }, [chave]);
  if (!pd && cartoes.length === 0) return null;
  const motivo = pd ? (pd.motivo === 'pole_vitoria' ? 'Pole e vitória' : `Largou em ${pd.largada}º, chegou em ${pd.chegada}º`) : '';
  return (
    <div className="dq" role="group" aria-label="Destaques da corrida">
      {pd && (
        <div className="dq-dia">
          {chave ? (
            <button type="button" className="dq-estrela toca" onClick={() => setAberta(true)} aria-label="Ver a revelação do Piloto do dia">★</button>
          ) : <span className="dq-estrela" aria-hidden="true">★</span>}
          <span className="dq-txt">
            <small>Piloto do dia</small>
            <b><LinkPiloto id={pd.pilotoId} psn={pd.nome} /></b>
            <small>{motivo}</small>
            <Etiquetas tipos={pd.tambem} />
          </span>
          {pd.motivo === 'posicoes' && <em className="dq-ganho" aria-label={`${pd.ganhou} posições ganhas`}>+{pd.ganhou}</em>}
        </div>
      )}
      {pd && chave && aberta && (
        <RevelacaoPilotoDoDia pilotoId={pd.pilotoId!} nome={pd.nome} motivo={motivo}
          etiquetas={<Etiquetas tipos={pd.tambem} />} aoFechar={() => setAberta(false)} />
      )}
      {cartoes.length > 0 && (
        <div className="dq-lista">
          {cartoes.map((d) => {
            const sub = detalhe(d);
            return (
              <div key={d.tipo} className={`dq-item dq-${d.tipo}`}>
                <span className="dq-ic" aria-hidden="true">{d.tipo === 'rei_ultrapassagens' ? `+${d.ganhou}` : ICONE[d.tipo]}</span>
                <span className="dq-txt">
                  <small>{ROTULO[d.tipo]}</small>
                  <b><LinkPiloto id={d.pilotoId} psn={d.nome} /></b>
                  {sub && <small>{sub}</small>}
                  <Etiquetas tipos={d.tambem} />
                </span>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
