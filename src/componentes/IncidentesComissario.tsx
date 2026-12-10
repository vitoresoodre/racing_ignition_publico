import { useState } from 'react';
import { Link } from 'react-router-dom';
import { dados, processarFilaPi, rpc, supabase } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import type { Plano } from '../lib/planos';
import {
  NOME_PUNICAO, NOME_TIPO_INCIDENTE, argumentosDaDecisao, textoDoPlacar, textoDoVoto,
  type Incidente, type Punicao, type VotacaoIncidente, type VotoIncidente,
} from '../lib/incidentes';
import {
  AJUSTES_PUNICAO, LINK_PUNICOES, NIVEIS_TABELA, TABELA_PUNICOES, nivelDePista, type NivelTabela, type PreviaPunicao,
} from '../lib/punicoes';
import { formatarDataHora } from '../lib/formato';
import { BotaoConfirmar, Carregando, Erro } from './comuns';
import { ProvaIncidente } from './ProblemasCorrida';
import { NOME_FAIXA, textoDaFicha, type FichaConduta } from '../lib/conduta';

export type IncidenteCompleto = Incidente & {
  /** Quem abriu (com o plano, para a prioridade da fila, seção 29.2c). */
  piloto: { psn_id: string; plano?: Plano; plano_ate?: string | null };
  apontado: { psn_id: string };
  lobby: { nome: string; pista: string; horario_largada: string };
};

/** Incidentes abertos, para a fila do Painel do comissário (seção 50). */
export async function carregarIncidentesAbertos(): Promise<IncidenteCompleto[]> {
  return dados(await supabase.from('incidente')
    .select('*, piloto:autor_id(psn_id, plano, plano_ate), apontado:apontado_id(psn_id), lobby:lobby_id(nome, pista, horario_largada)')
    .eq('estado', 'aberto').order('criada_em')) as unknown as IncidenteCompleto[];
}

/**
 * A decisão de um incidente aberto (seções 26.2, 26.9 e 26.13), aberta no cartão da fila do Painel do
 * comissário: vídeo do lance, ficha do apontado e, com a votação ligada, o placar, os votos (depois de
 * votar) e o voto com a justificativa; o administrador também pode decidir direto. Sem a votação, o
 * comissário decide sozinho, como antes.
 */
export function DecisaoIncidente({ k, onDecidido }: { k: IncidenteCompleto; onDecidido: () => void }) {
  const { piloto, parametros } = useSessao();
  const votacaoLigada = parametros.moduloVotacaoIncidente >= 1;
  const admin = ehAdministrador(piloto);
  // Escolha livre (seção 26.9): procedente ou não; se procedente, a punição e o valor.
  const [procedente, setProcedente] = useState<boolean | null>(null);
  const [punicao, setPunicao] = useState<Punicao>('advertencia');
  const [valor, setValor] = useState('');
  const [texto, setTexto] = useState('');
  // Tabela padrão (seção 26.14): o nível, se devolveu e o ajuste de um nível (com motivo); o banco calcula.
  const tabelaLigada = parametros.moduloTabelaPunicoes >= 1;
  const [livre, setLivre] = useState(false);
  const usaTabela = tabelaLigada && !livre;
  const [nivel, setNivel] = useState<NivelTabela | null>(null);
  const [devolveu, setDevolveu] = useState(false);
  const [ajuste, setAjuste] = useState(0);
  const [motivoAjuste, setMotivoAjuste] = useState('');
  const pista = nivelDePista(nivel);
  const previa = useDados(
    () => (usaTabela && nivel
      ? rpc<PreviaPunicao>('previa_punicao', { p_incidente: k.id, p_nivel: nivel, p_devolveu: pista && devolveu, p_ajuste: pista ? ajuste : 0 })
      : Promise.resolve(null)),
    [k.id, usaTabela, nivel, devolveu, ajuste]);
  const acao = useAcao();
  // Ficha de conduta do réu (seção 26.10), ao abrir: ajuda a dosar a punição.
  const { dados: ficha } = useDados(() => rpc<FichaConduta | null>('ficha_conduta', { p_piloto: k.apontado_id }), [k.apontado_id]);
  const votacao = useDados(
    () => (votacaoLigada ? rpc<VotacaoIncidente>('incidente_votacao', { p_incidente: k.id }) : Promise.resolve(null)),
    [k.id, votacaoLigada]);
  const v = votacao.dados;
  const faltaMotivo = pista && ajuste !== 0 && !motivoAjuste.trim();
  type Argumentos = { p_decisao: string | null; p_posicoes?: number | null; p_pontos?: number | null; [chave: string]: unknown };
  const argumentos: Argumentos | null = !usaTabela
    ? (procedente === null ? null : argumentosDaDecisao(procedente, punicao, valor))
    : nivel && previa.dados && !previa.erro && !faltaMotivo
      ? {
          p_decisao: previa.dados.decisao, p_nivel: nivel, p_devolveu: pista && devolveu, p_ajuste: pista ? ajuste : 0,
          p_motivo_ajuste: pista && ajuste !== 0 ? motivoAjuste : null,
        }
      : null;
  const pedeValor = procedente === true && (punicao === 'pontos' || punicao === 'posicoes');
  // Com a votação, o formulário é do voto (quem pode votar) e da decisão direta (administrador).
  const mostraFormulario = !votacaoLigada || !!v?.posso_votar || admin;

  // Pontos, posições e DSQ mexem no PI: a fila recalcula na hora (falha aqui não desfaz a decisão).
  const recalcular = async (estado: string | null) => {
    if (estado === 'penalidade' || estado === 'dsq') await processarFilaPi();
  };

  const decidir = async () => {
    if (!argumentos) return;
    const ok = await acao.executar(async () => {
      await rpc('decidir_incidente', { p_incidente: k.id, p_resposta: texto, ...argumentos });
      await recalcular(argumentos.p_decisao);
    });
    if (ok) onDecidido();
  };

  const votar = async () => {
    if (!argumentos) return;
    let decidido: string | null = null;
    const ok = await acao.executar(async () => {
      decidido = await rpc<string | null>('votar_incidente', {
        p_incidente: k.id, p_justificativa: texto, ...argumentos,
        p_posicoes: argumentos.p_posicoes ?? null, p_pontos: argumentos.p_pontos ?? null,
      });
      await recalcular(decidido);
    });
    if (!ok) return;
    if (decidido) onDecidido();
    else {
      setProcedente(null); setPunicao('advertencia'); setValor(''); setTexto('');
      setNivel(null); setDevolveu(false); setAjuste(0); setMotivoAjuste('');
      votacao.recarregar(true);
    }
  };

  return (
    <div className="cm-decisao">
      <ProvaIncidente k={k} abrirJa />
      <details className="tabela-punicoes">
        <summary>Tabela padrão de punições</summary>
        <dl>
          {TABELA_PUNICOES.map((n) => <div key={n.nivel}><dt>{n.nivel}<b>{n.punicao}</b></dt><dd>{n.infracao}</dd></div>)}
        </dl>
        <ul>{AJUSTES_PUNICAO.map((a) => <li key={a}>{a}</li>)}</ul>
        <a href={LINK_PUNICOES} target="_blank" rel="noopener">Ver nas regras completas ↗</a>
      </details>
      {ficha?.completo && (
        <p className="pequeno fraco" style={{ margin: 0 }}>
          Ficha de {k.apontado.psn_id}: <span className={`selo conduta-${ficha.faixa}`}>{NOME_FAIXA[ficha.faixa]}</span> {textoDaFicha(ficha)}
        </p>
      )}
      <Link to={`/lobby/${k.lobby_id}`} className="link-botao pequeno">Ver o lobby e o resultado</Link>

      {votacaoLigada && (votacao.carregando && !v ? <Carregando /> : votacao.erro ? <Erro>{votacao.erro}</Erro> : v && (
        <div className="voto-placar">
          <span className="rotulo-campo">Votação dos comissários</span>
          <p className="pequeno" style={{ margin: 0 }}>
            <b>{v.votos} de {v.aptos} {v.aptos === 1 ? 'voto' : 'votos'}</b> · decide com {v.maioria} iguais · até {formatarDataHora(v.prazo)}
            {(v.eu_votei || admin) && v.votos > 0 && <> · {v.a_favor} procedente, {v.contra} não</>}
          </p>
          {v.erro && (
            <small className="erro-campo">
              A maioria já votou, mas não deu para aplicar: {v.erro} O site tenta de novo a cada 10 min{admin ? '; ou decida como administrador.' : '.'}
            </small>
          )}
          {v.lista.length > 0 && <ListaVotos votos={v.lista} />}
          {v.eu_votei && <small className="muito-fraco">Você já votou. O voto não muda.</small>}
          {!v.eu_votei && !v.posso_votar && (
            <small className="muito-fraco">Você está neste lance (abriu ou foi apontado): não vota neste.</small>
          )}
          {v.posso_votar && v.votos > 0 && <small className="muito-fraco">Os votos dos outros aparecem depois que você votar.</small>}
        </div>
      ))}

      {mostraFormulario && usaTabela && (
        <>
          <span className="rotulo-campo">Nível na tabela padrão</span>
          <div className="cl-chips nivel-chips" role="group" aria-label="Nível na tabela padrão">
            {NIVEIS_TABELA.map((n) => (
              <button key={n.id} type="button" className="cl-chip" aria-pressed={nivel === n.id}
                onClick={() => { setNivel(n.id); if (!nivelDePista(n.id)) { setDevolveu(false); setAjuste(0); } }}>
                {n.nome}<small>{n.resumo}</small>
              </button>
            ))}
          </div>
          {pista && (
            <>
              <label className="campo-check">
                <input type="checkbox" checked={devolveu} onChange={(e) => setDevolveu(e.target.checked)} />
                <span>{k.apontado.psn_id} devolveu a posição (em qualquer volta, antes da bandeirada): desce um nível</span>
              </label>
              <span className="rotulo-campo">Caso fora da curva?</span>
              <div className="cl-chips" role="group" aria-label="Ajuste de nível">
                {([[-1, 'Desce um nível'], [0, 'Sem ajuste'], [1, 'Sobe um nível']] as [number, string][]).map(([a, r]) => (
                  <button key={a} type="button" className="cl-chip" aria-pressed={ajuste === a} onClick={() => setAjuste(a)}>{r}</button>
                ))}
              </div>
              {ajuste !== 0 && (
                <label className="campo">
                  <span>Motivo do ajuste (obrigatório)</span>
                  <textarea value={motivoAjuste} maxLength={120} rows={2} onChange={(e) => setMotivoAjuste(e.target.value)}
                    placeholder="Ex.: tirou dois carros na largada." />
                </label>
              )}
            </>
          )}
          {nivel && (
            <div className="previa-punicao">
              {previa.carregando && !previa.dados ? <small className="muito-fraco">Calculando a punição…</small>
                : previa.erro ? <small className="erro-campo">{previa.erro}</small>
                : previa.dados && (
                  <>
                    <span className="rotulo-campo">Punição pela tabela</span>
                    <b>{previa.dados.explicacao}</b>
                    <small className="muito-fraco">
                      A reincidência nesta corrida o site conta sozinho.
                      {previa.dados.decisao !== 'incidente_corrida' && ` Conta na ficha de conduta de ${k.apontado.psn_id}.`}
                      {votacaoLigada && ' Na votação, vale a punição mais votada; no empate, a mais leve.'}
                    </small>
                  </>
                )}
            </div>
          )}
        </>
      )}

      {mostraFormulario && !usaTabela && (
        <>
          <span className="rotulo-campo">A reclamação procede?</span>
          <div className="cl-chips" role="group" aria-label="A reclamação procede?">
            <button type="button" className="cl-chip" aria-pressed={procedente === false} onClick={() => setProcedente(false)}>
              Não: incidente de corrida
            </button>
            <button type="button" className="cl-chip" aria-pressed={procedente === true} onClick={() => setProcedente(true)}>
              Sim
            </button>
          </div>
          {procedente === false && <small className="muito-fraco">Incidente de corrida, sem culpado: nada na ficha de {k.apontado.psn_id}.</small>}
          {procedente === true && (
            <>
              <span className="rotulo-campo">Punição de {k.apontado.psn_id}</span>
              <div className="cl-chips" role="group" aria-label="Punição">
                {(Object.keys(NOME_PUNICAO) as Punicao[]).map((p) => (
                  <button key={p} type="button" className="cl-chip" aria-pressed={punicao === p} onClick={() => { setPunicao(p); setValor(''); }}>
                    {NOME_PUNICAO[p]}
                  </button>
                ))}
              </div>
              {pedeValor && (
                <label className="campo">
                  <span>{punicao === 'pontos' ? 'Quantos pontos de PI ele perde?' : 'Quantas posições ele perde?'}</span>
                  <input value={valor} onChange={(e) => setValor(e.target.value)} inputMode={punicao === 'pontos' ? 'decimal' : 'numeric'}
                    placeholder={punicao === 'pontos' ? 'Ex.: 10' : 'Ex.: 2'} style={{ maxWidth: '8rem' }} />
                  <small>
                    {punicao === 'pontos'
                      ? 'Sai do PI dele logo depois desta corrida (só em competitiva que valeu PI).'
                      : 'Só para quem terminou: ele desce no resultado, quem estava atrás sobe, e o PI é recalculado.'}
                  </small>
                </label>
              )}
              {punicao === 'dsq' && <small className="muito-fraco">O status dele vira DSQ no resultado e o PI é recalculado.</small>}
              <small className="muito-fraco">
                Conta na ficha de conduta de {k.apontado.psn_id}. Penalidade no resultado só depois que ele for publicado.
                {votacaoLigada && ' Na votação, vale a punição mais votada; no empate, a mais leve.'}
              </small>
            </>
          )}
        </>
      )}

      {mostraFormulario && (
        <>
          {tabelaLigada && admin && (
            <button type="button" className="link-botao pequeno" style={{ justifySelf: 'start' }}
              onClick={() => { setLivre(!livre); setNivel(null); setProcedente(null); }}>
              {livre ? 'Voltar para a tabela padrão' : 'Decidir fora da tabela (administrador)'}
            </button>
          )}
          <label className="campo">
            <span>{votacaoLigada ? 'Por que você considera procedente ou não?' : 'Resposta para os dois pilotos'}</span>
            <textarea value={texto} maxLength={parametros.incidenteTextoMax} rows={2}
              onChange={(e) => setTexto(e.target.value)} placeholder="Ex.: toque evitável na T1; advertência." />
            {votacaoLigada && <small>Os pilotos veem as justificativas depois da decisão, sem o nome de quem votou.</small>}
          </label>
          {acao.erro && <Erro>{acao.erro}</Erro>}
          <div className="linha-acoes">
            {(!votacaoLigada || v?.posso_votar) && (
              <button type="button" className="botao" disabled={acao.enviando || !texto.trim() || !argumentos}
                onClick={votacaoLigada ? votar : decidir}>
                {acao.enviando ? 'Enviando…' : votacaoLigada ? 'Votar' : 'Decidir'}
              </button>
            )}
            {votacaoLigada && admin && (
              <BotaoConfirmar classe="botao secundario" confirmar="Encerrar a votação e decidir"
                desabilitado={acao.enviando || !texto.trim() || !argumentos} onConfirmar={decidir}>
                Decidir como administrador
              </BotaoConfirmar>
            )}
          </div>
          {votacaoLigada && admin && (
            <small className="muito-fraco">Decidir como administrador encerra a votação na hora; o texto vai como resposta aos pilotos.</small>
          )}
        </>
      )}
    </div>
  );
}

/** Os votos da votação: quem votou (só para os comissários), o voto e a justificativa. */
export function ListaVotos({ votos }: { votos: VotoIncidente[] }) {
  return (
    <ol className="voto-lista">
      {votos.map((v, i) => (
        <li key={i} className={v.decisao === 'incidente_corrida' ? 'contra' : 'favor'}>
          <span className="pequeno"><b>{v.votante ?? `Comissário ${i + 1}`}</b> · {textoDoVoto(v)}</span>
          {v.explicacao && <span className="pequeno muito-fraco">Tabela: {v.explicacao}</span>}
          <span className="pequeno fraco">"{v.justificativa}"</span>
        </li>
      ))}
    </ol>
  );
}

/** Para os pilotos (quem abriu e o apontado): o placar e as justificativas da votação, sem nomes, ao tocar. */
export function VotosDoIncidente({ incidenteId }: { incidenteId: string }) {
  const [aberto, setAberto] = useState(false);
  if (!aberto) return <button type="button" className="link-botao" onClick={() => setAberto(true)}>Ver os votos dos comissários</button>;
  return <VotosCarregados incidenteId={incidenteId} />;
}

function VotosCarregados({ incidenteId }: { incidenteId: string }) {
  const votacao = useDados(() => rpc<VotacaoIncidente>('incidente_votacao', { p_incidente: incidenteId }), [incidenteId]);
  if (votacao.carregando && !votacao.dados) return <Carregando />;
  if (votacao.erro) return <Erro>{votacao.erro}</Erro>;
  const v = votacao.dados;
  if (!v) return null;
  return (
    <div className="voto-placar">
      <span className="votos-quadros" aria-label={`${v.a_favor} procedente, ${v.contra} não`}>
        {v.lista.map((x, i) => <i key={i} className={x.decisao === 'incidente_corrida' ? 'nao' : 'sim'} aria-hidden />)}
        <b>{textoDoPlacar(v)}</b> na votação dos comissários
      </span>
      <ListaVotos votos={v.lista} />
    </div>
  );
}
