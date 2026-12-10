import { useEffect, useRef } from 'react';
import { CLASSES, type Classe, type Inscricao } from '../lib/tipos';

/** Regra que o banco põe sempre no lobby multiclasse (seção 55). */
export const REGRA_VGT = 'Proibido usar carros Gr.1 VGT';

/** Quantos estão no grid e na fila de cada classe. */
export function contarPorClasse(inscricoes: Inscricao[]): Record<Classe, { grid: number; fila: number }> {
  const conta = { 'Gr.3': { grid: 0, fila: 0 }, 'Gr.1': { grid: 0, fila: 0 } };
  for (const i of inscricoes) {
    if (!i.classe) continue;
    if (i.situacao === 'grid') conta[i.classe].grid++;
    if (i.situacao === 'fila') conta[i.classe].fila++;
  }
  return conta;
}

/**
 * Janela de escolha da classe ao entrar no lobby multiclasse (seção 55): Gr.3 ou Gr.1, com as
 * vagas de cada uma. Classe cheia ainda aceita: o piloto vai para a fila dela.
 */
export function EscolherClasse({ nome, vagasPorClasse, inscricoes, ocupado, onEscolher, onFechar }: {
  nome: string;
  vagasPorClasse: number;
  inscricoes: Inscricao[];
  ocupado: boolean;
  onEscolher: (classe: Classe) => void;
  onFechar: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const d = ref.current;
    if (d && !d.open) d.showModal();
  }, []);
  const conta = contarPorClasse(inscricoes);

  return (
    <dialog ref={ref} className="janela-aviso" aria-labelledby="escolher-classe-titulo"
      onCancel={(e) => { e.preventDefault(); onFechar(); }}
      onClick={(e) => { if (e.target === ref.current) onFechar(); }}>
      <h2 id="escolher-classe-titulo"><span aria-hidden>🏁</span> Escolha a sua classe</h2>
      <div className="janela-aviso-texto">
        <p><b>{nome}</b> é multiclasse: {vagasPorClasse} vagas na Gr.3 e {vagasPorClasse} na Gr.1, cada classe com o seu vencedor.</p>
        <div className="mc-classes">
          {CLASSES.map((c) => {
            const cheia = conta[c].grid >= vagasPorClasse;
            return (
              <button key={c} type="button" className="mc-classe" disabled={ocupado} onClick={() => onEscolher(c)}>
                <b>{c}</b>
                <span>{conta[c].grid} de {vagasPorClasse} no grid</span>
                <small>{cheia ? `Cheia: você entra na fila${conta[c].fila ? ` (${conta[c].fila} na frente)` : ''}` : 'Tem vaga'}</small>
              </button>
            );
          })}
        </div>
        <p className="pequeno fraco">BoP ligado. {REGRA_VGT}. Dá para trocar de classe depois, se a outra tiver vaga.</p>
      </div>
      <div className="janela-aviso-acoes">
        <button type="button" className="botao secundario" onClick={onFechar} autoFocus>Voltar</button>
      </div>
    </dialog>
  );
}
