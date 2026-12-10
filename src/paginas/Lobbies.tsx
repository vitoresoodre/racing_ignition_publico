import { useCallback, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { dados, supabase } from '../lib/supabase';
import { useDados } from '../lib/usarDados';
import { ehAdministrador, useSessao, useVerAcc, useVerAgenda, useVerF1 } from '../lib/sessao';
import { SIGLA_JOGO, jogoDo, type Jogo } from '../lib/f1';
import { formatarDataHora, formatarHora } from '../lib/formato';
import { nomeCurtoDaPista } from '../lib/pistas';
import type { LobbyStatus } from '../lib/tipos';
import { Carregando, Erro, Icone, Vazio } from '../componentes/comuns';
import { Avatar } from '../componentes/Avatar';
import { ImagemPista, TracadoClaro } from '../componentes/ImagemPista';
import { siglasDosPaddocks } from '../lib/paddock';
import { etiquetaOnde } from '../lib/ondeLobby';
import { eventosDosLobbies, textoMultiplicador } from '../lib/eventos';
import { campeonatosAbertos, etapasDosLobbies, textoDivisoes, textoPlanos, vagasDoCampeonato } from '../lib/campeonato';
import { visualDoCampeonato } from '../lib/campeonatoVisual';


/**
 * Lobbies (seção 25 da especificação): abas de tipo estilo placar, Filtrar + "Só com
 * vaga", destaque "começa já" e a lista agrupada por dia, com a imagem da pista em cada
 * cartão. Toque abre a prévia (folha no celular, painel ao lado no computador).
 */

/** Celular e tablet: a prévia é uma folha por cima da lista. */
/** Lobby em que estou no grid e que começa dentro desses minutos vem primeiro, em destaque. */
const COMECA_JA_MIN = 60;

type FiltroTipo = 'todos' | 'competitiva' | 'amistosa';
type FiltroOnde = 'todos' | 'publicos' | 'paddocks';
/** Lobby de F1 (seção 62): filtro por jogo. */
type FiltroJogo = 'todos' | Jogo;

export interface Host { psn_id: string; avatar_caminho: string | null }

async function carregar(meuId: string | undefined) {
  const desde = new Date(Date.now() - 3 * 3600_000).toISOString();
  const [lista, meus, membro] = await Promise.all([
    supabase.from('lobby_status').select('*').eq('estado', 'agendado').gte('horario_largada', desde).order('horario_largada'),
    meuId ? supabase.from('inscricao').select('lobby_id').eq('piloto_id', meuId).eq('situacao', 'grid') : null,
    meuId ? supabase.from('paddock_membro').select('paddock_id').eq('piloto_id', meuId) : null,
  ]);
  const lobbies = dados(lista) as LobbyStatus[];
  const noGrid = new Set(((meus ? dados(meus) : []) as { lobby_id: string }[]).map((i) => i.lobby_id));

  const ids = [...new Set(lobbies.map((l) => l.host_id))];
  const pilotos = ids.length
    ? dados(await supabase.from('piloto').select('id, psn_id, avatar_caminho').in('id', ids)) as ({ id: string } & Host)[]
    : [];
  const hosts: Record<string, Host> = Object.fromEntries(pilotos.map((p) => [p.id, p]));
  const siglas = await siglasDosPaddocks(lobbies.map((l) => l.paddock_id));
  const eventos = await eventosDosLobbies(lobbies.filter((l) => l.tipo === 'competitiva').map((l) => l.id));
  // Etapas de campeonato (seção 38.15): o cartão ganha o visual do campeonato (quem entra, a página do lobby confere).
  const camp = await etapasDosLobbies(lobbies.filter((l) => l.paddock_id).map((l) => l.id))
    .catch(() => ({ etapas: {} as Record<string, string>, titular: new Set<string>(), reserva: new Set<string>() }));

  // Na pista aparece só na primeira hora; depois some da lista (vai para Minhas corridas).
  // Lobby estruturado (seção 61.11): enquanto a Corrida 1 está na lista, a 2 vai no cartão dela.
  const inicioC2 = new Map(lobbies.filter((l) => (l.estrutura_ordem ?? 1) > 1).map((l) => [l.estrutura_id, l.horario_largada]));
  const naLista = lobbies.filter((l) => ['aberto', 'lotado', 'na_pista'].includes(l.status));
  const comC1 = new Set(naLista.filter((l) => l.estrutura_ordem === 1).map((l) => l.estrutura_id));
  const visiveis = naLista
    .filter((l) => !((l.estrutura_ordem ?? 1) > 1 && comC1.has(l.estrutura_id)))
    .map((l) => (l.estrutura_ordem === 1 ? { ...l, corrida2_horario: inicioC2.get(l.estrutura_id) ?? null } : l));
  const minhas = (membro ? dados(membro) : []) as { paddock_id: string }[];
  const meusPaddocks = new Set(minhas.map((m) => m.paddock_id));
  return { lobbies: visiveis, hosts, siglas, eventos, noGrid, meusPaddocks, camp, em: Date.now() };
}

/** Separador do dia: { dia: "Hoje" | "Amanhã" | "Sáb", data: "" | "07/10" }. */
function separadorDia(iso: string): { chave: string; dia: string; data: string } {
  const d = new Date(iso);
  const zero = (x: Date) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const dias = Math.round((zero(d) - zero(new Date())) / 86400_000);
  const data = d.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' });
  if (dias <= 0) return { chave: data, dia: 'Hoje', data: '' };
  if (dias === 1) return { chave: data, dia: 'Amanhã', data };
  const semana = d.toLocaleDateString('pt-BR', { weekday: 'short' }).replace('.', '');
  return { chave: data, dia: semana[0].toUpperCase() + semana.slice(1), data };
}

const minutosAte = (iso: string) => Math.round((new Date(iso).getTime() - Date.now()) / 60000);

function textoComeca(iso: string): string {
  const min = Math.max(0, minutosAte(iso));
  return min < 1 ? 'Começando agora' : `Começa em ${min} min`;
}

function atualizadoHa(em: number): string {
  const min = Math.floor((Date.now() - em) / 60000);
  return min < 1 ? 'atualizado agora' : `atualizado há ${min} min`;
}

export function Lobbies() {
  const { piloto, parametros: { moduloPi }, verPaddock } = useSessao();
  const meuId = piloto?.id;
  const verAgenda = useVerAgenda();
  const verF1 = useVerF1();
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregar(meuId), [meuId]);
  // Campeonatos abertos a todos, com inscrições abertas (seção 38.13).
  const { dados: abertos } = useDados(() => (verPaddock ? campeonatosAbertos().catch(() => []) : Promise.resolve([])), [verPaddock]);
  const [atualizando, setAtualizando] = useState(false);
  // Lobby de paddock: todos veem, só os membros (e o administrador) entram.
  const admin = ehAdministrador(piloto);
  const souMembro = useCallback((paddock: string | null) =>
    !paddock || admin || !!d?.meusPaddocks.has(paddock), [admin, d]);


  // Sem o módulo PI todo lobby é amistoso: as abas de tipo e o selo "Vale PI" somem.
  const [tipo, setTipo] = useState<FiltroTipo>('todos');
  const [caixa, setCaixa] = useState(false);
  const [busca, setBusca] = useState('');
  // Lobbies de paddock aparecem para todos; "Meus paddocks" mostra só os dos paddocks de que sou membro.
  const [onde, setOnde] = useState<FiltroOnde>('todos');
  const [comVaga, setComVaga] = useState(false);
  const [regiao, setRegiao] = useState('');
  const verAcc = useVerAcc();
  // Conta do Xbox (seção 62.8) não corre GT7: a lista abre na F1 ou, com o ACC liberado (seção 71), em todos.
  const [jogo, setJogo] = useState<FiltroJogo>(piloto?.plataforma === 'xbox' && !verAcc ? 'f1' : 'todos');
  // O filtro de jogo aparece com a F1 liberada ou quando há lobby de F1 na lista.
  const mostrarJogo = verF1 || verAcc || !!d?.lobbies.some((l) => jogoDo(l) !== 'gt7');
  const filtrosJogo: FiltroJogo[] = ['todos', 'gt7', 'f1', ...(verAcc || d?.lobbies.some((l) => jogoDo(l) === 'acc') ? ['acc' as const] : [])];
  const ligados = (busca.trim() ? 1 : 0) + (onde !== 'todos' ? 1 : 0) + (regiao ? 1 : 0) + (jogo !== 'todos' ? 1 : 0);
  const limpar = () => { setBusca(''); setOnde('todos'); setRegiao(''); setJogo('todos'); };


  const regioes = useMemo(
    () => [...new Set((d?.lobbies ?? []).map((l) => l.regiao).filter(Boolean) as string[])].sort(),
    [d],
  );

  // Todos os filtros menos o tipo (as abas mostram a contagem de cada tipo com eles).
  const semTipo = useMemo(() => {
    const termo = busca.trim().toLowerCase();
    return (d?.lobbies ?? []).filter((l) =>
      (onde === 'todos' || (onde === 'publicos' ? !l.paddock_id : !!l.paddock_id && souMembro(l.paddock_id)))
      && (!comVaga || l.status === 'aberto')
      && (!regiao || l.regiao === regiao)
      && (jogo === 'todos' || jogoDo(l) === jogo)
      && (!termo || [l.nome, l.pista, l.categoria ?? '', l.carro ?? '', d?.hosts[l.host_id]?.psn_id ?? '']
        .some((t) => t.toLowerCase().includes(termo))));
  }, [d, busca, onde, comVaga, regiao, jogo, souMembro]);
  const filtrados = semTipo.filter((l) => !moduloPi || tipo === 'todos' || l.tipo === tipo);

  // "Começa já": o mais próximo em que estou no grid, dentro de COMECA_JA_MIN; sai do grupo do dia.
  const comecaJa = filtrados.find((l) => d?.noGrid.has(l.id) && l.status !== 'na_pista'
    && minutosAte(l.horario_largada) <= COMECA_JA_MIN) ?? null;
  const dias = useMemo(() => {
    const grupos: { chave: string; dia: string; data: string; lobbies: LobbyStatus[] }[] = [];
    for (const l of filtrados) {
      if (l.id === comecaJa?.id) continue;
      const s = separadorDia(l.horario_largada);
      const g = grupos.find((x) => x.chave === s.chave);
      if (g) g.lobbies.push(l); else grupos.push({ ...s, lobbies: [l] });
    }
    return grupos;
  }, [filtrados, comecaJa]);

  const contagem = (t: FiltroTipo) => {
    const n = semTipo.filter((l) => t === 'todos' || l.tipo === t).length;
    return `${n} ${n === 1 ? 'lobby' : 'lobbies'}`;
  };

  const cartao = (l: LobbyStatus, destaque = false) => (
    <CartaoLobby key={l.id} l={l} destaque={destaque} moduloPi={moduloPi} host={d?.hosts[l.host_id]}
      sigla={l.paddock_id ? d?.siglas[l.paddock_id] || '🔒' : null} multiplicador={d?.eventos[l.id]?.multiplicador}
      campeonato={d?.camp.etapas[l.id]} />
  );

  return (
    <div className="lb">
      <PuxarParaAtualizar aoAtualizar={() => recarregar(true)} />
      <div className="lb-topo">
        <div>
          <h1>Lobbies</h1>
          {d && <p className="lb-sub">{d.lobbies.length} {d.lobbies.length === 1 ? 'marcado' : 'marcados'} · {atualizadoHa(d.em)}</p>}
        </div>
        <div className="lb-acoes">
          <button type="button" className="lb-atualizar" disabled={atualizando} aria-label={atualizando ? 'Atualizando' : 'Atualizar'}
            title="Atualizar" onClick={async () => { setAtualizando(true); await recarregar(true); setAtualizando(false); }}>
            <span className={atualizando ? 'girando' : undefined}><Icone.Atualizar /></span>
          </button>
          {verAgenda && (
            <Link to="/minhas" className="lb-atualizar" aria-label="Minhas corridas" title="Minhas corridas"><span><Icone.Agenda /></span></Link>
          )}
          <Link to="/lobbies/novo" className="botao">+ Criar lobby</Link>
        </div>
      </div>

      {moduloPi && (
        <div className="rk-abas lb-abas" role="group" aria-label="Tipo">
          {(['todos', 'competitiva', 'amistosa'] as FiltroTipo[]).map((t) => (
            <button key={t} type="button" aria-pressed={tipo === t} onClick={() => setTipo(t)}>
              <span className="aba">
                {t === 'todos' ? 'Todos' : t === 'competitiva' ? 'Competitivas' : 'Amistosas'}
                <small>{d ? contagem(t) : '…'}</small>
              </span>
            </button>
          ))}
        </div>
      )}

      <div className="rk-barra-filtro lb-barra">
        <button type="button" className="rk-bt-filtro" aria-expanded={caixa} aria-controls="lb-caixa" onClick={() => setCaixa((c) => !c)}>
          <svg viewBox="0 0 24 24" aria-hidden><path d="M3 5h18l-7 8v6l-4 2v-8z" /></svg>
          Filtrar
          {ligados > 0 && <span className="rk-contador" aria-label={`${ligados} filtros ligados`}>{ligados}</span>}
        </button>
        <button type="button" className="lb-chip-vaga" aria-pressed={comVaga} onClick={() => setComVaga((v) => !v)}>Só com vaga</button>
      </div>
      {caixa && (
        <div className="rk-caixa lb-caixa" id="lb-caixa">
          <label className="rk-rotulo" htmlFor="lb-busca">Buscar</label>
          <div className="rk-busca">
            <svg viewBox="0 0 24 24" aria-hidden><circle cx="11" cy="11" r="6" /><path d="M20 20l-4.5-4.5" /></svg>
            <input id="lb-busca" type="search" placeholder="Nome, pista, categoria, carro ou host" autoComplete="off"
              value={busca} onChange={(e) => setBusca(e.target.value)} />
          </div>
          {mostrarJogo && (
            <>
              <span className="rk-rotulo">Jogo</span>
              <div className="rk-chips">
                {filtrosJogo.map((j) => (
                  <button key={j} type="button" aria-pressed={jogo === j} onClick={() => setJogo(j)}>
                    {j === 'todos' ? 'Todos' : SIGLA_JOGO[j]}
                  </button>
                ))}
              </div>
            </>
          )}
          {verPaddock && (
            <>
              <span className="rk-rotulo">Onde</span>
              <div className="rk-chips">
                {(['todos', 'publicos', 'paddocks'] as FiltroOnde[]).map((o) => (
                  <button key={o} type="button" aria-pressed={onde === o} onClick={() => setOnde(o)}>
                    {o === 'todos' ? 'Todos' : o === 'publicos' ? 'Públicos' : 'Meus paddocks'}
                  </button>
                ))}
              </div>
            </>
          )}
          {regioes.length > 0 && (
            <>
              <span className="rk-rotulo">Região</span>
              <div className="rk-chips">
                {['', ...regioes].map((r) => (
                  <button key={r || 'todas'} type="button" aria-pressed={regiao === r} onClick={() => setRegiao(r)}>{r || 'Todas'}</button>
                ))}
              </div>
            </>
          )}
          <div className="rk-acoes">
            <button type="button" className="rk-limpar" onClick={limpar}>Limpar filtros</button>
            <button type="button" className="rk-aplicar" onClick={() => setCaixa(false)}>Ver lobbies</button>
          </div>
        </div>
      )}

      {!!abertos?.length && (
        <section className="pilha lb-campeonatos" aria-label="Campeonatos abertos">
          <h2 className="lb-dia"><b>Campeonatos abertos</b>inscrições abertas</h2>
          {abertos.map((c) => (
            <Link key={c.id} to={`/campeonato/${c.id}`} className="cp-cartao-paddock">
              <span className="rotulo">🏆 {c.paddock?.sigla ?? 'Paddock'} · aberto a todos</span>
              <b>{c.nome}</b>
              <small>
                {c.categoria} · {c.etapas} etapas · {vagasDoCampeonato(c)} pilotos{c.dupla ? ' · em dupla' : ''}
                {textoDivisoes(c.divisoes) ? ` · só ${textoDivisoes(c.divisoes)}` : ''}
                {textoPlanos(c.planos) ? ` · só o plano ${textoPlanos(c.planos)}` : ''}
                {c.inscricoes_ate ? ` · inscrições até ${formatarDataHora(c.inscricoes_ate).toLowerCase()}` : ''}
              </small>
            </Link>
          ))}
        </section>
      )}

      <div className="lobbies-layout">
        <div className="lobbies-lista">
          {carregando && !d ? <Carregando /> : erro ? <Erro>{erro}</Erro> : filtrados.length === 0 ? (
            <Vazio acao={<Link to="/lobbies/novo" className="botao">+ Criar lobby</Link>}>
              {d?.lobbies.length ? 'Nenhum lobby com esses filtros.' : 'Nenhum lobby marcado. Crie o primeiro e chame a galera.'}
            </Vazio>
          ) : (
            <>
              {comecaJa && <ul className="lb-lista">{cartao(comecaJa, true)}</ul>}
              {dias.map((g) => (
                <section key={g.chave} aria-label={`${g.dia} ${g.data}`.trim()}>
                  <h2 className="lb-dia"><b>{g.dia}</b>{g.data}</h2>
                  <ul className="lb-lista">{g.lobbies.map((l) => cartao(l))}</ul>
                </section>
              ))}
            </>
          )}
        </div>

      </div>
    </div>
  );
}

export function CartaoLobby({ l, destaque, moduloPi, host, sigla, multiplicador, campeonato }: {
  l: LobbyStatus; destaque: boolean; moduloPi: boolean; host?: Host; sigla: string | null; multiplicador?: number;
  /** Etapa de campeonato: o id do campeonato (visual próprio, seção 38.15). */
  campeonato?: string;
}) {
  const visual = visualDoCampeonato(campeonato);
  return (
    <li>
      <Link to={`/lobby/${l.id}`} className={`lb-cartao${destaque ? ' agora' : ''}${visual ? ` ${visual.classe}` : ''}`}>
        {destaque && (
          <span className="lb-faixa-agora"><span>{textoComeca(l.horario_largada)}</span><span>Você está no grid</span></span>
        )}
        {visual && <span className="cp-neon-faixa">🏆 {visual.nome}</span>}
        <ConteudoCartaoLobby l={l} moduloPi={moduloPi} host={host} sigla={sigla} multiplicador={multiplicador} liga={!!campeonato} />
      </Link>
    </li>
  );
}

/**
 * Imagem da pista e corpo do cartão do lobby. Também é a prévia ao vivo do Criar lobby
 * (seção 34): sem pista, fundo neutro e "Escolha a pista"; sem nome, "Nome do lobby" apagado.
 */
export function ConteudoCartaoLobby({ l, moduloPi, host, sigla, multiplicador, liga }: {
  l: LobbyStatus; moduloPi: boolean; host?: Host; sigla: string | null;
  /** Corrida de evento (seção 42): os pontos valem mais. */
  multiplicador?: number;
  /** Etapa de campeonato: corrida de Liga (seção 38.17). */
  liga?: boolean;
}) {
  const cheio = l.inscritos >= l.vagas;
  const ocupacao = Math.min(1, l.inscritos / l.vagas);
  const regras = !!l.configuracoes?.regras_host?.length;
  const naPista = l.status === 'na_pista';
  const temPista = !!l.pista.trim();
  const temHorario = !Number.isNaN(new Date(l.horario_largada).getTime());
  const selos = (
    <>
      {(naPista || l.adiado) && (
        <span className="lb-selos esq">
          {naPista && <span className="lb-selo na-pista"><i aria-hidden />Na pista</span>}
          {l.adiado && <span className="lb-selo adiado">Adiado</span>}
        </span>
      )}
      {(sigla || (moduloPi && l.tipo === 'competitiva')) && (
        <span className="lb-selos dir">
          {/* Privado em roxo, exclusivo em dourado (seção 60.6); o público fica sem etiqueta no cartão. */}
          {sigla && (
            <span className={`lb-selo onde-${l.configuracoes?.exclusivo ? 'exclusivo' : 'privado'}`}>
              {etiquetaOnde(l.configuracoes?.exclusivo ? 'exclusivo' : 'privado', sigla)}
            </span>
          )}
          {moduloPi && l.tipo === 'competitiva' && (
            <span className="lb-selo pi">{multiplicador ? `Evento · PI ${textoMultiplicador(multiplicador)}` : 'Vale PI'}</span>
          )}
        </span>
      )}
      <span className="lb-hora">
        <b>{temHorario ? formatarHora(l.horario_largada) : '--:--'}</b>
        <small>{temHorario ? separadorDia(l.horario_largada).dia : ''}</small>
      </span>
      {temPista
        ? <span className="lb-pista">{nomeCurtoDaPista(l.pista)}<TracadoClaro pista={l.pista} /></span>
        : <span className="lb-pista vazia">Escolha a pista</span>}
    </>
  );
  return (
    <>
      {temPista ? <ImagemPista pista={l.pista}>{selos}</ImagemPista> : <div className="img-pista sem-pista">{selos}</div>}
      <span className="lb-corpo">
        <b className={`lb-nome${l.nome.trim() ? '' : ' lb-nome-vazio'}`}>{l.nome.trim() || 'Nome do lobby'}</b>
        <span className="lb-tags">
          {jogoDo(l) === 'gt7' && <span className="lb-tag gt7">{SIGLA_JOGO.gt7}</span>}
          {jogoDo(l) === 'f1' && <span className="lb-tag f1">{SIGLA_JOGO.f1}</span>}
          {jogoDo(l) === 'acc' && <span className="lb-tag acc">{SIGLA_JOGO.acc}</span>}
          <span className="lb-tag">{l.tipo === 'competitiva' ? 'Competitiva' : liga ? 'Liga' : 'Amistosa'}{l.categoria ? ` · ${l.categoria}` : ''}</span>
          {l.configuracoes?.carro_livre && jogoDo(l) === 'gt7' && (
            <span className="lb-tag livre">Carro livre · até {l.configuracoes.carro_livre.pp_max} PP</span>
          )}
          {l.formato_time && <span className="lb-tag time">Em dupla</span>}
          {l.estrutura_ordem === 1 && (
            <span className="lb-tag estrutura">2 corridas{l.corrida2_horario ? ` · 2ª às ~${formatarHora(l.corrida2_horario)}` : ''}</span>
          )}
          {(l.estrutura_ordem ?? 1) > 1 && <span className="lb-tag estrutura">Corrida {l.estrutura_ordem}</span>}
          {(l.configuracoes?.f1_corridas?.length ?? 0) > 0 && jogoDo(l) === 'f1' && (
            <span className="lb-tag estrutura">{1 + l.configuracoes.f1_corridas!.length} corridas</span>
          )}
          {l.tipo === 'amistosa' && l.carro && <span>{l.carro}</span>}
          {l.tipo === 'amistosa' && l.configuracoes?.so_carros_rua && <span>Só carros de rua</span>}
          {regras && <span className="lb-tag extra">⚠ Regras extras</span>}
          {l.regiao && <span>{l.regiao}</span>}
        </span>
        <span className="lb-rodape">
          <span className="lb-host">
            <Avatar caminho={host?.avatar_caminho} nome={host?.psn_id ?? '?'} tamanho={20} />
            <span>Host {host?.psn_id ?? '—'}</span>
          </span>
          <span className="lb-vagas">
            <span className={cheio ? 'cheio' : undefined}>
              {cheio ? `Lotado${l.na_fila > 0 ? ` · ${l.na_fila} na fila` : ''}` : `${l.inscritos}/${l.vagas} no grid`}
            </span>
            <span className="lb-trilho" aria-hidden>
              <i className={cheio ? 'cheio' : ocupacao >= 0.75 ? 'quase' : undefined} style={{ width: `${ocupacao * 100}%` }} />
            </span>
          </span>
        </span>
      </span>
    </>
  );
}
