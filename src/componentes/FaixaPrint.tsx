import { useState } from 'react';
import { formatarDia } from '../lib/formato';
import type { PrintResultado, TipoPrint } from '../lib/tipos';
import { Erro } from './comuns';
import { PrintsResultado, useEnvioPrints, useLinksPrints } from './PrintsResultado';

/**
 * Faixa curta do print na tela de enviar resultado (seção 22): miniatura (com a
 * contagem quando há mais de um), título, uma linha de explicação e, na mesma
 * faixa, "Ler o print", "+ Outro" e "Dica". As regras são as da seção 20.
 * Com `tipo` = 'classificacao' é a faixa do print do grid de largada (seção 46.1a).
 */
export function FaixaPrint({ lobbyId, prints, tipo = 'resultado', max, podeRemover, explicacao, leitura, onMudou }: {
  lobbyId: string;
  /** Só os prints deste tipo. */
  prints: PrintResultado[];
  tipo?: TipoPrint;
  max: number;
  podeRemover: boolean;
  explicacao: string;
  /** Sem leitura liberada, o botão "Ler o print" não aparece. */
  /** `max` null: sem limite de leituras por corrida (administrador). */
  leitura: { feitas: number; max: number | null; lendo: boolean; jaLeu: boolean; onLer: () => void } | null;
  onMudou: () => void;
}) {
  const [dica, setDica] = useState(false);
  const [verTodos, setVerTodos] = useState(false);
  const ativos = prints.filter((p) => !p.apagado_em);
  const apagado = prints.find((p) => p.apagado_em);
  const links = useLinksPrints(ativos);
  const { enviando, erro, escolher, remover } = useEnvioPrints(lobbyId, ativos.length, max, onMudou, tipo);
  const classificacao = tipo === 'classificacao';
  const primeiro = ativos[0];
  const cabeMais = ativos.length < max;
  const semLimite = leitura?.max == null;
  const restantes = leitura ? (leitura.max == null ? Infinity : leitura.max - leitura.feitas) : 0;

  const entrada = <input type="file" accept="image/*" multiple hidden disabled={enviando} onChange={escolher} />;

  return (
    <section className="er-print" aria-label={classificacao ? 'Print da classificação' : 'Print do resultado'}>
      {primeiro ? (
        <div className="er-miniatura">
          {ativos.length === 1 ? (
            <a href={links[primeiro.caminho]} target="_blank" rel="noreferrer" aria-label="Abrir o print">
              {links[primeiro.caminho] && <img src={links[primeiro.caminho]} alt="" />}
            </a>
          ) : (
            <button type="button" aria-expanded={verTodos} aria-label={`Ver os ${ativos.length} prints`} onClick={() => setVerTodos((v) => !v)}>
              {links[primeiro.caminho] && <img src={links[primeiro.caminho]} alt="" />}
              <span className="er-qtd">{ativos.length}</span>
            </button>
          )}
          {podeRemover && ativos.length === 1 && (
            <button type="button" className="prints-remover" aria-label="Remover o print" onClick={() => remover(primeiro.id)}>×</button>
          )}
        </div>
      ) : (
        <label className={`er-miniatura vazia${enviando ? ' desabilitado' : ''}`} aria-label="Enviar print">
          <span aria-hidden>{enviando ? '…' : '+'}</span>
          {entrada}
        </label>
      )}

      <div className="er-print-texto">
        <b>
          {ativos.length > 1 ? `${ativos.length} prints enviados` : primeiro ? 'Print enviado'
            : apagado ? `Print apagado em ${formatarDia(apagado.apagado_em!)}` : classificacao ? 'Envie o print da classificação' : 'Envie o print do resultado'}
        </b>
        <small>
          {!primeiro && apagado ? 'Guardado por 30 dias após a publicação. O resultado continua valendo.' : explicacao}
          {leitura && primeiro && !semLimite && (restantes > 0 ? ` ${restantes} de ${leitura.max} leituras.` : ' Leituras desta corrida esgotadas: ordene na mão.')}
        </small>
        <div className="er-print-acoes">
          {leitura && primeiro && (
            <button type="button" className="botao pequeno" disabled={leitura.lendo || restantes <= 0} onClick={leitura.onLer}>
              {leitura.lendo ? 'Lendo…' : leitura.jaLeu ? 'Ler de novo' : 'Ler o print'}
            </button>
          )}
          {cabeMais && (
            <label className={`botao secundario pequeno${enviando ? ' desabilitado' : ''}`}>
              {enviando ? 'Enviando…' : primeiro ? '+ Outro' : '+ Enviar print'}
              {entrada}
            </label>
          )}
          <button type="button" className="er-dica" aria-expanded={dica} onClick={() => setDica((d) => !d)}>
            {dica ? 'Fechar dica' : 'Dica'}
          </button>
        </div>
      </div>

      {dica && (
        <p className="er-dica-texto">
          {classificacao ? 'Tire o print da tela de classificação, com o grid de largada completo, antes de a corrida começar.'
            : 'Tire o print no fim da corrida, com todos já tendo terminado.'}
          {' '}No GT7, aperte o botão de <b>alternar entre apelido/ID</b> para mostrar o ID da PSN.
        </p>
      )}
      {verTodos && ativos.length > 1 && (
        <div className="er-todos">
          <PrintsResultado lobbyId={lobbyId} prints={prints} podeRemover={podeRemover} onMudou={onMudou} />
        </div>
      )}
      {erro && <div className="er-todos"><Erro>{erro}</Erro></div>}
    </section>
  );
}
