import { useState } from 'react';
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { ehAdministrador, useSessao, useVerPi } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDataHora, formatarDia, formatarHora, formatarPI, tempoRelativo } from '../lib/formato';
import { estiloDestaque } from '../lib/paddock';
import { nomeCurtoDaPista } from '../lib/pistas';
import {
  DIVISOES, NOME_ACESSO, vagasDoCampeonato, bloqueioDaInscricao, lobbiesPorEtapa, listaDivisoes, planoParaFiltro, textoDivisoes, textoPlanos, type NumeroLobby,
  abrirHorarioCampeonato, cancelarInscricaoCampeonato, carregarCampeonato, encerrarCampeonato, excluirRascunhoCampeonato, fecharInscricoesCampeonato,
  inscreverCampeonato, nomeDoLobby, publicarCampeonato, situacaoCampeonato,
  NOME_MODO_DUPLA, agruparDuplas, cancelarConviteDuplaCampeonato, convidarDuplaCampeonato, desfazerDuplaCampeonato, duplasAbertas,
  montarDuplaCampeonato, responderConviteDuplaCampeonato,
  type DadosCampeonato, type InscritoCampeonato, type LinhaClassificacao, type LobbyDaEtapa,
} from '../lib/campeonato';
import { BotaoConfirmar, Carregando, Erro, LinkPiloto, Vazio } from '../componentes/comuns';
import { Avatar } from '../componentes/Avatar';
import { Escudo } from '../componentes/Escudo';
import { CartaoExposicaoPinturas } from '../componentes/CartaoExposicaoPinturas';

type IdAba = 'classificacao' | 'duplas' | 'etapas' | 'inscritos' | 'regras';
const ABAS: { id: IdAba; rotulo: string }[] = [
  { id: 'classificacao', rotulo: 'Classificação' },
  { id: 'duplas', rotulo: 'Duplas' },
  { id: 'etapas', rotulo: 'Etapas' },
  { id: 'inscritos', rotulo: 'Inscritos' },
  { id: 'regras', rotulo: 'Regras' },
];

type EstadoEtapa = 'encerrada' | 'cancelada' | 'completar' | 'proxima' | 'agendada' | 'resultado';
const NOME_ESTADO_ETAPA: Record<EstadoEtapa, string> = {
  encerrada: 'Encerrada', cancelada: 'Cancelada', completar: 'A completar', proxima: 'Próxima', agendada: 'Agendada', resultado: 'Aguardando resultado',
};

interface Etapa { n: number; lobbies: LobbyDaEtapa[]; estado: EstadoEtapa; inicio: string; pista: string }

/** Junta os lobbies de cada etapa e diz em que pé ela está. */
function montarEtapas(lobbies: LobbyDaEtapa[], agora: number): Etapa[] {
  const numeros = [...new Set(lobbies.map((l) => l.etapa))].sort((a, b) => a - b);
  let achouProxima = false;
  return numeros.map((n) => {
    const doNumero = lobbies.filter((l) => l.etapa === n);
    // Lobby 2 cancelado por falta de pilotos não conta para o estado da etapa.
    const vivos = doNumero.filter((l) => l.lobby.estado !== 'cancelado');
    const base = vivos.length ? vivos : doNumero;
    const inicio = base.map((l) => l.lobby.horario_largada).sort()[0];
    let estado: EstadoEtapa;
    if (!vivos.length) estado = 'cancelada';
    else if (vivos.every((l) => l.lobby.estado === 'publicado')) estado = 'encerrada';
    else if (vivos.every((l) => new Date(l.lobby.horario_largada).getTime() <= agora || l.lobby.estado === 'publicado')) estado = 'resultado';
    else if (vivos.some((l) => l.a_completar)) estado = 'completar';
    else estado = 'agendada';
    const futura = estado === 'agendada' || estado === 'completar';
    const proxima = futura && !achouProxima;
    if (futura) achouProxima = true;
    return { n, lobbies: base, estado: proxima && estado === 'agendada' ? 'proxima' : estado, inicio, pista: base[0].lobby.pista };
  });
}

/**
 * Página do campeonato do paddock (seção 38): só membros e o administrador. Inscrição,
 * próxima etapa, classificação (por divisão no Ouro/Prata), etapas, inscritos e regras.
 */
export function CampeonatoPagina() {
  const { id = '' } = useParams();
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregarCampeonato(id), [id]);
  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d) {
    return (
      <Vazio acao={<Link to="/paddocks" className="botao">Ver paddocks</Link>}>
        Campeonato não encontrado. A página do campeonato é dos membros do paddock (a não ser no campeonato aberto a todos).
      </Vazio>
    );
  }
  if (situacaoCampeonato(d.campeonato) === 'rascunho') return <Rascunho d={d} onMudou={() => recarregar(true)} />;
  return <><PuxarParaAtualizar aoAtualizar={() => recarregar(true)} /><Pagina d={d} onMudou={() => recarregar(true)} /></>;
}

/** Selos de quem participa: "Aberto a todos", "Só apoiadores" e o filtro das divisões. */
function SelosQuem({ d }: { d: DadosCampeonato }) {
  const c = d.campeonato;
  const div = textoDivisoes(c.divisoes);
  const pl = textoPlanos(c.planos);
  return (
    <>
      {c.acesso !== 'membros' && <span className="selo">{NOME_ACESSO[c.acesso]}</span>}
      {div && <span className="selo">Só {div}</span>}
      {pl && <span className="selo">Plano {pl}</span>}
    </>
  );
}

/**
 * Rascunho (seção 38.13): só a organização vê. A prévia mostra as etapas como vão ficar;
 * o líder altera, publica (os lobbies são agendados e os membros avisados) ou exclui.
 */
function Rascunho({ d, onMudou }: { d: DadosCampeonato; onMudou: () => void }) {
  const { piloto } = useSessao();
  const navegar = useNavigate();
  const acao = useAcao();
  const { campeonato: c, paddock, previa } = d;
  const souLider = ehAdministrador(piloto) || paddock.lider_id === piloto?.id;
  const dois = c.separacao !== null;
  const nLobbies = lobbiesPorEtapa(c.pilotos);

  return (
    <div className="pagina-paddock cp-pagina" style={estiloDestaque(paddock)}>
      <header className="cp-topo">
        <Link to={`/paddock/${paddock.id}?aba=campeonato`} className="cp-paddock">
          <span aria-hidden>‹</span>
          <Escudo caminho={paddock.escudo_caminho} sigla={paddock.sigla} tamanho={32} />
          <span>{paddock.nome}</span>
        </Link>
        <h1>{c.nome}</h1>
        <span className="linha-acoes">
          <span className="selo papel">Rascunho</span>
          <span className="selo">{c.categoria} · BoP</span>
          <span className="selo">
            {vagasDoCampeonato(c)} pilotos{dois ? (c.separacao === 'pi' ? ` · ${listaDivisoes(nLobbies)}` : ` · ${nLobbies} lobbies`) : ''}
          </span>
          <SelosQuem d={d} />
        </span>
      </header>

      <div className="fundo-paddock">
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <p className="aviso atencao">
          Prévia: só a organização do paddock vê. Os pilotos não veem nada até o campeonato ser publicado; aí os lobbies das etapas
          são agendados{c.avisar ? ' e os membros são avisados' : ''}.
        </p>

        <section className="caixa painel-aba pilha">
          <h2>Etapas</h2>
          <ul className="cp-etapas">
            {previa.map((e) => {
              const cfg = e.configuracoes ?? {};
              const regras = cfg.regras_host?.length ?? 0;
              const detalhes = [
                e.molde ? `Molde: ${e.molde}` : null,
                e.regiao,
                cfg.voltas ? `${cfg.voltas} voltas` : cfg.duracao_min ? `${cfg.duracao_min} min` : null,
                regras ? `${regras} regra${regras > 1 ? 's' : ''} do host` : null,
              ].filter(Boolean).join(' · ');
              return (
                <li key={e.etapa}>
                  <span className="cp-num" aria-label={`Etapa ${e.etapa}`}>{e.etapa}</span>
                  <span className="cp-etapa-info">
                    <b>{e.pista ? nomeCurtoDaPista(e.pista) : 'Pista a definir'}</b>
                    <small>
                      {formatarDia(e.lobbies[0].inicio)} · {e.lobbies.map((l) => `${dois ? `${nomeDoLobby(c.separacao, l.numero)} ` : ''}${formatarHora(l.inicio)}`).join(' · ')}
                    </small>
                    {detalhes && <small className="muito-fraco">{detalhes}</small>}
                  </span>
                  <span className={`cp-estado ${e.pista ? 'agendada' : 'completar'}`}>{e.pista ? 'Prévia' : 'A completar'}</span>
                </li>
              );
            })}
          </ul>
          <small className="muito-fraco">
            Inscrições {c.inscricoes_ate ? `até ${formatarDataHora(c.inscricoes_ate).toLowerCase()}` : 'até 1 h antes da 1ª etapa'}
            {' · '}{NOME_ACESSO[c.acesso]}{textoDivisoes(c.divisoes) ? ` · só ${textoDivisoes(c.divisoes)}` : ''}
            {textoPlanos(c.planos) ? ` · só o plano ${textoPlanos(c.planos)}` : ''}
            {' · pontos '}{c.pontos.slice(0, 6).join(', ')}{c.pontos.length > 6 ? '…' : ''}
            {c.regras.length ? ` · ${c.regras.length} regra${c.regras.length > 1 ? 's' : ''} específica${c.regras.length > 1 ? 's' : ''}` : ''}
          </small>
        </section>

        {c.regras.length > 0 && (
          <section className="caixa painel-aba pilha">
            <h2>Regras específicas</h2>
            <ol className="cp-lista-regras">{c.regras.map((r, i) => <li key={i}>{r}</li>)}</ol>
          </section>
        )}

        {souLider ? (
          <div className="pilha">
            <BotaoConfirmar classe="botao largo" desabilitado={acao.enviando} confirmar="Publicar mesmo"
              onConfirmar={async () => { if (await acao.executar(() => publicarCampeonato(c.id))) onMudou(); }}>
              Publicar campeonato
            </BotaoConfirmar>
            <Link to={`/paddock/${paddock.id}/campeonato/novo?rascunho=${c.id}`} className="botao secundario largo">Alterar o rascunho</Link>
            <BotaoConfirmar classe="link-botao" desabilitado={acao.enviando} confirmar="Excluir mesmo"
              onConfirmar={async () => {
                if (await acao.executar(() => excluirRascunhoCampeonato(c.id))) navegar(`/paddock/${paddock.id}?aba=campeonato`, { replace: true });
              }}>
              Excluir rascunho
            </BotaoConfirmar>
          </div>
        ) : (
          <p className="fraco pequeno">Só o líder do paddock altera, publica ou exclui o rascunho.</p>
        )}
      </div>
    </div>
  );
}

function Pagina({ d, onMudou }: { d: DadosCampeonato; onMudou: () => void }) {
  const { piloto, parametros } = useSessao();
  const verPi = useVerPi();
  const acao = useAcao();
  const [busca, setBusca] = useSearchParams();
  const { campeonato: c, paddock, lobbies, inscritos, classificacao } = d;
  const situacao = situacaoCampeonato(c);
  const dois = c.separacao !== null;
  const porDivisao = c.separacao === 'pi';
  const agora = Date.now();
  const etapas = montarEtapas(lobbies, agora);
  const minha = inscritos.find((i) => i.piloto_id === piloto?.id) ?? null;
  const souLider = ehAdministrador(piloto) || paddock.lider_id === piloto?.id;
  // Quem pode participar e o filtro de divisão (seção 38.13; o banco confere de novo).
  const bloqueio = minha ? null : bloqueioDaInscricao(c, {
    souMembro: d.souMembro, souApoiador: d.souApoiador, divisao: piloto?.divisao,
    xbox: piloto?.plataforma === 'xbox', admin: ehAdministrador(piloto), plano: planoParaFiltro(piloto),
  });

  // A aba Duplas só existe no campeonato em dupla (seção 38.17).
  const abas = ABAS.filter((a) => a.id !== 'duplas' || !!c.dupla);
  const aba: IdAba = abas.find((a) => a.id === busca.get('aba'))?.id ?? (situacao === 'inscricoes' ? 'inscritos' : 'classificacao');
  const [verDuplas, setVerDuplas] = useState(!!c.dupla);
  // Na classificação por divisão, abre na divisão do piloto.
  const [grupo, setGrupo] = useState<NumeroLobby>(porDivisao && minha?.numero ? minha.numero : 1);
  // Lobbies por etapa (até 4, seção 38.12): com a separação por PI, uma divisão por lobby.
  const nLobbies = lobbiesPorEtapa(c.pilotos);

  const executar = async (fn: () => Promise<unknown>) => { if (await acao.executar(fn)) onMudou(); };

  const titulares = inscritos.filter((i) => !i.reserva);
  const reservas = inscritos.filter((i) => i.reserva);
  const feitas = etapas.filter((e) => e.estado === 'encerrada').length;
  const seguinte = etapas.find((e) => e.estado === 'proxima' || e.estado === 'completar' || e.estado === 'resultado') ?? null;
  const meuLobby = (e: Etapa) => e.lobbies.find((l) => l.numero === (minha?.numero ?? 1)) ?? e.lobbies[0];
  const campeoes = situacao === 'terminado' ? classificacao.filter((l) => l.posicao === 1 && l.pontos > 0) : [];

  let painel;
  if (aba === 'classificacao') {
    const linhas = classificacao.filter((l) => l.grupo === (porDivisao ? grupo : 1));
    const comResultado = etapas.filter((e) => linhas.some((l) => l.etapas[e.n]));
    const linhasDuplas = d.classificacaoDuplas.filter((l) => l.grupo === (porDivisao ? grupo : 1));
    const comResultadoDuplas = etapas.filter((e) => linhasDuplas.some((l) => l.etapas[e.n]));
    painel = (
      <>
        {c.dupla && (
          <div className="segmentos cl-seg" role="tablist" aria-label="Classificação">
            <button type="button" role="tab" aria-selected={verDuplas} aria-pressed={verDuplas} onClick={() => setVerDuplas(true)}>Duplas</button>
            <button type="button" role="tab" aria-selected={!verDuplas} aria-pressed={!verDuplas} onClick={() => setVerDuplas(false)}>Pilotos</button>
          </div>
        )}
        {porDivisao && (
          <div className="segmentos cl-seg cp-divisoes" role="tablist" aria-label="Divisão">
            {DIVISOES.slice(0, nLobbies).map((nome, k) => {
              const n = (k + 1) as NumeroLobby;
              return (
                <button key={nome} type="button" role="tab" className={nome.toLowerCase()} aria-selected={grupo === n} aria-pressed={grupo === n}
                  onClick={() => setGrupo(n)}>{nome}</button>
              );
            })}
          </div>
        )}
        {situacao === 'inscricoes' ? (
          <p className="fraco">A classificação aparece quando as inscrições fecharem.</p>
        ) : c.dupla && verDuplas ? (
          linhasDuplas.length === 0 ? <p className="fraco">Nenhuma dupla {porDivisao ? 'nesta divisão' : 'formada'} ainda.</p> : (
            <>
              <div className="cp-rolagem">
                <table className="tabela cp-classificacao">
                  <thead>
                    <tr>
                      <th>Pos</th>
                      <th>Dupla</th>
                      {comResultadoDuplas.map((e) => <th key={e.n} className="num" title={`Etapa ${e.n}`}>E{e.n}</th>)}
                      <th className="num">Pts</th>
                    </tr>
                  </thead>
                  <tbody>
                    {linhasDuplas.map((l) => (
                      <tr key={l.dupla} className={l.pilotos.some((p) => p.piloto_id === piloto?.id) ? 'eu' : undefined}>
                        <td className={`cp-pos p${l.posicao}`}>{l.posicao}</td>
                        <td>
                          <span className="cp-dupla">
                            {l.pilotos.map((p) => (
                              <span key={p.piloto_id} className="cp-piloto">
                                <Avatar caminho={p.avatar_caminho} nome={p.psn_id} tamanho={24} />
                                <LinkPiloto id={p.piloto_id} psn={p.psn_id} />
                                <small className="muito-fraco">{p.pontos}</small>
                              </span>
                            ))}
                          </span>
                        </td>
                        {comResultadoDuplas.map((e) => <td key={e.n} className="num cp-etapa-pos">{l.etapas[e.n]?.pts ?? '—'}</td>)}
                        <td className="num"><b>{l.pontos}</b></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              <small className="muito-fraco">
                {comResultadoDuplas.length ? 'E1, E2…: pontos da dupla em cada etapa. ' : 'Nenhuma etapa com resultado ainda. '}
                A dupla soma os pontos dos dois. Desempate: mais vitórias, melhor resultado e a inscrição mais antiga.
              </small>
            </>
          )
        ) : linhas.length === 0 ? (
          <p className="fraco">Ninguém nesta {porDivisao ? 'divisão' : 'classificação'}.</p>
        ) : (
          <>
            <div className="cp-rolagem">
              <table className="tabela cp-classificacao">
                <thead>
                  <tr>
                    <th>Pos</th>
                    <th>Piloto</th>
                    {comResultado.map((e) => <th key={e.n} className="num" title={`Etapa ${e.n}`}>E{e.n}</th>)}
                    <th className="num">Pts</th>
                  </tr>
                </thead>
                <tbody>
                  {linhas.map((l) => (
                    <tr key={l.piloto_id} className={l.piloto_id === piloto?.id ? 'eu' : undefined}>
                      <td className={`cp-pos p${l.posicao}`}>{l.posicao}</td>
                      <td>
                        <span className="cp-piloto">
                          <Avatar caminho={l.avatar_caminho} nome={l.psn_id} tamanho={28} />
                          <LinkPiloto id={l.piloto_id} psn={l.psn_id} />
                        </span>
                      </td>
                      {comResultado.map((e) => <td key={e.n} className="num cp-etapa-pos">{textoDaEtapa(l, e.n)}</td>)}
                      <td className="num"><b>{l.pontos}</b></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <small className="muito-fraco">
              {comResultado.length ? 'E1, E2…: posição em cada etapa; “—” é falta. ' : 'Nenhuma etapa com resultado ainda. '}
              Desempate: mais vitórias, melhor resultado e quem se inscreveu antes.
            </small>
          </>
        )}
      </>
    );
  } else if (aba === 'duplas') {
    painel = <Duplas d={d} souLider={souLider} meuId={piloto?.id ?? null} onMudou={onMudou} />;
  } else if (aba === 'etapas') {
    painel = (
      <ul className="cp-etapas">
        {etapas.map((e) => {
          const vencedores = e.estado === 'encerrada' ? vencedoresDaEtapa(classificacao, e.n, c.separacao) : '';
          return (
            <li key={e.n}>
              <span className="cp-num" aria-label={`Etapa ${e.n}`}>{e.n}</span>
              <span className="cp-etapa-info">
                <b>{e.estado === 'completar' && e.pista === 'A definir' ? 'Pista a definir' : nomeCurtoDaPista(e.pista)}</b>
                <small>
                  {formatarDia(e.inicio)} · {e.lobbies.map((l) => `${dois ? `${nomeDoLobby(c.separacao, l.numero)} ` : ''}${formatarHora(l.lobby.horario_largada)}`).join(' · ')}
                </small>
                {vencedores && <small>{vencedores}</small>}
              </span>
              <span className={`cp-estado ${e.estado}`}>{NOME_ESTADO_ETAPA[e.estado]}</span>
              <span className="cp-etapa-links">
                {e.lobbies.map((l) => (
                  <Link key={l.lobby_id} to={`/lobby/${l.lobby_id}`} className="link-botao">
                    {dois ? `Lobby ${nomeDoLobby(c.separacao, l.numero)?.replace('Lobby ', '')}` : 'Abrir o lobby'}
                  </Link>
                ))}
              </span>
            </li>
          );
        })}
      </ul>
    );
  } else if (aba === 'inscritos') {
    const seloDe = (numero: number | null) => (dois && numero ? nomeDoLobby(c.separacao, numero) : null);
    painel = (
      <>
        <p className="fraco pequeno">
          {titulares.length} de {vagasDoCampeonato(c)} vagas{reservas.length ? ` · ${reservas.length} na reserva` : ''}
          {c.inscricoes_fechadas_em
            ? ` · ${dois ? 'divisão feita' : 'inscrições fechadas'} ${formatarDia(c.inscricoes_fechadas_em).toLowerCase()}`
            : inscritos.length > vagasDoCampeonato(c) ? ' · quem passar das vagas fica na reserva' : ''}
        </p>
        {inscritos.length === 0 ? <p className="fraco">Ninguém se inscreveu ainda.</p> : (
          <ul className="lista-membros">
            {[...titulares, ...reservas].map((i, n) => (
              <li key={i.piloto_id}>
                <Avatar caminho={i.piloto.avatar_caminho} nome={i.piloto.psn_id} tamanho={32} />
                <span className="texto">
                  <b><LinkPiloto id={i.piloto_id} psn={i.piloto.psn_id} /></b>
                  <small className="muito-fraco">
                    {n + 1}º a se inscrever{i.piloto_id === piloto?.id ? ' · você' : ''}
                    {verPi && (i.piloto.corridas_competitivas > 0 ? ` · ${formatarPI(i.pi_na_divisao ?? i.piloto.pi)} PI` : ' · sem PI')}
                    {c.dupla && i.dupla != null && !i.reserva
                      ? ` · dupla com ${inscritos.find((o) => o.dupla === i.dupla && o.piloto_id !== i.piloto_id)?.piloto.psn_id ?? '?'}` : ''}
                  </small>
                </span>
                {i.reserva ? <span className="selo">Reserva</span>
                  : seloDe(i.numero) && <span className={`selo cp-div d${i.numero}${porDivisao ? ' pi' : ''}`}>{seloDe(i.numero)}</span>}
              </li>
            ))}
          </ul>
        )}
      </>
    );
  } else {
    painel = (
      <>
        <h2>Pontos</h2>
        <p className="cp-pontos">
          {c.pontos.map((p, i) => <span key={i}><small>{i + 1}º</small><b>{p}</b></span>)}
        </p>
        <small className="muito-fraco">
          {c.pontuacao === 'padrao' ? 'Pontuação padrão. ' : 'Pontuação por posição. '}
          Daí em diante, 0. DNF, DSQ e falta valem 0. Os pontos são só do campeonato: não mexem no PI.
          {porDivisao ? ' Cada divisão tem a sua classificação e o seu campeão.' : ''}
        </small>
        <h2>Regras específicas</h2>
        {c.regras.length === 0 ? <p className="fraco">Nenhuma regra específica.</p> : (
          <ol className="cp-lista-regras">{c.regras.map((r, i) => <li key={i}>{r}</li>)}</ol>
        )}
        <small className="muito-fraco">Valem em todas as etapas, junto com as regras do host de cada lobby.</small>
      </>
    );
  }

  return (
    <div className="pagina-paddock cp-pagina" style={estiloDestaque(paddock)}>
      <header className="cp-topo">
        <Link to={`/paddock/${paddock.id}?aba=campeonato`} className="cp-paddock">
          <span aria-hidden>‹</span>
          <Escudo caminho={paddock.escudo_caminho} sigla={paddock.sigla} tamanho={32} />
          <span>{paddock.nome}</span>
        </Link>
        <h1>{c.nome}</h1>
        <span className="linha-acoes">
          <span className="selo">{c.categoria} · BoP</span>
          <span className="selo papel">
            {situacao === 'terminado' ? 'Terminado' : situacao === 'inscricoes' ? 'Inscrições abertas' : `${feitas} de ${c.etapas} etapas`}
          </span>
          <span className="selo">
            {vagasDoCampeonato(c)} pilotos{dois ? (porDivisao ? ` · ${listaDivisoes(nLobbies)}` : ` · ${nLobbies} lobbies`) : ''}{c.dupla ? ' · em dupla' : ''}
          </span>
          <SelosQuem d={d} />
        </span>
      </header>

      <div className="fundo-paddock">
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <CartaoExposicaoPinturas campeonato={c.id} />

        {campeoes.length > 0 && (
          <div className="cp-campeao">
            <span aria-hidden>🏆</span>
            <span>
              {campeoes.map((l) => (
                <b key={l.piloto_id}>
                  {porDivisao ? `${nomeDoLobby('pi', l.grupo)}: ` : ''}<LinkPiloto id={l.piloto_id} psn={l.psn_id} /> · {l.pontos} pts
                </b>
              ))}
              <small>{campeoes.length > 1 ? 'Campeões' : 'Campeão'} · terminou {formatarDia(c.encerrado_em!).toLowerCase()}</small>
            </span>
          </div>
        )}
        {situacao === 'terminado' && campeoes.length === 0 && (
          <p className="aviso">Campeonato encerrado {formatarDia(c.encerrado_em!).toLowerCase()}.</p>
        )}

        {/* Inscrição: aberta até o prazo; depois, onde o piloto corre */}
        {situacao === 'inscricoes' && (
          <section className="caixa pilha cp-inscricao">
            <span className="rotulo-linha">Inscrições até {formatarDataHora(c.inscricoes_ate!).toLowerCase()} ({tempoRelativo(c.inscricoes_ate!)})</span>
            <p>
              <b>{inscritos.length} de {vagasDoCampeonato(c)}</b> vagas.{' '}
              {minha
                ? dois
                  ? `Você está inscrito. Quando as inscrições fecharem, o sistema divide os ${nLobbies} horários ${porDivisao ? 'por PI' : 'pela ordem de inscrição'} e põe você no grid do seu lobby em todas as etapas (o horário pode mudar até lá); no dia, é só confirmar presença.`
                  : minha.reserva
                    ? 'Você está na reserva: as vagas já estão ocupadas. Se alguém sair, você sobe e entra no grid de todas as etapas.'
                    : 'Você está inscrito e já está no grid de todas as etapas. No dia, é só confirmar presença.'
                : 'Inscreva-se uma vez e corra todas as etapas. Passando das vagas, vale a ordem de inscrição e o resto fica na reserva.'}
            </p>
            <small className="fraco">
              Quem participa: {NOME_ACESSO[c.acesso].toLowerCase()}{textoDivisoes(c.divisoes) ? `, só ${textoDivisoes(c.divisoes)}` : ', todas as divisões'}
              {textoPlanos(c.planos) ? `, só o plano ${textoPlanos(c.planos)}` : ''}.
              {c.acesso === 'aberto' && !d.souMembro ? ' Você corre as etapas sem precisar entrar no paddock.' : ''}
            </small>
            {bloqueio && <p className="aviso atencao">{bloqueio}</p>}
            <div className="linha-acoes">
              {minha ? (
                <BotaoConfirmar classe="botao secundario" desabilitado={acao.enviando} confirmar="Sair do campeonato"
                  onConfirmar={() => executar(() => cancelarInscricaoCampeonato(c.id))}>
                  Cancelar inscrição
                </BotaoConfirmar>
              ) : !bloqueio && (
                <button type="button" className="botao" disabled={acao.enviando} onClick={() => executar(() => inscreverCampeonato(c.id))}>
                  Inscrever-me
                </button>
              )}
            </div>
          </section>
        )}
        {situacao === 'andamento' && (
          <p className="aviso ok">
            {!minha ? 'Você não está inscrito neste campeonato. As inscrições já fecharam.'
              : minha.reserva ? 'Você ficou na reserva: as vagas já estavam ocupadas quando as inscrições fecharam.'
                : dois ? `Você corre no ${porDivisao ? 'lobby ' : ''}${nomeDoLobby(c.separacao, minha.numero ?? 1)}, a temporada toda. No dia de cada etapa, confirme presença no lobby.`
                  : 'Você está no grid de todas as etapas. No dia de cada uma, confirme presença no lobby.'}
          </p>
        )}

        {/* Próxima etapa */}
        {situacao !== 'terminado' && seguinte && (
          <section className={`cp-proxima${seguinte.estado === 'completar' ? ' completar' : ''}`}>
            <span className="cp-proxima-cab">
              <b>{seguinte.estado === 'resultado' ? 'Aguardando resultado' : 'Próxima'} · Etapa {seguinte.n}</b>
              <small>{formatarDia(seguinte.inicio)}</small>
            </span>
            <strong>{seguinte.pista === 'A definir' ? 'Pista a definir' : seguinte.pista}</strong>
            <div className="cp-horarios">
              {seguinte.lobbies.map((l) => {
                const meu = !!minha && !minha.reserva && (minha.numero ?? 1) === l.numero && situacao === 'andamento';
                return (
                  <Link key={l.lobby_id} to={`/lobby/${l.lobby_id}`} className={`${dois ? `d${l.numero}${porDivisao ? ' pi' : ''}` : ''}${meu ? ' meu' : ''}`}>
                    <small>{dois ? nomeDoLobby(c.separacao, l.numero) : 'Lobby'}{meu && dois ? ' · seu lobby' : ''}</small>
                    <b>{formatarHora(l.lobby.horario_largada)}</b>
                  </Link>
                );
              })}
            </div>
            {seguinte.estado === 'completar' ? (
              <small className="cl-falta">
                Etapa a completar: falta definir a pista.{' '}
                {d.podeGerir
                  ? <Link to={`/lobby/${seguinte.lobbies.find((l) => l.a_completar)?.lobby_id}/editar`}>Completar em Editar lobby</Link>
                  : 'A confirmação de presença só abre depois que a organização definir.'}
              </small>
            ) : seguinte.estado === 'proxima' && minha && !minha.reserva && situacao === 'andamento' ? (
              <Link to={`/lobby/${meuLobby(seguinte).lobby_id}`} className="botao largo">Abrir o meu lobby</Link>
            ) : null}
          </section>
        )}

        <div className="abas cp-abas" role="tablist" aria-label="Seções do campeonato">
          {abas.map((a) => (
            <button key={a.id} type="button" role="tab" aria-selected={aba === a.id}
              onClick={() => setBusca({ aba: a.id }, { replace: true })}>{a.rotulo}</button>
          ))}
        </div>
        <section className="caixa painel-aba pilha" role="tabpanel">{painel}</section>

        {/* Organização: líder, moderadores com "gerenciar lobby" e administrador */}
        {d.podeGerir && situacao !== 'terminado' && (
          <details className="gerenciar">
            <summary>Gerenciar campeonato</summary>
            <div className="gerenciar-corpo">
              {situacao === 'inscricoes' && (
                <div className="pilha" style={{ gap: '.4rem' }}>
                  <span className="rotulo-campo">Fechar inscrições agora</span>
                  <small className="fraco">
                    {dois ? `Define titulares e reservas, separa os ${nLobbies} lobbies e põe cada piloto no grid das etapas.` : 'Encerra as inscrições (os titulares já estão no grid das etapas).'} Não dá para reabrir.
                    Sem isso, fecham sozinhas {formatarDataHora(c.inscricoes_ate!).toLowerCase()}.
                  </small>
                  <div>
                    <BotaoConfirmar classe="botao secundario" desabilitado={acao.enviando} confirmar="Fechar mesmo"
                      onConfirmar={() => executar(() => fecharInscricoesCampeonato(c.id))}>
                      Fechar inscrições
                    </BotaoConfirmar>
                  </div>
                </div>
              )}
              {situacao === 'inscricoes' && souLider && nLobbies < 4 && (ehAdministrador(piloto) || parametros.moduloCampeonatoNovoHorario >= 1) && (
                <NovoHorario d={d} desabilitado={acao.enviando}
                  onAbrir={(horarios, separacao, avisar) => executar(() => abrirHorarioCampeonato(c.id, horarios, separacao, avisar))} />
              )}
              <div className="pilha" style={{ gap: '.4rem' }}>
                <span className="rotulo-campo">Etapas</span>
                <small className="fraco">
                  Cada etapa é um lobby do paddock: a pista e as configurações mudam em Editar lobby, a data em Adiar, e o resultado é publicado pelo host do lobby, como em qualquer corrida.
                </small>
              </div>
              {souLider && (
                <div className="pilha" style={{ gap: '.4rem' }}>
                  <span className="rotulo-campo">Encerrar campeonato</span>
                  <small className="fraco">
                    Termina agora, com a classificação como está. As etapas que ainda não começaram são canceladas e os membros são avisados.
                  </small>
                  <div>
                    <BotaoConfirmar desabilitado={acao.enviando} confirmar="Encerrar mesmo"
                      onConfirmar={() => executar(() => encerrarCampeonato(c.id))}>
                      Encerrar campeonato
                    </BotaoConfirmar>
                  </div>
                </div>
              )}
            </div>
          </details>
        )}
      </div>
    </div>
  );
}

/** Posição do piloto na etapa: "3º", "DNF", ou "—" se faltou. */
/** Aba Duplas (seção 38.17): a minha dupla, convites, o líder montando e a lista das duplas. */
function Duplas({ d, souLider, meuId, onMudou }: { d: DadosCampeonato; souLider: boolean; meuId: string | null; onMudou: () => void }) {
  const acao = useAcao();
  const { campeonato: c, inscritos, convites } = d;
  const [escolhido, setEscolhido] = useState('');
  const [parA, setParA] = useState('');
  const [parB, setParB] = useState('');
  const executar = async (fn: () => Promise<unknown>) => {
    if (await acao.executar(fn)) { setEscolhido(''); setParA(''); setParB(''); onMudou(); }
  };
  const dois = c.separacao !== null;
  const abertas = duplasAbertas(c);
  const { duplas, semPar } = agruparDuplas(inscritos);
  const psn = (id: string) => inscritos.find((i) => i.piloto_id === id)?.piloto.psn_id ?? '?';
  const eu = inscritos.find((i) => i.piloto_id === meuId && !i.reserva) ?? null;
  const parceiro = eu?.dupla != null ? inscritos.find((i) => i.dupla === eu.dupla && i.piloto_id !== eu.piloto_id) ?? null : null;
  const enviado = convites.find((v) => v.de_id === meuId) ?? null;
  const recebido = convites.find((v) => v.para_id === meuId) ?? null;
  // Pode receber convite: sem par, não sou eu e ninguém mais está esperando a resposta dele.
  const disponiveis = semPar.filter((i) => i.piloto_id !== meuId && !convites.some((v) => v.para_id === i.piloto_id && v.de_id !== meuId));
  const nomeLobby = (i: InscritoCampeonato) => (dois && i.numero ? nomeDoLobby(c.separacao, i.numero) : null);

  const estado = !c.publicado_em ? 'As duplas saem depois de publicado.'
    : c.duplas_fechadas_em ? 'As duplas fecharam: valem até o fim do campeonato.'
      : c.dupla === 'pi' ? (c.inscricoes_fechadas_em ? 'Duplas formadas pelo PI, equilibradas.' : 'Quando as inscrições fecharem, o sistema junta o maior PI com o menor, o 2º com o penúltimo e assim por diante.')
        : c.dupla === 'lider' ? (c.inscricoes_fechadas_em ? 'O líder monta as duplas até abrir a confirmação de presença da 1ª etapa.' : 'Quando as inscrições fecharem, o líder monta as duplas.')
          : 'Os inscritos se convidam até abrir a confirmação de presença da 1ª etapa.';

  return (
    <>
      <p className="fraco pequeno">
        <b>{c.dupla ? NOME_MODO_DUPLA[c.dupla] : ''}</b> · {estado}
        {abertas ? ' Quem estiver sem par nessa hora vai para a reserva.' : ''}
      </p>
      {acao.erro && <Erro>{acao.erro}</Erro>}

      {eu && (
        <div className="cp-caixa-dupla pilha">
          {parceiro ? (
            <>
              <span>Sua dupla: <b><LinkPiloto id={parceiro.piloto_id} psn={parceiro.piloto.psn_id} /></b></span>
              {abertas && c.dupla === 'inscritos' && (
                <BotaoConfirmar classe="botao secundario" desabilitado={acao.enviando} confirmar="Desfazer mesmo"
                  onConfirmar={() => executar(() => desfazerDuplaCampeonato(c.id))}>Desfazer a dupla</BotaoConfirmar>
              )}
            </>
          ) : c.dupla === 'inscritos' && abertas ? (
            <>
              {recebido && (
                <>
                  <span><b>{psn(recebido.de_id)}</b> convidou você para a dupla.</span>
                  <span className="linha-acoes">
                    <button type="button" className="botao" disabled={acao.enviando}
                      onClick={() => executar(() => responderConviteDuplaCampeonato(c.id, recebido.de_id, true))}>Aceitar</button>
                    <button type="button" className="botao secundario" disabled={acao.enviando}
                      onClick={() => executar(() => responderConviteDuplaCampeonato(c.id, recebido.de_id, false))}>Recusar</button>
                  </span>
                </>
              )}
              {enviado ? (
                <span className="linha-acoes">
                  <span>Você convidou <b>{psn(enviado.para_id)}</b>. Esperando a resposta.</span>
                  <button type="button" className="link-botao" disabled={acao.enviando}
                    onClick={() => executar(() => cancelarConviteDuplaCampeonato(c.id))}>Cancelar</button>
                </span>
              ) : disponiveis.length === 0 ? (
                <span className="fraco">Ninguém sem par para convidar agora.</span>
              ) : (
                <label className="pilha">
                  <span>Convidar para a sua dupla</span>
                  <span className="linha-acoes">
                    <select value={escolhido} onChange={(e) => setEscolhido(e.target.value)}>
                      <option value="">Escolha um piloto</option>
                      {disponiveis.map((i) => <option key={i.piloto_id} value={i.piloto_id}>{i.piloto.psn_id}</option>)}
                    </select>
                    <button type="button" className="botao" disabled={!escolhido || acao.enviando}
                      onClick={() => executar(() => convidarDuplaCampeonato(c.id, escolhido))}>Convidar</button>
                  </span>
                </label>
              )}
            </>
          ) : (
            <span className="fraco">Você ainda está sem dupla.</span>
          )}
        </div>
      )}

      {souLider && c.dupla === 'lider' && abertas && c.inscricoes_fechadas_em && semPar.length >= 2 && (
        <div className="cp-caixa-dupla pilha">
          <b>Montar uma dupla</b>
          <span className="linha-acoes">
            <select value={parA} onChange={(e) => setParA(e.target.value)} aria-label="Primeiro piloto">
              <option value="">Piloto</option>
              {semPar.filter((i) => i.piloto_id !== parB).map((i) => <option key={i.piloto_id} value={i.piloto_id}>{i.piloto.psn_id}</option>)}
            </select>
            <select value={parB} onChange={(e) => setParB(e.target.value)} aria-label="Segundo piloto">
              <option value="">Piloto</option>
              {semPar.filter((i) => i.piloto_id !== parA).map((i) => <option key={i.piloto_id} value={i.piloto_id}>{i.piloto.psn_id}</option>)}
            </select>
            <button type="button" className="botao" disabled={!parA || !parB || acao.enviando}
              onClick={() => executar(() => montarDuplaCampeonato(c.id, parA, parB))}>Formar dupla</button>
          </span>
          {dois && <small className="muito-fraco">Com mais de um lobby, os lobbies são divididos de novo a cada dupla; quem muda de lobby é avisado.</small>}
        </div>
      )}

      <h2>Duplas{duplas.length ? ` (${duplas.length})` : ''}</h2>
      {duplas.length === 0 ? <p className="fraco">Nenhuma dupla formada ainda.</p> : (
        <ul className="lista-membros">
          {duplas.map((par, n) => (
            <li key={par[0].dupla ?? n}>
              <span className="texto">
                <b>{par.map((i, k) => <span key={i.piloto_id}>{k > 0 ? ' + ' : ''}<LinkPiloto id={i.piloto_id} psn={i.piloto.psn_id} /></span>)}</b>
              </span>
              {nomeLobby(par[0]) && <span className={`selo cp-div d${par[0].numero}${c.separacao === 'pi' ? ' pi' : ''}`}>{nomeLobby(par[0])}</span>}
              {souLider && abertas && (
                <BotaoConfirmar classe="link-botao" desabilitado={acao.enviando} confirmar="Desfazer"
                  onConfirmar={() => executar(() => desfazerDuplaCampeonato(c.id, par[0].piloto_id))}>Desfazer</BotaoConfirmar>
              )}
            </li>
          ))}
        </ul>
      )}

      {semPar.length > 0 && c.dupla !== 'pi' && (
        <>
          <h2>Sem par ({semPar.length})</h2>
          <ul className="lista-membros">
            {semPar.map((i) => (
              <li key={i.piloto_id}>
                <Avatar caminho={i.piloto.avatar_caminho} nome={i.piloto.psn_id} tamanho={28} />
                <span className="texto">
                  <b><LinkPiloto id={i.piloto_id} psn={i.piloto.psn_id} /></b>
                  {convites.some((v) => v.para_id === i.piloto_id) && <small className="muito-fraco">convite esperando resposta</small>}
                </span>
              </li>
            ))}
          </ul>
        </>
      )}
    </>
  );
}

function textoDaEtapa(l: LinhaClassificacao, etapa: number): string {
  const r = l.etapas[etapa];
  if (!r) return '—';
  return r.status === 'FIN' && r.pos != null ? `${r.pos}º` : r.status;
}

/** "Ouro: A · Prata: B", ou os vencedores dos lobbies na classificação única. */
function vencedoresDaEtapa(classificacao: LinhaClassificacao[], etapa: number, separacao: string | null): string {
  const venceu = classificacao.filter((l) => l.etapas[etapa]?.pos === 1 && l.etapas[etapa]?.status === 'FIN');
  if (!venceu.length) return '';
  if (separacao === 'pi') return venceu.map((l) => `${nomeDoLobby('pi', l.grupo)}: ${l.psn_id}`).join(' · ');
  return `Venceu: ${venceu.map((l) => l.psn_id).join(' e ')}`;
}

/** Data local (AAAA-MM-DD) e hora (HH:MM) de um horário, no fuso do aparelho. */
function dataLocal(iso: string): string {
  const d = new Date(iso);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}
function horaLocal(iso: string, maisHoras = 0): string {
  const d = new Date(new Date(iso).getTime() + maisHoras * 3600_000);
  if (dataLocal(d.toISOString()) !== dataLocal(iso)) return '23:00';
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
}

/**
 * Abrir novo horário (seção 38.16): um lobby a mais em cada etapa, igual ao lobby 1, em outra hora do
 * mesmo dia. A divisão entre os horários sai no fechamento das inscrições.
 */
function NovoHorario({ d, desabilitado, onAbrir }: {
  d: DadosCampeonato; desabilitado: boolean;
  onAbrir: (horarios: string[], separacao: 'pi' | 'inscricao', avisar: boolean) => void;
}) {
  const c = d.campeonato;
  const primeiros = [...d.lobbies].filter((l) => l.numero === 1).sort((a, b) => a.etapa - b.etapa);
  const [horas, setHoras] = useState<string[]>(() => primeiros.map((l) => horaLocal(l.lobby.horario_largada, 2)));
  const [separacao, setSeparacao] = useState<'pi' | 'inscricao'>((c.separacao as 'pi' | 'inscricao' | null) ?? 'pi');
  const [avisar, setAvisar] = useState(true);
  const novo = lobbiesPorEtapa(c.pilotos) + 1;
  const vivas = primeiros.filter((l) => l.lobby.estado !== 'cancelado');
  const horarios = primeiros.map((l, i) => new Date(`${dataLocal(l.lobby.horario_largada)}T${horas[i] || '00:00'}`).toISOString());

  return (
    <div className="pilha" style={{ gap: '.4rem' }}>
      <span className="rotulo-campo">Abrir novo horário</span>
      <small className="fraco">
        Mais vagas (15 por horário, a 16ª é do host): um lobby a mais em cada etapa, igual ao de hoje (pista, carro, configurações e regras), em outra hora do mesmo dia.
        A divisão entre os horários sai no fechamento das inscrições; até lá, quem já está no grid fica onde está.
      </small>
      {c.separacao === null && (
        <div className="segmentos" role="radiogroup" aria-label="Como dividir os horários">
          <button type="button" aria-pressed={separacao === 'pi'} onClick={() => setSeparacao('pi')}>Por PI (Ouro e Prata)</button>
          <button type="button" aria-pressed={separacao === 'inscricao'} onClick={() => setSeparacao('inscricao')}>Por inscrição</button>
        </div>
      )}
      {primeiros.map((l, i) => l.lobby.estado === 'cancelado' ? null : (
        <label key={l.lobby_id} className="linha-acoes" style={{ alignItems: 'center' }}>
          <span>Etapa {l.etapa} · {formatarDia(l.lobby.horario_largada)} · hoje {formatarHora(l.lobby.horario_largada)}</span>
          <input type="time" value={horas[i]} aria-label={`Novo horário da etapa ${l.etapa}`}
            onChange={(ev) => setHoras((h) => h.map((x, k) => (k === i ? ev.target.value : x)))} />
        </label>
      ))}
      <label className="linha-acoes" style={{ alignItems: 'center' }}>
        <input type="checkbox" checked={avisar} onChange={(ev) => setAvisar(ev.target.checked)} />
        <span>Avisar os membros do paddock</span>
      </label>
      <div>
        <BotaoConfirmar classe="botao secundario" desabilitado={desabilitado || !vivas.length || horas.some((h, i) => !h && primeiros[i].lobby.estado !== 'cancelado')}
          confirmar={`Abrir o ${novo}º horário`} onConfirmar={() => onAbrir(horarios, separacao, avisar)}>
          Abrir novo horário
        </BotaoConfirmar>
      </div>
    </div>
  );
}
