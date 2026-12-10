import { useEffect, useRef, useState, type ChangeEvent, type CSSProperties, type ReactNode, type TouchEvent } from 'react';
import { dados, mensagemDeErro, supabase } from '../lib/supabase';
import { usePodeIncidente, useSessao } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import { NOME_TIPO_CONTESTACAO } from '../lib/formato';
import { avisoCotaContestacao, avisoCotaIncidente, type AvisoCota as Aviso } from '../lib/cotas';
import {
  COM_CULPA, EMAIL_RECURSO, NOME_TIPO_INCIDENTE, textoDaDecisao, abrirIncidente, duracaoDoVideo, precisaCortar, ehPrintDaProva,
  extensaoDoVideo, linkDaProva, prazoDoIncidente, problemaDoVideo, videoInteiro, type Incidente, type TipoIncidente,
} from '../lib/incidentes';
import type { Contestacao, Corrida, Inscricao, ResultadoCorrida } from '../lib/tipos';
import { opcaoPista, opcaoResultado, type OpcaoProblema } from '../lib/problemaCorrida';
import {
  algumPrazoAberto, estadoDaContestacao, estadoDoIncidente, prazosDoRelato, quandoCurto, type EstadoRelato,
} from '../lib/relatos';
import { VotosDoIncidente } from './IncidentesComissario';
import { FormContestacao } from './ContestacaoResultado';
import { Erro } from './comuns';
import { AvisoCota, useMinhasCotas } from './AvisoCota';
import { RegrasDaPista } from './RegrasDaPista';
import CortarVideo from './CortarVideo';

/**
 * "Problemas na corrida" na tela do lobby (seções 26.8 e 26.8b): depois que o lobby começa, o cartão de
 * chamada com os prazos que ainda valem e o botão "Relatar um problema", que abre uma folha passo a
 * passo: onde foi o problema; **no lançamento do resultado** é a contestação (seção 20.3, competitiva
 * ou Liga publicada); **com um piloto na pista** é o incidente (seção 26, competitiva ou etapa de campeonato, até
 * o prazo após o início), passando antes pelas regras de ultrapassagem (26.8a). A opção que não vale
 * aparece desligada, com o motivo.
 * Embaixo, "Meus relatos" (incidentes que a pessoa abriu e as contestações dela) e "Sobre você" (os
 * incidentes contra ela, só depois de decididos, como antes), em cartões com etapas e o vídeo fechado.
 * Só para quem enxerga o incidente (`modulo_incidente`); os outros continuam com a contestação embaixo
 * do resultado.
 */
export function ProblemasCorrida({ lobby, grid, etapa, agora, corrida, resultado, contestacoes, onMudou }: {
  lobby: { id: string; tipo: string; estado: string; horario_largada: string; host_id: string; jogo?: 'gt7' | 'f1' | 'acc' };
  grid: Inscricao[];
  etapa: boolean;
  agora: number;
  corrida: Corrida | null;
  resultado: ResultadoCorrida[];
  contestacoes: Contestacao[];
  onMudou: () => void;
}) {
  const { piloto, parametros } = useSessao();
  const liberado = usePodeIncidente();
  const cabeIncidente = (lobby.tipo === 'competitiva' || etapa) && lobby.estado !== 'cancelado';
  const { dados: lista, recarregar } = useDados(async () => (
    liberado && cabeIncidente && piloto
      ? dados(await supabase.from('incidente').select('*').eq('lobby_id', lobby.id).order('criada_em')) as Incidente[]
      : []
  ), [lobby.id, liberado, cabeIncidente, piloto?.id]);
  const cotas = useMinhasCotas();
  const [folha, setFolha] = useState(false);
  const [enviado, setEnviado] = useState<string | null>(null);

  if (!liberado || !piloto || lobby.estado === 'cancelado') return null;
  const largada = new Date(lobby.horario_largada).getTime();
  const noGrid = grid.some((i) => i.piloto_id === piloto.id);
  const meus = (lista ?? []).filter((k) => k.autor_id === piloto.id);
  const contraMim = (lista ?? []).filter((k) => k.apontado_id === piloto.id && k.estado !== 'aberto');
  const minhasContestacoes = contestacoes.filter((c) => c.piloto_id === piloto.id);

  // Cota do plano esgotada (só com as cotas valendo) desliga a opção, com o texto do saldo.
  // Opções que o plano não inclui (cota 0) entram no convite para o Piloto Plus, com a raposa.
  const foraDoPlano: Aviso[] = [];
  const comCota = (o: OpcaoProblema, aviso: Aviso | null): OpcaoProblema => {
    if (!(o.pode && cotas?.valendo && aviso?.esgotada)) return o;
    if (aviso.subirPlano) foraDoPlano.push(aviso);
    return { pode: false, motivo: aviso.texto };
  };
  // Liga (etapa de campeonato, seção 38.17): o resultado também é contestado.
  const competitivaValida = (lobby.tipo === 'competitiva' || !!etapa) && !corrida?.tipo_mudado_por_supervisor;
  const noResultado = resultado.some((r) => r.piloto_id === piloto.id);
  const souHost = piloto.id === lobby.host_id;
  const prazoResultado = corrida ? new Date(corrida.publicado_em).getTime() + parametros.contestacaoPrazoHoras * 3600_000 : null;
  const prazoPista = prazoDoIncidente(lobby.horario_largada, parametros.incidentePrazoHoras);
  const resultadoOpcao = comCota(opcaoResultado({
    competitiva: competitivaValida,
    publicado: !!corrida,
    souHost,
    noResultado,
    temAberta: minhasContestacoes.some((c) => c.estado === 'aberta'),
    agora,
    prazo: prazoResultado,
  }), cotas ? avisoCotaContestacao(cotas) : null);
  const pistaOpcao = cabeIncidente
    ? comCota(opcaoPista({ noGrid, agora, largada, prazo: prazoPista, meus: meus.length, max: parametros.incidenteMaxPorCorrida }),
      cotas ? avisoCotaIncidente(cotas) : null)
    : { pode: false, motivo: 'Lance com piloto só em competitiva e etapa de campeonato.' };

  const avisoPlano: Aviso | null = foraDoPlano.length === 2
    ? { texto: 'Contestar resultado e abrir incidente são do plano Piloto Plus em diante.', esgotada: true, subirPlano: true }
    : foraDoPlano[0] ?? null;

  // Prazos do cartão: o do incidente para quem estava no grid; o da contestação para quem está no resultado.
  const prazos = prazosDoRelato({
    pista: cabeIncidente && noGrid ? prazoPista : null,
    resultado: competitivaValida && corrida && noResultado && !souHost ? prazoResultado : null,
    agora,
  });
  const algumaOpcao = resultadoOpcao.pode || pistaOpcao.pode;
  const mostraChamada = algumaOpcao && algumPrazoAberto(prazos);
  const relatos = meus.length + minhasContestacoes.length;

  // Só quem correu (grid ou resultado) vê o bloco; some quando não há o que relatar nem o que mostrar
  // (o convite para o Plus conta como algo a mostrar).
  const participou = noGrid || noResultado;
  if (!participou && relatos === 0 && contraMim.length === 0) return null;
  if (!mostraChamada && !avisoPlano && relatos === 0 && contraMim.length === 0) return null;

  const nomeDe = (id: string) => grid.find((i) => i.piloto_id === id)?.piloto.psn_id ?? 'Piloto';
  const votacaoLigada = parametros.moduloVotacaoIncidente >= 1;
  const fim = (texto: string) => { setFolha(false); setEnviado(texto); };

  // Relatos na ordem em que foram enviados: incidentes e contestações juntos.
  const meusRelatos: { em: string; no: ReactNode }[] = [
    ...meus.map((k) => ({
      em: k.criada_em,
      no: <CartaoIncidente key={k.id} k={k} agora={agora} titulo={`Você apontou ${nomeDe(k.apontado_id)}`} votacaoLigada={votacaoLigada}
        prazoVotacao={new Date(k.criada_em).getTime() + parametros.incidenteVotacaoHoras * 3600_000} />,
    })),
    ...minhasContestacoes.map((c) => ({ em: c.criada_em, no: <CartaoContestacao key={c.id} c={c} agora={agora} /> })),
  ].sort((a, b) => a.em.localeCompare(b.em));

  return (
    <section className="secao relatos">
      <h2>Problemas na corrida</h2>

      {mostraChamada && (
        <div className="relatar-chamada">
          <span className="ic" aria-hidden>⚑</span>
          <span>
            <b>Algo errado na corrida?</b>
            <small>Resultado lançado errado ou um piloto que passou do limite na pista.</small>
          </span>
          <div className="relatar-prazos">
            {prazos.map((p) => (
              <span key={p.rotulo} className={`relatar-prazo${p.vencido ? ' fim' : ''}`}>
                {p.rotulo}: <b>{p.vencido ? 'prazo encerrado' : `até ${quandoCurto(p.ate, agora)}`}</b>
              </span>
            ))}
          </div>
          <button type="button" className="botao relatar-botao" onClick={() => { setEnviado(null); setFolha(true); }}>⚑ Relatar um problema</button>
        </div>
      )}
      {!algumaOpcao && avisoPlano && <AvisoCota cotas={cotas} aviso={avisoPlano} />}

      {(relatos > 0 || participou) && (
        <>
          <h3 className="relatos-rotulo">Meus relatos{relatos > 0 ? ` · ${relatos}` : ''}</h3>
          {enviado && <p className="relatos-enviado" role="status">✓ {enviado}</p>}
          {relatos === 0
            ? <p className="relatos-vazio">Você ainda não relatou nada nesta corrida.</p>
            : <div className="relatos-lista">{meusRelatos.map((r) => r.no)}</div>}

          <h3 className="relatos-rotulo">Sobre você</h3>
          {contraMim.length === 0
            ? <p className="relatos-vazio">Nenhum relato decidido sobre você nesta corrida.</p>
            : (
              <div className="relatos-lista">
                {contraMim.map((k) => (
                  <CartaoIncidente key={k.id} k={k} agora={agora} titulo="Incidente envolvendo você" votacaoLigada={votacaoLigada}
                    recurso={COM_CULPA.includes(k.estado) ? parametros.recursoPrazoDias : null} />
                ))}
              </div>
            )}
        </>
      )}

      {folha && (
        <FolhaRelatar lobbyId={lobby.id} f1={lobby.jogo === 'f1'} meuId={piloto.id} grid={grid.filter((i) => i.piloto_id !== piloto.id)}
          resultadoOpcao={resultadoOpcao} pistaOpcao={pistaOpcao} avisoPlano={avisoPlano} votacaoLigada={votacaoLigada}
          onFechar={() => setFolha(false)}
          onContestou={() => { fim('Contestação enviada. O resultado vale enquanto o comissário confere.'); onMudou(); }}
          onApontou={() => { fim('Incidente enviado para os comissários.'); recarregar(true); }} />
      )}
    </section>
  );
}

// ---------------------------------------------------------------------------
// Folha do relato novo: onde foi → (regras) → o relato
// ---------------------------------------------------------------------------

type PassoFolha = 'onde' | 'regras' | 'pista' | 'resultado';

function FolhaRelatar({ lobbyId, f1, meuId, grid, resultadoOpcao, pistaOpcao, avisoPlano, votacaoLigada, onFechar, onContestou, onApontou }: {
  lobbyId: string; f1: boolean; meuId: string; grid: Inscricao[];
  resultadoOpcao: OpcaoProblema; pistaOpcao: OpcaoProblema; avisoPlano: Aviso | null; votacaoLigada: boolean;
  onFechar: () => void; onContestou: () => void; onApontou: () => void;
}) {
  const cotas = useMinhasCotas();
  const [passo, setPasso] = useState<PassoFolha>('onde');
  const folha = useRef<HTMLElement>(null);
  const arrasto = useRef<number | null>(null);
  // A página do lobby redesenha a cada segundo (relógio): o fechar fica numa ref para a folha não reabrir o foco.
  const fechar = useRef(onFechar);
  fechar.current = onFechar;
  // Barra de progresso: incidente tem 3 trechos (onde, regras, relato); contestação, 2.
  const total = passo === 'resultado' ? 2 : 3;
  const feitos = passo === 'onde' ? 1 : passo === 'regras' ? 2 : passo === 'pista' ? 3 : 2;

  // Esc fecha; o foco vai para a folha ao abrir; a página atrás não rola.
  useEffect(() => {
    const tecla = (e: KeyboardEvent) => { if (e.key === 'Escape') fechar.current(); };
    window.addEventListener('keydown', tecla);
    folha.current?.focus();
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { window.removeEventListener('keydown', tecla); document.body.style.overflow = antes; };
  }, []);
  // Cada passo começa do topo da folha.
  useEffect(() => { folha.current?.scrollTo({ top: 0 }); }, [passo]);

  // Arrastar a alça para baixo fecha a folha (celular), como na prévia do lobby.
  const inicio = (e: TouchEvent) => { arrasto.current = e.touches[0].clientY; };
  const move = (e: TouchEvent) => {
    if (arrasto.current === null || !folha.current) return;
    folha.current.style.transform = `translateY(${Math.max(0, e.touches[0].clientY - arrasto.current)}px)`;
  };
  const solta = (e: TouchEvent) => {
    if (arrasto.current === null || !folha.current) return;
    const dy = e.changedTouches[0].clientY - arrasto.current;
    arrasto.current = null;
    folha.current.style.transform = '';
    if (dy > 90) onFechar();
  };

  return (
    <>
      <div className="previa-fundo relato-fundo" onClick={onFechar} aria-hidden />
      <aside className="previa folha-relato" ref={folha} tabIndex={-1} role="dialog" aria-label="Relatar um problema">
        <div className="alca" onTouchStart={inicio} onTouchMove={move} onTouchEnd={solta} aria-hidden><i /></div>
        <button type="button" className="fechar" onClick={onFechar} aria-label="Fechar">✕</button>
        <h2>Relatar um problema</h2>
        <div className="relato-passos" role="progressbar" aria-valuemin={1} aria-valuemax={total} aria-valuenow={feitos}
          aria-label={`Passo ${feitos} de ${total}`}>
          {Array.from({ length: total }, (_, i) => <i key={i} className={i < feitos ? 'on' : undefined} />)}
        </div>

        {passo === 'onde' && (
          <div className="pilha relato-onde">
            <span className="rotulo-campo">Onde foi o problema?</span>
            <OpcaoOnde ic="🏁" titulo="Com um piloto na pista"
              sub="Batida, empurrão, corte, bloqueio, regra do host ou conduta. Precisa do vídeo, até 10 s."
              opcao={pistaOpcao} onEscolher={() => setPasso('regras')} />
            <OpcaoOnde ic="📋" titulo="No lançamento do resultado"
              sub="Ordem de chegada ou status (FIN, DNF, DSQ, DNS) errado. Vira uma contestação."
              opcao={resultadoOpcao} onEscolher={() => setPasso('resultado')} />
            {avisoPlano && <AvisoCota cotas={cotas} aviso={avisoPlano} />}
          </div>
        )}

        {passo === 'regras' && pistaOpcao.pode && (
          <RegrasDaPista onContinuar={() => setPasso('pista')} onVoltar={() => setPasso('onde')} rolar={false} />
        )}

        {passo === 'pista' && pistaOpcao.pode && (
          <FormIncidente lobbyId={lobbyId} f1={f1} meuId={meuId} grid={grid} votacaoLigada={votacaoLigada} onAberto={onApontou} />
        )}

        {passo === 'resultado' && resultadoOpcao.pode && (
          <>
            <AvisoCota cotas={cotas} aviso={cotas ? avisoCotaContestacao(cotas) : null} />
            <FormContestacao lobbyId={lobbyId} onEnviada={onContestou} />
          </>
        )}

        {(passo === 'pista' || passo === 'resultado') && (
          <button type="button" className="link-botao relato-voltar" onClick={() => setPasso(passo === 'pista' ? 'regras' : 'onde')}>
            ‹ Voltar
          </button>
        )}
      </aside>
    </>
  );
}

/** Uma das duas escolhas do passo 1; desligada, mostra o motivo. */
function OpcaoOnde({ ic, titulo, sub, opcao, onEscolher }: { ic: string; titulo: string; sub: string; opcao: OpcaoProblema; onEscolher: () => void }) {
  return (
    <button type="button" className="relato-opcao" disabled={!opcao.pode} onClick={onEscolher}>
      <span className="ic" aria-hidden>{ic}</span>
      <span><b>{titulo}</b><small>{opcao.pode ? sub : opcao.motivo}</small></span>
    </button>
  );
}

function FormIncidente({ lobbyId, f1, meuId, grid, votacaoLigada, onAberto }: {
  lobbyId: string; f1: boolean; meuId: string; grid: Inscricao[]; votacaoLigada: boolean; onAberto: () => void;
}) {
  const { parametros } = useSessao();
  const cotas = useMinhasCotas();
  const [apontado, setApontado] = useState('');
  const [tipo, setTipo] = useState<TipoIncidente | null>(null);
  const [volta, setVolta] = useState('');
  const [descricao, setDescricao] = useState('');
  const [arquivo, setArquivo] = useState<File | null>(null);
  const [problema, setProblema] = useState<string | null>(null);
  const [paraCortar, setParaCortar] = useState<{ arquivo: File; duracao: number } | null>(null);
  const [enviando, setEnviando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);
  const aceitaPrint = tipo === 'antidesportiva';
  const ehPrint = !!arquivo && aceitaPrint && arquivo.type.startsWith('image/');
  const avisoCota = cotas ? avisoCotaIncidente(cotas) : null;
  const pronto = !!apontado && !!tipo && !!descricao.trim() && !!arquivo;

  const escolherTipo = (t: TipoIncidente) => {
    // Sair da conduta antidesportiva com um print escolhido: o print não vale mais.
    if (t !== 'antidesportiva' && arquivo?.type.startsWith('image/')) setArquivo(null);
    setProblema(null);
    setTipo(t);
  };

  const escolher = async (e: ChangeEvent<HTMLInputElement>) => {
    const a = e.target.files?.[0] ?? null;
    e.target.value = '';
    setArquivo(null);
    setProblema(null);
    setParaCortar(null);
    if (!a) return;
    if (aceitaPrint && a.type.startsWith('image/')) { setArquivo(a); return; }
    const ext = extensaoDoVideo(a.type, a.name);
    const inteiro = ext ? await videoInteiro(a, ext) : undefined;
    const duracao = await duracaoDoVideo(a);
    // Longo demais (ou pesado demais) com a duração lida: abre o corte em vez de recusar.
    if (ext && inteiro !== false && duracao !== null
        && precisaCortar({ tamanho: a.size, duracao }, parametros.incidenteVideoMaxSegundos)) {
      setParaCortar({ arquivo: a, duracao });
      return;
    }
    const p = problemaDoVideo({ ext, tamanho: a.size, duracao, inteiro }, parametros.incidenteVideoMaxSegundos);
    if (p) setProblema(p); else setArquivo(a);
  };

  const enviar = async () => {
    if (!pronto || !tipo || !arquivo) return;
    setEnviando(true);
    setErro(null);
    try {
      await abrirIncidente({ lobbyId, meuId, apontadoId: apontado, tipo, descricao, volta, arquivo, ehPrint });
      onAberto();
    } catch (e) {
      setErro(mensagemDeErro(e));
      setEnviando(false);
    }
  };

  return (
    <div className="pilha contestar-form">
      <AvisoCota cotas={cotas} aviso={avisoCota} />
      <div className="campo">
        <span>Quem?</span>
        <div className="cl-chips" role="group" aria-label="Piloto envolvido">
          {grid.map((i) => (
            <button key={i.piloto_id} type="button" className="cl-chip piloto" aria-pressed={apontado === i.piloto_id} onClick={() => setApontado(i.piloto_id)}>
              {i.piloto.psn_id}
              {/* O nome que se vê na corrida (GT7 ou, na F1, o EA ID); sem ele, o piloto não acha quem procura. */}
              <NomeNoJogo psn={i.piloto.psn_id} nome={f1 ? i.piloto.ea_id : i.piloto.nome_gt7} rotulo={f1 ? 'EA' : 'GT7'} />
            </button>
          ))}
        </div>
      </div>
      <div className="campo">
        <span>O que aconteceu?</span>
        <div className="cl-chips" role="group" aria-label="O que aconteceu?">
          {(Object.keys(NOME_TIPO_INCIDENTE) as TipoIncidente[]).map((t) => (
            <button key={t} type="button" className="cl-chip" aria-pressed={tipo === t} onClick={() => escolherTipo(t)}>{NOME_TIPO_INCIDENTE[t]}</button>
          ))}
        </div>
      </div>
      <label className="campo">
        <span>Onde? <small className="relato-opcional">(volta e curva, opcional)</small></span>
        <input value={volta} onChange={(e) => setVolta(e.target.value)} maxLength={40} placeholder="Ex.: volta 2, curva 2" />
      </label>
      <label className="campo">
        <span>Conte em uma frase</span>
        <textarea value={descricao} maxLength={parametros.incidenteTextoMax} rows={2}
          onChange={(e) => setDescricao(e.target.value)} placeholder="Ex.: freou tarde e me jogou para fora na T1." />
        <small>{descricao.trim().length}/{parametros.incidenteTextoMax}. O outro piloto só fica sabendo quando houver a decisão.</small>
      </label>
      <div className="campo">
        <span>{aceitaPrint ? 'Vídeo do lance ou print da conversa' : 'Vídeo'}</span>
        {paraCortar ? (
          <CortarVideo arquivo={paraCortar.arquivo} duracao={paraCortar.duracao} maxSegundos={parametros.incidenteVideoMaxSegundos}
            onPronto={(cortado) => {
              setParaCortar(null);
              const p = problemaDoVideo({ ext: 'mp4', tamanho: cortado.size, duracao: null }, parametros.incidenteVideoMaxSegundos);
              if (p) setProblema(p); else setArquivo(cortado);
            }}
            onCancelar={() => setParaCortar(null)} />
        ) : (
          <label className={`relato-envio${arquivo ? ' pronto' : ''}`}>
            <input type="file" accept={aceitaPrint ? 'video/*,image/*' : 'video/*'} onChange={escolher} />
            <b>{arquivo ? `✓ ${arquivo.name}` : aceitaPrint ? '＋ Escolher o vídeo ou o print' : '＋ Escolher o vídeo'}</b>
            <span>{arquivo ? 'Toque para trocar.' : `Até ${parametros.incidenteVideoMaxSegundos} segundos e 20 MB. Mais longo, você corta aqui.`}</span>
          </label>
        )}
        <small>MP4, WebM ou MOV. Vídeo mais longo que {parametros.incidenteVideoMaxSegundos} segundos abre o corte: escolha o trecho do lance.</small>
        {problema && <small className="erro-campo">{problema}</small>}
      </div>
      {erro && <Erro>{erro}</Erro>}
      <button type="button" className="botao relatar-botao" disabled={enviando || !pronto} onClick={enviar}>
        {enviando ? 'Enviando…' : 'Enviar para os comissários'}
      </button>
      <small className="muito-fraco">
        {votacaoLigada
          ? 'Os comissários que não estão no lance votam, e os dois pilotos recebem a decisão.'
          : 'Um comissário que não correu esta corrida decide. Os dois pilotos recebem a decisão.'}
      </small>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Cartões de "Meus relatos" e "Sobre você"
// ---------------------------------------------------------------------------

const COR_RELATO: Record<EstadoRelato['chave'], string> = {
  aguardando: 'var(--amarelo)', votacao: 'var(--roxo)', procedente: 'var(--verde)', nao: 'var(--creme-3)',
};

/** O cartão de um relato: tipo e etiqueta, título, meta, a frase, a barra de etapas e o que vier embaixo. */
function CartaoRelato({ estado, tipo, titulo, meta, frase, children }: {
  estado: EstadoRelato; tipo: string; titulo: string; meta: string; frase: string; children?: ReactNode;
}) {
  return (
    <article className="relato" style={{ '--c': COR_RELATO[estado.chave] } as CSSProperties}>
      <div className="relato-topo">
        <div className="relato-linha1">
          <span className="relato-tipo">{tipo}</span>
          <span className="relato-status">{estado.etiqueta}</span>
        </div>
        <b className="relato-tit">{titulo}</b>
        <span className="relato-meta">{meta}</span>
        <span className="relato-frase">“{frase}”</span>
      </div>
      <ol className="relato-etapas" aria-label={`Etapa: ${estado.etapas[estado.etapa]}`}>
        {estado.etapas.map((n, i) => (
          <li key={n} className={estado.etapa === 2 || i < estado.etapa ? 'feita' : i === estado.etapa ? 'agora' : undefined}>
            <i aria-hidden />{n}
          </li>
        ))}
      </ol>
      {children}
    </article>
  );
}

function CartaoIncidente({ k, agora, titulo, votacaoLigada, prazoVotacao, recurso = null }: {
  k: Incidente; agora: number; titulo: string; votacaoLigada: boolean; prazoVotacao?: number; recurso?: number | null;
}) {
  const estado = estadoDoIncidente(k.estado, votacaoLigada, k.decisao_origem === 'votacao');
  const meta = [NOME_TIPO_INCIDENTE[k.tipo], k.volta, quandoCurto(new Date(k.criada_em).getTime(), agora)].filter(Boolean).join(' · ');
  return (
    <CartaoRelato estado={estado} tipo="Incidente · com um piloto na pista" titulo={titulo} meta={meta} frase={k.descricao}>
      {estado.chave === 'votacao' && prazoVotacao && (
        <div className="relato-decisao">
          <small>Os comissários estão votando. Prazo da votação: até {quandoCurto(prazoVotacao, agora)}.</small>
        </div>
      )}
      {k.estado !== 'aberto' && (
        <div className="relato-decisao">
          <span><b>{textoDaDecisao(k)}</b></span>
          {k.resposta && <span className="relato-resposta">{k.resposta}</span>}
          {recurso !== null && (
            <small>Discorda? Peça recurso em até {recurso} dias pelo e-mail {EMAIL_RECURSO}, com o seu ID da PSN e a corrida.</small>
          )}
          {k.decisao_origem === 'votacao' && <VotosDoIncidente incidenteId={k.id} />}
        </div>
      )}
      <div className="relato-acoes"><VideoDoRelato k={k} /></div>
    </CartaoRelato>
  );
}

function CartaoContestacao({ c, agora }: { c: Contestacao; agora: number }) {
  const estado = estadoDaContestacao(c.estado);
  return (
    <CartaoRelato estado={estado} tipo="Contestação · resultado" titulo="Você contestou o resultado"
      meta={`${NOME_TIPO_CONTESTACAO[c.tipo]} · ${quandoCurto(new Date(c.criada_em).getTime(), agora)}`} frase={c.motivo}>
      {c.estado !== 'aberta' && c.resposta && (
        <div className="relato-decisao">
          <span><b>{estado.etiqueta}:</b> <span className="relato-resposta">{c.resposta}</span></span>
        </div>
      )}
    </CartaoRelato>
  );
}

/** O vídeo (ou print) do relato, fechado: o link assinado só é pedido ao tocar, e o player abre no cartão. */
function VideoDoRelato({ k }: { k: Incidente }) {
  const [link, setLink] = useState<string | null>(null);
  const [aberto, setAberto] = useState(false);
  const [erro, setErro] = useState<string | null>(null);
  const print = ehPrintDaProva(k.prova_caminho);
  if (k.prova_apagada_em) return <small className="muito-fraco">Vídeo apagado após o prazo de guarda.</small>;

  const abrir = async () => {
    setErro(null);
    if (link) { setAberto(true); return; }
    try {
      const l = await linkDaProva(k.prova_caminho);
      if (l) { setLink(l); setAberto(true); } else setErro('Não deu para abrir o arquivo.');
    } catch {
      setErro('Não deu para abrir o arquivo.');
    }
  };

  return (
    <>
      {aberto && link && (
        <div className="relato-player">
          {print
            ? <a href={link} target="_blank" rel="noreferrer"><img src={link} alt="Print do incidente" /></a>
            : <video src={link} controls playsInline autoPlay preload="metadata" />}
          <button type="button" className="relato-mini fechar-player" onClick={() => setAberto(false)}>Fechar</button>
        </div>
      )}
      {!aberto && (
        <button type="button" className="relato-mini" onClick={abrir}>
          <span className="relato-miniatura" aria-hidden>{print ? '▣' : '▶'}</span>{print ? 'Ver o print' : 'Ver vídeo'}
        </button>
      )}
      {erro && <small className="erro-campo">{erro}</small>}
    </>
  );
}

/** Vídeo (ou print) do lance, por link assinado, só ao tocar. Usado no Painel do comissário. */
export function ProvaIncidente({ k, abrirJa = false }: { k: Incidente; abrirJa?: boolean }) {
  const [link, setLink] = useState<string | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const abrir = () => linkDaProva(k.prova_caminho).then((l) => (l ? setLink(l) : setErro('Não deu para abrir o arquivo.'))).catch(() => setErro('Não deu para abrir o arquivo.'));
  useEffect(() => { if (abrirJa && !k.prova_apagada_em) abrir(); }, [abrirJa, k.id]); // eslint-disable-line react-hooks/exhaustive-deps

  if (k.prova_apagada_em) return <span className="pequeno muito-fraco">Vídeo apagado após o prazo de guarda.</span>;
  if (erro) return <span className="pequeno erro-campo">{erro}</span>;
  if (!link) return <button type="button" className="link-botao" onClick={abrir}>{ehPrintDaProva(k.prova_caminho) ? 'Ver o print' : 'Ver o vídeo'}</button>;
  return ehPrintDaProva(k.prova_caminho)
    ? <a href={link} target="_blank" rel="noreferrer"><img src={link} alt="Print do incidente" className="incidente-prova" /></a>
    : <video src={link} controls playsInline preload="metadata" className="incidente-prova" />;
}

/** Nome do piloto dentro do jogo, embaixo do ID da PSN no "Quem?"; nada quando é igual ao ID. */
function NomeNoJogo({ psn, nome, rotulo }: { psn: string; nome: string | null | undefined; rotulo: string }) {
  if (!nome || nome.toLowerCase() === psn.toLowerCase()) return null;
  return <small>{rotulo}: {nome}</small>;
}
