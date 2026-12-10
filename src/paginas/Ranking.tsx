import { useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import { Link } from 'react-router-dom';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { dados, supabase } from '../lib/supabase';
import { useAcao, useDados } from '../lib/usarDados';
import { useSessao } from '../lib/sessao';
import { formatarDataHora, formatarDelta, formatarPI, NOME_DIVISAO } from '../lib/formato';
import { estiloFundoBanner } from '../lib/paddock';
import { urlBannerPiloto } from '../lib/avatar';
import type { Divisao, LinhaRanking, Piloto, Turno } from '../lib/tipos';
import { Carregando, DivisaoRanking, Erro, useMostrarProvisorio, Vazio } from '../componentes/comuns';
import { Avatar } from '../componentes/Avatar';

/**
 * Ranking (seção 21 da especificação): sem filtro, o top 10 (pódio com o banner
 * do perfil e faixas do 4º ao 10º); com busca ou período, a lista de quem bate
 * com o filtro, mantendo a posição real. Barra "Sua posição" fixa embaixo.
 * Seção 30: linha do turno no topo e, embaixo, "Ainda sem corrida" e "Inativos".
 */

const DIVISOES: Divisao[] = ['ignicao', 'combustao', 'chama', 'faisca'];
const GUIA_PI = 'como-funciona-o-pi.pdf';
const TOP = 10;
/** "Carregar mais" acrescenta esta quantidade de linhas. */
const MAIS = 10;
const PERIODOS = [7, 30] as const;
type Periodo = (typeof PERIODOS)[number] | null;
const MEDALHAS = ['ouro', 'prata', 'bronze'] as const;

/** Baixa o guia do PI do espaço privado "documentos" (só com login), por um link que vale 1 min. */
export async function baixarGuia() {
  const { data, error } = await supabase.storage.from('documentos').createSignedUrl(GUIA_PI, 60, { download: GUIA_PI });
  if (error || !data) throw new Error('Não foi possível baixar o guia agora. Tente de novo em instantes.');
  const link = document.createElement('a');
  link.href = data.signedUrl;
  link.rel = 'noopener';
  link.click();
}

type ForaDoRanking = Pick<Piloto, 'id' | 'psn_id' | 'pi' | 'avatar_caminho' | 'corridas_competitivas' | 'status_pi' | 'ultima_competitiva_em'>;

async function carregar() {
  const [ranking, turno, fora] = await Promise.all([
    supabase.from('ranking').select('*').order('posicao'),
    supabase.from('turno').select('numero, inicio, fim, fechado_em, ranking_total').is('fechado_em', null).maybeSingle(),
    supabase.from('piloto').select('id, psn_id, pi, avatar_caminho, corridas_competitivas, status_pi, ultima_competitiva_em')
      .is('removido_em', null).order('pi', { ascending: false }).order('psn_id'),
  ]);
  const linhas = dados(ranking) as LinhaRanking[];
  const noRanking = new Set(linhas.map((l) => l.id));
  // As listas de baixo são um extra: se falharem, o ranking aparece sem elas.
  const outros = ((fora.error ? [] : fora.data) as ForaDoRanking[]).filter((p) => !noRanking.has(p.id));
  return {
    linhas,
    turno: (turno.error ? null : turno.data) as Turno | null,
    semCorrida: outros.filter((p) => p.corridas_competitivas === 0),
    inativos: outros.filter((p) => p.corridas_competitivas > 0),
  };
}

/** "Turno 3 · fecha em 04/11 (faltam 12 dias)" */
export function textoTurno(t: Turno): string {
  const fim = new Date(t.fim);
  const dias = Math.max(0, Math.ceil((fim.getTime() - Date.now()) / 86_400_000));
  const data = fim.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' });
  const falta = dias === 0 ? 'fecha hoje' : dias === 1 ? 'falta 1 dia' : `faltam ${dias} dias`;
  return `Turno ${t.numero} · fecha em ${data} (${falta})`;
}

const semMovimento = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;
const pilotos = (n: number) => `${n} ${n === 1 ? 'piloto' : 'pilotos'}`;

/** hoje · ontem · há 12 dias */
function quando(iso: string): string {
  const dia = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const dias = Math.round((dia(new Date()) - dia(new Date(iso))) / 86_400_000);
  return dias <= 0 ? 'hoje' : dias === 1 ? 'ontem' : `há ${dias} dias`;
}

function Variacao({ v }: { v: number | null }) {
  if (v === null) return null;
  const arredondado = Math.round(v * 10) / 10;
  if (arredondado === 0) return <span className="rk-var igual" title="PI igual na última corrida">=</span>;
  return (
    <span className={`rk-var ${arredondado > 0 ? 'sobe' : 'desce'}`} title="Variação na última corrida">
      {arredondado > 0 ? '▲' : '▼'} {formatarDelta(Math.abs(arredondado)).replace('+', '')}
    </span>
  );
}

function Pi({ pi }: { pi: number }) {
  return <span className="rk-pi">{formatarPI(pi)}<small>PI</small></span>;
}

function Banner({ l }: { l: LinhaRanking }) {
  return <span className="rk-banner" style={estiloFundoBanner(l.banner_fundo, l.banner_escurecer, urlBannerPiloto(l.banner_caminho))} aria-hidden />;
}

export function Ranking() {
  const { piloto, parametros } = useSessao();
  const guia = useAcao();
  const [divisao, setDivisao] = useState<Divisao | null>(null);
  const [caixaAberta, setCaixaAberta] = useState(false);
  const [busca, setBusca] = useState('');
  const [periodo, setPeriodo] = useState<Periodo>(null);
  const [rolarPara, setRolarPara] = useState<string | null>(null);
  // Quantos aparecem sem filtro: o top 10, mais 10 a cada "Carregar mais", ou todos.
  const [limite, setLimite] = useState(TOP);
  const campoBusca = useRef<HTMLInputElement>(null);
  const { dados: d, erro, carregando, recarregar } = useDados(carregar, []);
  const linhas = d?.linhas;
  const porTurno = parametros.modoDivisao === 1;

  const todas = useMemo(() => linhas ?? [], [linhas]);
  const daDivisao = todas.filter((l) => !divisao || l.divisao === divisao);
  const filtrosLigados = (busca.trim() ? 1 : 0) + (periodo ? 1 : 0);
  const achados = useMemo(() => {
    const q = busca.trim().toLowerCase();
    const desde = periodo ? Date.now() - periodo * 86_400_000 : 0;
    return daDivisao.filter((l) => (!q || l.psn_id.toLowerCase().includes(q)) && new Date(l.ultima_competitiva_em).getTime() >= desde);
  }, [daDivisao, busca, periodo]);
  const ultimaAtualizacao = todas.reduce<string | null>(
    (maior, l) => (l.pi_atualizado_em && (!maior || l.pi_atualizado_em > maior) ? l.pi_atualizado_em : maior), null);

  // Rola até a linha pedida pela barra "Sua posição" depois de desenhar.
  useEffect(() => {
    if (!rolarPara) return;
    document.getElementById(`rk-${rolarPara}`)?.scrollIntoView({ behavior: semMovimento() ? 'auto' : 'smooth', block: 'center' });
    setRolarPara(null);
  }, [rolarPara]);

  const abrirFiltro = () => {
    setCaixaAberta(true);
    setTimeout(() => campoBusca.current?.focus(), 0);
  };
  const limpar = () => { setBusca(''); setPeriodo(null); };

  // Posição exibida: na divisão escolhida, a da divisão (com a geral pequena ao lado).
  const posicao = (l: LinhaRanking) => (divisao ? l.posicao_divisao : l.posicao);
  const geral = (l: LinhaRanking) => divisao && <small className="rk-geral">{l.posicao}º geral</small>;
  const eu = (l: LinhaRanking) => (l.id === piloto?.id ? ' eu' : '');

  const meu = todas.find((l) => l.id === piloto?.id);
  const tocarMinha = () => {
    if (!meu) return;
    if (document.getElementById(`rk-${meu.id}`)) { setRolarPara(meu.id); return; }
    // Fora da tela: volta para "Todas", sem filtro, e abre a lista até a sua linha.
    setDivisao(null);
    limpar();
    setLimite((atual) => Math.max(atual, todas.indexOf(meu) + 1));
    setRolarPara(meu.id);
  };
  const visiveis = daDivisao.slice(0, limite);
  const restantes = daDivisao.length - visiveis.length;

  return (
    <div className="rk">
      <PuxarParaAtualizar aoAtualizar={() => recarregar(true)} />
      <div className="rk-topo">
        <div>
          <h1>Ranking</h1>
          <p className="rk-sub">
            {porTurno ? 'Com competitiva' : 'Estabelecidos ativos'} nos últimos {parametros.janelaRankingDias} dias
            {ultimaAtualizacao && <> · atualizado {formatarDataHora(ultimaAtualizacao).replace(/^(Hoje|Amanhã|Ontem)/, (x) => x.toLowerCase())}</>}
          </p>
          {porTurno && d?.turno && <p className="rk-turno">{textoTurno(d.turno)}</p>}
        </div>
        <button type="button" className="rk-guia" disabled={guia.enviando} onClick={() => guia.executar(baixarGuia)}>
          <span className="rk-selo-pi" aria-hidden>PI</span>
          <span>{guia.enviando ? 'Baixando…' : 'Como funciona'}<small>Guia em PDF{parametros.versaoCalculoPi !== null && ` · cálculo v${parametros.versaoCalculoPi.toFixed(1)}`}</small></span>
        </button>
      </div>
      {guia.erro && <div style={{ marginTop: '.75rem' }}><Erro>{guia.erro}</Erro></div>}


      {/* Abas estilo placar nas cores das divisões (as mesmas do guia do PI) */}
      <div className="rk-abas" role="group" aria-label="Divisão">
        {([null, ...DIVISOES] as (Divisao | null)[]).map((d) => (
          <button key={d ?? 'todas'} type="button" className={d ?? 'todas'} aria-pressed={divisao === d} onClick={() => setDivisao(d)}>
            <span className="aba">
              {d ? NOME_DIVISAO[d] : 'Todas'}
              <small>{pilotos(todas.filter((l) => !d || l.divisao === d).length)}</small>
            </span>
          </button>
        ))}
      </div>

      <div className="rk-barra-filtro">
        <button type="button" className="rk-bt-filtro" aria-expanded={caixaAberta} aria-controls="rk-caixa"
          onClick={() => (caixaAberta ? setCaixaAberta(false) : abrirFiltro())}>
          <svg viewBox="0 0 24 24" aria-hidden><path d="M3 5h18l-7 8v6l-4 2v-8z" /></svg>
          Filtrar
          {filtrosLigados > 0 && <span className="rk-contador" aria-label={`${filtrosLigados} filtros ligados`}>{filtrosLigados}</span>}
        </button>
        <span className="rk-resumo">
          {filtrosLigados
            ? `${achados.length} ${achados.length === 1 ? 'piloto encontrado' : 'pilotos encontrados'}`
            : restantes > 0 ? `Top ${visiveis.length} de ${daDivisao.length} pilotos` : pilotos(daDivisao.length)}
        </span>
      </div>
      {caixaAberta && (
        <div className="rk-caixa" id="rk-caixa">
          <label className="rk-rotulo" htmlFor="rk-busca">Piloto</label>
          <div className="rk-busca">
            <svg viewBox="0 0 24 24" aria-hidden><circle cx="11" cy="11" r="6" /><path d="M20 20l-4.5-4.5" /></svg>
            <input id="rk-busca" ref={campoBusca} type="search" placeholder="Buscar pelo ID da PSN" autoComplete="off"
              value={busca} onChange={(e) => setBusca(e.target.value)} />
          </div>
          <span className="rk-rotulo">Última corrida competitiva</span>
          <div className="rk-chips">
            <button type="button" aria-pressed={periodo === null} onClick={() => setPeriodo(null)}>Qualquer ({parametros.janelaRankingDias} dias)</button>
            {PERIODOS.map((p) => (
              <button key={p} type="button" aria-pressed={periodo === p} onClick={() => setPeriodo(p)}>Últimos {p} dias</button>
            ))}
          </div>
          <span className="rk-rotulo">Exibir</span>
          <div className="rk-chips">
            <button type="button" aria-pressed={limite === TOP} onClick={() => setLimite(TOP)}>Top {TOP}</button>
            <button type="button" aria-pressed={limite === Infinity} onClick={() => setLimite(Infinity)}>Todos</button>
          </div>
          <div className="rk-acoes">
            <button type="button" className="rk-limpar" onClick={limpar}>Limpar filtros</button>
            <button type="button" className="rk-aplicar" onClick={() => setCaixaAberta(false)}>Ver resultado</button>
          </div>
        </div>
      )}

      {carregando && !linhas ? <Carregando /> : erro ? <Erro>{erro}</Erro> : daDivisao.length === 0 ? (
        <Vazio acao={<Link to="/lobbies" className="botao secundario">Ver lobbies</Link>}>
          {todas.length ? 'Ninguém nesta divisão por enquanto.' : 'O ranking começa quando os primeiros pilotos correrem uma competitiva.'}
        </Vazio>
      ) : filtrosLigados ? (
        achados.length === 0 ? (
          <p className="rk-sub">Nenhum piloto com esse filtro. Tente outro nome ou um período maior.</p>
        ) : (
          <ol className="rk-lista">
            {achados.map((l) => (
              <li key={l.id} id={`rk-${l.id}`}>
                <Link to={`/piloto/${l.id}`} className={`rk-simples${eu(l)}`}>
                  <span className="rk-pos">{posicao(l)}{geral(l)}</span>
                  <Avatar caminho={l.avatar_caminho} nome={l.psn_id} tamanho={30} />
                  <span className="rk-nomes">
                    <b>{l.psn_id}</b>
                    <span className="rk-linha"><Divisao l={l} /><span className="rk-quando">{quando(l.ultima_competitiva_em)}</span></span>
                  </span>
                  <span className="rk-direita"><Pi pi={l.pi} /><Variacao v={l.variacao} /></span>
                </Link>
              </li>
            ))}
          </ol>
        )
      ) : (
        <div key={divisao ?? 'todas'}>
          <div className="rk-podio">
            {daDivisao.slice(0, 3).map((l, n) => (
              <Link key={l.id} id={`rk-${l.id}`} to={`/piloto/${l.id}`} className={`rk-card ${MEDALHAS[n]}${eu(l)}`}
                style={{ '--n': n } as CSSProperties}>
                <Banner l={l} />
                <span className="rk-medalha">{posicao(l)}<sup>º</sup>{geral(l)}</span>
                <span className="rk-card-linha">
                  <Avatar caminho={l.avatar_caminho} nome={l.psn_id} tamanho={n === 0 ? 46 : 34} />
                  <span className="rk-nomes"><b>{l.psn_id}</b><Divisao l={l} /></span>
                </span>
                <span className="rk-meta"><Variacao v={l.variacao} /><Pi pi={l.pi} /></span>
              </Link>
            ))}
          </div>
          {daDivisao.length > 3 && (
            <ol className="rk-lista">
              {visiveis.slice(3).map((l, n) => (
                <li key={l.id} id={`rk-${l.id}`} style={{ '--n': Math.min(n + 3, TOP) } as CSSProperties}>
                  <Link to={`/piloto/${l.id}`} className={`rk-faixa${eu(l)}`}>
                    <Banner l={l} />
                    <span className="rk-pos">{posicao(l)}{geral(l)}</span>
                    <Avatar caminho={l.avatar_caminho} nome={l.psn_id} tamanho={38} />
                    <span className="rk-nomes"><b>{l.psn_id}</b><Divisao l={l} /></span>
                    <span className="rk-direita"><Pi pi={l.pi} /><Variacao v={l.variacao} /></span>
                  </Link>
                </li>
              ))}
            </ol>
          )}
          {restantes > 0 ? (
            <div className="rk-fim">
              <span>Mostrando {visiveis.length} de {daDivisao.length} pilotos</span>
              <span className="rk-fim-botoes">
                <button type="button" className="botao secundario pequeno" onClick={() => setLimite((atual) => atual + MAIS)}>
                  Carregar mais {Math.min(MAIS, restantes)}
                </button>
                <button type="button" className="botao secundario pequeno" onClick={() => setLimite(Infinity)}>Ver todos</button>
              </span>
            </div>
          ) : limite > TOP && daDivisao.length > TOP && (
            <div className="rk-fim">
              <span className="rk-fim-botoes">
                <button type="button" className="botao secundario pequeno"
                  onClick={() => { setLimite(TOP); window.scrollTo({ top: 0, behavior: semMovimento() ? 'auto' : 'smooth' }); }}>
                  Mostrar só o top {TOP}
                </button>
              </span>
            </div>
          )}
        </div>
      )}

      {d && !divisao && !filtrosLigados && (d.inativos.length > 0 || d.semCorrida.length > 0) && (
        <div className="rk-fora">
          {d.inativos.length > 0 && (
            <ListaFora titulo={porTurno ? 'Inativos' : 'Fora do ranking'} pilotos={d.inativos}
              legenda={porTurno ? `Correram, mas não nos últimos ${parametros.janelaRankingDias} dias. Voltam ao correr uma competitiva.` : 'Provisórios ou sem competitiva na janela do ranking.'} />
          )}
          {d.semCorrida.length > 0 && (
            <ListaFora titulo="Ainda sem corrida" pilotos={d.semCorrida}
              legenda={`Nunca correram uma competitiva. A primeira já coloca no ranking${porTurno ? '' : ' (depois do provisório)'}.`} />
          )}
        </div>
      )}

      {piloto && linhas && (
        <MinhaPosicao meu={meu} todas={todas} onTocar={tocarMinha} />
      )}
    </div>
  );
}

function Divisao({ l }: { l: LinhaRanking }) {
  const mostrarProvisorio = useMostrarProvisorio();
  return <DivisaoRanking divisao={l.divisao} provisorio={mostrarProvisorio && l.status_pi === 'provisorio'} percentual={l.percentual} />;
}

/** Fora do ranking, sem posição numerada; recolhida, porque pode ser longa. */
function ListaFora({ titulo, legenda, pilotos: lista }: { titulo: string; legenda: string; pilotos: ForaDoRanking[] }) {
  return (
    <details className="rk-fora-grupo">
      <summary>{titulo} <small>{pilotos(lista.length)}</small></summary>
      <p className="rk-sub">{legenda}</p>
      <ul className="rk-lista">
        {lista.map((p) => (
          <li key={p.id}>
            <Link to={`/piloto/${p.id}`} className="rk-simples">
              <span className="rk-pos">—</span>
              <Avatar caminho={p.avatar_caminho} nome={p.psn_id} tamanho={30} />
              <span className="rk-nomes">
                <b>{p.psn_id}</b>
                {p.ultima_competitiva_em && <span className="rk-quando">última competitiva {quando(p.ultima_competitiva_em)}</span>}
              </span>
              <span className="rk-direita"><Pi pi={p.pi} /></span>
            </Link>
          </li>
        ))}
      </ul>
    </details>
  );
}

/** Barra fixa "Sua posição"; fora do ranking, diz o que falta para entrar (ou voltar). */
function MinhaPosicao({ meu, todas, onTocar }: { meu: LinhaRanking | undefined; todas: LinhaRanking[]; onTocar: () => void }) {
  const { piloto, parametros } = useSessao();
  if (!piloto) return null;
  if (!meu) {
    const faltam = parametros.corridasAteEstabelecido - piloto.corridas_competitivas;
    const correu = piloto.corridas_competitivas > 0 && piloto.ultima_competitiva_em;
    const texto = parametros.modoDivisao !== 1 && piloto.status_pi === 'provisorio'
      ? `Faltam ${faltam} ${faltam === 1 ? 'competitiva' : 'competitivas'} para entrar no ranking`
      : correu ? 'Corra uma competitiva para voltar ao ranking' : 'Corra uma competitiva para entrar no ranking';
    return (
      <div className="rk-minha">
        <span className="rk-pos">—</span>
        <Avatar caminho={piloto.avatar_caminho} nome={piloto.psn_id} tamanho={30} />
        <span><b>Fora do ranking</b><small>{texto}</small></span>
        <Pi pi={piloto.pi} />
      </div>
    );
  }
  // Quem está logo acima: o menor PI maior que o meu.
  const acima = todas.filter((l) => l.pi > meu.pi).reduce<LinhaRanking | null>((m, l) => (!m || l.pi < m.pi ? l : m), null);
  return (
    <button type="button" className="rk-minha" onClick={onTocar}>
      <span className="rk-pos">{meu.posicao}º</span>
      <Avatar caminho={meu.avatar_caminho} nome={meu.psn_id} tamanho={30} />
      <span>
        <b>Sua posição</b>
        <small>{acima ? `Faltam ${Math.max(1, Math.ceil(acima.pi - meu.pi))} PI para o ${acima.posicao}º` : 'Você lidera o ranking'}</small>
      </span>
      <Pi pi={meu.pi} />
    </button>
  );
}
