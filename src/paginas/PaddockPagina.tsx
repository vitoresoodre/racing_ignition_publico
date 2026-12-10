import { useState, type CSSProperties, type FormEvent, type ReactNode } from 'react';
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { dados, rpc, supabase } from '../lib/supabase';
import { usePodeCriarCampeonato, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDataHora, formatarDia, formatarHora, tempoRelativo } from '../lib/formato';
import {
  NOME_MODO_ENTRADA, PERMISSOES_PADDOCK, TODAS_PERMISSOES, estiloDestaque, urlConvite,
} from '../lib/paddock';
import type {
  ConvitePaddock, LobbyStatus, MembroPaddock, MeuPaddock, Paddock, PaddockExplorar, PapelPaddock, PermissaoPaddock, Piloto,
} from '../lib/tipos';
import { BotaoConfirmar, Carregando, Erro, Icone, LinkPiloto, Vazio } from '../componentes/comuns';
import { Escudo } from '../componentes/Escudo';
import { Avatar } from '../componentes/Avatar';
import { CapaPaddock, LinksPaddock } from '../componentes/CapaPaddock';
import { FolhaPaddock } from '../componentes/FolhaPaddock';
import { PainelDoPaddock } from '../componentes/PainelPaddock';
import { campeonatosDoPaddock, situacaoCampeonato } from '../lib/campeonato';
import { bloqueioDoLobby, podeCorrerExclusivo } from '../lib/exclusivo';

type PilotoCurto = Pick<Piloto, 'id' | 'psn_id' | 'avatar_caminho'>;

interface Pedido {
  id: string;
  piloto_id: string;
  mensagem: string | null;
  criado_em: string;
  piloto: PilotoCurto;
}

interface ConviteEnviado {
  id: string;
  piloto_id: string;
  criado_em: string;
  vence_em: string;
  piloto: PilotoCurto;
}

const ORDEM_PAPEL: Record<PapelPaddock, number> = { lider: 0, moderador: 1, membro: 2 };

async function carregar(id: string, admin: boolean) {
  const [paddockR, meus] = await Promise.all([
    supabase.from('paddock').select('*').eq('id', id).maybeSingle(),
    supabase.rpc('meus_paddocks'),
  ]);
  const paddock = dados(paddockR) as Paddock | null;
  const meu = ((dados(meus) ?? []) as MeuPaddock[]).find((m) => m.id === id) ?? null;
  const papel: PapelPaddock | null = meu?.papel ?? null;
  const gestor = admin || papel === 'lider' || papel === 'moderador';
  // O que o usuário pode fazer aqui: o líder e o administrador, tudo; o moderador, o que o líder marcou.
  // Criar lobby privado é de qualquer membro (seção 60.6).
  const base: PermissaoPaddock[] = admin ? TODAS_PERMISSOES : meu?.permissoes ?? [];
  const permissoes: PermissaoPaddock[] = admin || meu
    ? [...base.filter((x) => x !== 'criar_lobby'), 'criar_lobby'] : base;

  // Não é membro (nem administrador): a página de quem é de fora (seção 18.15, parte D): cabeçalho, entrada e os
  // lobbies do paddock trancados. A lista de membros continua só para eles.
  if (!papel && !admin) {
    const [explorar, convites, lobbiesFora] = await Promise.all([
      supabase.rpc('explorar_paddocks'),
      supabase.rpc('meus_convites_paddock'),
      supabase.from('lobby_status').select('*').eq('paddock_id', id).eq('estado', 'agendado')
        .gte('horario_largada', new Date(Date.now() - 3 * 3600_000).toISOString()).order('horario_largada'),
    ]);
    const cartao = ((dados(explorar) ?? []) as PaddockExplorar[]).find((p) => p.id === id) ?? null;
    const convite = ((dados(convites) ?? []) as ConvitePaddock[]).find((c) => c.paddock_id === id) ?? null;
    const lobbies = ((lobbiesFora.data ?? []) as LobbyStatus[]).filter((l) => ['aberto', 'lotado', 'na_pista'].includes(l.status));
    // O visual (banner, cor e links) vem da própria linha do paddock, que quem vê o Paddock já lê.
    return { tipo: 'cartao' as const, cartao, convite, visual: paddock, lobbies };
  }

  // Membro de paddock suspenso: só o aviso (líder e moderadores veem o motivo).
  if (meu && meu.estado !== 'ativo' && !gestor) return { tipo: 'indisponivel' as const, meu };
  if (!paddock) return { tipo: 'cartao' as const, cartao: null, convite: null, visual: null, lobbies: [] as LobbyStatus[] };

  const podeConvidar = permissoes.includes('convidar');
  const [membros, recado, lobbies, realizados, lider, pedidos, convites, link, campeonatos, apoio, meusConvites] = await Promise.all([
    supabase.from('paddock_membro').select('*, piloto:piloto_id(id, psn_id, nome_gt7, avatar_caminho)').eq('paddock_id', id),
    supabase.from('paddock_recado').select('texto, publicado_em').eq('paddock_id', id).maybeSingle(),
    supabase.from('lobby_status').select('*').eq('paddock_id', id).eq('estado', 'agendado')
      .gte('horario_largada', new Date(Date.now() - 3 * 3600_000).toISOString()).order('horario_largada'),
    supabase.rpc('paddock_lobbies_realizados', { p_paddock: id }),
    supabase.from('piloto').select('id, psn_id').eq('id', paddock.lider_id).maybeSingle(),
    permissoes.includes('pedidos')
      ? supabase.from('paddock_pedido').select('id, piloto_id, mensagem, criado_em, piloto:piloto_id(id, psn_id, avatar_caminho)')
        .eq('paddock_id', id).eq('estado', 'pendente').order('criado_em')
      : Promise.resolve({ data: [], error: null }),
    podeConvidar
      ? supabase.from('paddock_convite').select('id, piloto_id, criado_em, vence_em, piloto:piloto_id(id, psn_id, avatar_caminho)')
        .eq('paddock_id', id).eq('estado', 'pendente').gt('vence_em', new Date().toISOString()).order('criado_em')
      : Promise.resolve({ data: [], error: null }),
    podeConvidar
      ? supabase.from('paddock_link').select('token').eq('paddock_id', id).maybeSingle()
      : Promise.resolve({ data: null, error: null }),
    // Campeonatos do paddock (seção 38); antes da migration, a lista vem vazia.
    campeonatosDoPaddock(id).catch(() => []),
    // Teto de apoiadores (seção 60), para quem marca.
    permissoes.includes('apoiador')
      ? supabase.rpc('apoiadores_do_paddock', { p_paddock: id })
      : Promise.resolve({ data: null, error: null }),
    // Convite de apoiador para mim (membro comum), seção 60.7.
    papel === 'membro' ? supabase.rpc('meus_convites_paddock') : Promise.resolve({ data: [], error: null }),
  ]);

  return {
    tipo: 'pagina' as const,
    paddock,
    meu,
    papel,
    permissoes,
    membros: (dados(membros) as MembroPaddock[])
      .sort((a, b) => ORDEM_PAPEL[a.papel] - ORDEM_PAPEL[b.papel] || a.piloto.psn_id.localeCompare(b.piloto.psn_id)),
    recado: recado.data as { texto: string; publicado_em: string } | null,
    lobbies: (dados(lobbies) as LobbyStatus[]).filter((l) => ['aberto', 'lotado', 'na_pista'].includes(l.status)),
    realizados: Number(dados(realizados) ?? 0),
    liderPsn: (lider.data as { psn_id: string } | null)?.psn_id ?? '—',
    pedidos: (dados(pedidos) ?? []) as unknown as Pedido[],
    convites: (dados(convites) ?? []) as unknown as ConviteEnviado[],
    token: (link.data as { token: string } | null)?.token ?? null,
    campeonatos,
    tetoApoiadores: (apoio.data as { teto: number | null } | null)?.teto ?? null,
    meuConvite: ((meusConvites.data ?? []) as ConvitePaddock[]).find((c) => c.paddock_id === id) ?? null,
  };
}

/** Página do paddock: membros veem tudo; quem não é membro vê só o cartão resumido. */
export function PaddockPagina() {
  const { id = '' } = useParams();
  const { piloto } = useSessao();
  const admin = piloto?.papel === 'administrador';
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregar(id, admin), [id, admin]);

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d) return null;

  const naoEncontrado = <Vazio acao={<Link to="/paddocks" className="botao">Ver paddocks</Link>}>Paddock não encontrado.</Vazio>;

  if (d.tipo === 'indisponivel') {
    return (
      <div className="pilha">
        <div className="paddock-topo">
          <Escudo caminho={d.meu.escudo_caminho} sigla={d.meu.sigla} tamanho={72} />
          <div className="identidade"><h1>{d.meu.nome}</h1><span className="selo">{d.meu.sigla}</span></div>
        </div>
        <p className="aviso atencao">Paddock indisponível no momento.</p>
        <div><Link to="/paddocks" className="botao secundario">Voltar aos paddocks</Link></div>
      </div>
    );
  }
  if (d.tipo === 'cartao') {
    return d.cartao
      ? <><PuxarParaAtualizar aoAtualizar={() => recarregar(true)} /><CartaoResumido cartao={d.cartao} convite={d.convite} visual={d.visual} lobbies={d.lobbies} onMudou={() => recarregar(true)} /></>
      : naoEncontrado;
  }
  return <><PuxarParaAtualizar aoAtualizar={() => recarregar(true)} /><Pagina d={d} onMudou={() => recarregar(true)} /></>;
}

// ---------------------------------------------------------------------------
// Página de quem não é membro (seção 18.15, parte D): cabeçalho, entrada e os lobbies trancados
// ---------------------------------------------------------------------------

function CartaoResumido({ cartao: p, convite, visual, lobbies, onMudou }: {
  cartao: PaddockExplorar; convite: ConvitePaddock | null; visual: Paddock | null; lobbies: LobbyStatus[]; onMudou: () => void;
}) {
  const { parametros } = useSessao();
  const acao = useAcao();
  const [mensagem, setMensagem] = useState('');
  const [pedindo, setPedindo] = useState(false);
  const executar = async (fn: () => Promise<unknown>) => { if (await acao.executar(fn)) { setPedindo(false); onMudou(); } };
  const max = parametros.paddockPedidoMsgMax;
  const entrarAberto = () => executar(() => rpc('entrar_paddock_aberto', { p_paddock: p.id }));
  const enviarPedido = (e: FormEvent) => {
    e.preventDefault();
    if (mensagem.length <= max) executar(() => rpc('pedir_entrada_paddock', { p_paddock: p.id, p_mensagem: mensagem.trim() || null }));
  };

  // Revisão de 15/11 (esboço docs/prototipo/paddock-revisao.html): um botão só no cabeçalho, conforme a entrada.
  let botao: ReactNode = null;
  if (convite) botao = null;
  else if (p.relacao === 'pedido') botao = <span className="pd-chip pil">Pedido enviado</span>;
  else if (p.relacao === 'removido') botao = <span className="pd-chip pil">Só por convite</span>;
  else if (p.modo_entrada === 'aberto') {
    botao = <button type="button" className="botao pequeno" disabled={acao.enviando} onClick={entrarAberto}>Entrar</button>;
  } else if (p.relacao === 'espera' && p.pedir_a_partir) {
    botao = <span className="pd-chip pil">Pedir de novo em {formatarDia(p.pedir_a_partir).toLowerCase()}</span>;
  } else if (p.modo_entrada === 'pedidos') {
    botao = <button type="button" className="botao pequeno" onClick={() => setPedindo(true)}>Pedir para entrar</button>;
  } else botao = <span className="pd-chip pil">Só convite</span>;

  return (
    <div className="pagina-paddock" style={visual ? estiloDestaque(visual) : undefined}>
      <CapaPaddock visual={visual} escudo={p.escudo_caminho} sigla={p.sigla} nome={p.nome} acao={botao ?? undefined}
        linha={<span className="pd-linha-capa"><span>Líder <LinkPiloto id={p.lider_id} psn={p.lider_psn} /></span></span>}>
        {p.descricao && <DescricaoPaddock texto={p.descricao} />}
        <span className="pd-numeros"><b>{p.membros}</b> membro{p.membros === 1 ? '' : 's'}</span>
        <LinksPaddock links={visual?.links} />
      </CapaPaddock>
      <div className="fundo-paddock">
        {convite && (
          <div className="aviso ok pd-convite">
            <span>{convite.convidado_por} convidou você para ser <b>★ piloto apoiador</b>. Vence {formatarDia(convite.vence_em).toLowerCase()}.</span>
            <span className="linha-acoes">
              <button type="button" className="botao pequeno" disabled={acao.enviando}
                onClick={() => executar(() => rpc('responder_convite_paddock', { p_convite: convite.id, p_aceitar: true }))}>
                Aceitar
              </button>
              <button type="button" className="link-botao" disabled={acao.enviando}
                onClick={() => executar(() => rpc('responder_convite_paddock', { p_convite: convite.id, p_aceitar: false }))}>
                Recusar
              </button>
            </span>
          </div>
        )}
        {p.relacao === 'pedido' && (
          <span className="linha-acoes">
            <span className="fraco pequeno">Aguardando o líder ou um moderador.</span>
            <button type="button" className="link-botao perigo" disabled={acao.enviando}
              onClick={() => executar(() => rpc('cancelar_pedido_paddock', { p_paddock: p.id }))}>
              Cancelar pedido
            </button>
          </span>
        )}
        {p.requisitos && p.modo_entrada !== 'aberto' && (
          <p className="pd-requisito"><b>Requisito:</b> {p.requisitos}</p>
        )}
        {acao.erro && !pedindo && <Erro>{acao.erro}</Erro>}
        {visual && (
          <section className="pd-painel" aria-label="Lobbies do paddock">
            <span className="pd-rotulo">Próximos lobbies</span>
            <LobbiesDoPaddock paddock={visual} lobbies={lobbies} podeCriar={false} souMembro={false}
              corroNoExclusivo={false} enviando={acao.enviando} onEntrarAberto={entrarAberto} />
          </section>
        )}
      </div>
      {pedindo && (
        <FolhaPaddock titulo="Pedir para entrar" onFechar={() => setPedindo(false)}>
          <form className="pilha" onSubmit={enviarPedido}>
            <label className="campo">
              <span>Mensagem <span className="muito-fraco">(opcional)</span></span>
              <textarea value={mensagem} onChange={(e) => setMensagem(e.target.value)} rows={2} maxLength={max + 20}
                placeholder="Conte quem é você" aria-invalid={mensagem.length > max} />
              <small className={mensagem.length > max ? 'invalido' : undefined}>{mensagem.length}/{max}</small>
            </label>
            {acao.erro && <Erro>{acao.erro}</Erro>}
            <button className="botao" disabled={acao.enviando || mensagem.length > max}>Enviar pedido</button>
          </form>
        </FolhaPaddock>
      )}
    </div>
  );
}

/** Descrição do paddock em 2 linhas, com "ver mais" quando passa disso. */
function DescricaoPaddock({ texto }: { texto: string }) {
  const [aberta, setAberta] = useState(false);
  const longa = texto.length > 110 || texto.includes('\n');
  return (
    <>
      <p className={`descricao-paddock${longa && !aberta ? ' pd-desc-curta' : ''}`}>{texto}</p>
      {longa && <button type="button" className="link-botao pd-ver-mais" onClick={() => setAberta(!aberta)}>{aberta ? 'ver menos' : 'ver mais'}</button>}
    </>
  );
}


// ---------------------------------------------------------------------------
// Página completa (membros, líder, moderadores e administrador) — seção 18.14
// ---------------------------------------------------------------------------

type DadosPagina = Extract<Awaited<ReturnType<typeof carregar>>, { tipo: 'pagina' }>;
type IdAba = 'lobbies' | 'campeonato' | 'membros' | 'painel' | 'gestao';
/** Aba placar: nome, resumo embaixo e, na Gestão, a bolinha das pendências. */
type AbaPaddock = { id: IdAba; rotulo: string; resumo: string; bolinha?: number };
/** Endereços antigos (?aba=convidar, ?aba=pedidos) caem na Gestão. */
const ABA_ANTIGA: Record<string, IdAba> = { convidar: 'gestao', pedidos: 'gestao' };
const plural = (n: number, um: string, varios: string) => `${n} ${n === 1 ? um : varios}`;

function Pagina({ d, onMudou }: { d: DadosPagina; onMudou: () => void }) {
  const { piloto } = useSessao();
  const navegar = useNavigate();
  const [busca, setBusca] = useSearchParams();
  const acao = useAcao();
  const [aviso, setAviso] = useState<string | null>(null);
  const { paddock: p, papel, membros } = d;
  const admin = piloto?.papel === 'administrador';
  const souLider = admin || p.lider_id === piloto?.id;
  const ativo = p.estado === 'ativo';
  const pode = (x: PermissaoPaddock) => ativo && d.permissoes.includes(x);
  // Campeonato (seção 38): só o líder cria, um por vez; a aba aparece quando há campeonato ou quando ele pode criar.
  const campeonatoAtual = d.campeonatos.find((c) => !c.encerrado_em) ?? null;
  const podeCriarCampeonato = usePodeCriarCampeonato() && souLider && ativo;

  // Revisão de 15/11 (esboço docs/prototipo/paddock-revisao.html): o "⋯" do cabeçalho junta silenciar,
  // personalizar, compartilhar e sair; o recado se edita numa folha.
  const [folha, setFolha] = useState<'opcoes' | 'recado' | null>(null);
  const [copiado, setCopiado] = useState(false);
  const eu = membros.find((m) => m.piloto_id === piloto?.id);
  const apoiadores = membros.filter((m) => m.papel === 'membro' && m.apoiador_em).length;
  const exclusivos = d.lobbies.filter((l) => l.configuracoes?.exclusivo).length;
  // Pedidos: com "Aceita pedidos" (ou se sobrou algum pendente).
  const mostraPedidos = pode('pedidos') && (p.modo_entrada === 'pedidos' || d.pedidos.length > 0);
  // Gestão: convidar, pedidos, entrada e Personalizar, para quem gerencia.
  const podeGerir = ativo && (souLider || pode('convidar') || pode('pedidos'));

  // Abas placar (como no Ranking e no comissário): cada papel só vê as que pode usar.
  const abas: AbaPaddock[] = [
    { id: 'lobbies', rotulo: 'Lobbies', resumo: d.lobbies.length ? `${d.lobbies.length}${exclusivos ? ` · ${exclusivos} ★` : ''}` : 'nenhum' },
    ...(d.campeonatos.length > 0 || podeCriarCampeonato ? [{
      id: 'campeonato' as const, rotulo: 'Campeonato',
      resumo: !campeonatoAtual ? 'nenhum agora' : ({ rascunho: 'rascunho', inscricoes: 'inscrições', andamento: 'em andamento', terminado: 'terminado' } as const)[situacaoCampeonato(campeonatoAtual)],
    }] : []),
    { id: 'membros', rotulo: 'Membros', resumo: `${membros.length}${apoiadores ? ` · ${apoiadores} ★` : ''}` },
    // Painel (seção 78): líder e moderador com a permissão "painel".
    ...(pode('painel') ? [{ id: 'painel' as const, rotulo: 'Painel', resumo: 'dados' }] : []),
    ...(podeGerir ? [{
      id: 'gestao' as const, rotulo: 'Gestão',
      resumo: mostraPedidos ? plural(d.pedidos.length, 'pedido', 'pedidos') : NOME_MODO_ENTRADA[p.modo_entrada].toLowerCase(),
      bolinha: mostraPedidos ? d.pedidos.length : 0,
    }] : []),
  ];
  const pedida = busca.get('aba') ?? '';
  const aba: IdAba = abas.find((a) => a.id === (ABA_ANTIGA[pedida] ?? pedida))?.id ?? 'lobbies';
  const mudarAba = (id: IdAba) => setBusca(id === 'lobbies' ? {} : { aba: id }, { replace: true });
  // Minha categoria no paddock (seção 60.1), no cabeçalho.
  const categoria = papel === 'lider' ? { nome: 'Líder', cls: 'lider' }
    : papel === 'moderador' ? { nome: 'Moderador', cls: 'mod' }
    : papel === 'membro' ? (eu?.apoiador_em ? { nome: '★ Apoiador', cls: 'apo' } : { nome: 'Piloto', cls: 'pil' })
    : admin ? { nome: 'Administrador', cls: 'mod' } : null;

  const executar = async (fn: () => Promise<unknown>, sucesso?: string) => {
    setAviso(null);
    if (await acao.executar(fn)) {
      if (sucesso) setAviso(sucesso);
      onMudou();
      return true;
    }
    return false;
  };

  const compartilhar = async () => {
    const url = `${window.location.origin}/paddock/${p.id}`;
    try {
      if (navigator.share) { await navigator.share({ title: p.nome, url }); return; }
      await navigator.clipboard.writeText(url);
      setCopiado(true);
      setTimeout(() => setCopiado(false), 2000);
    } catch { /* cancelado pelo piloto */ }
  };

  let painel;
  if (aba === 'lobbies') {
    painel = (
      <LobbiesDoPaddock paddock={p} lobbies={d.lobbies} podeCriar={pode('criar_lobby')} souMembro={!!papel || admin}
        corroNoExclusivo={admin || podeCorrerExclusivo(eu)} enviando={acao.enviando}
        onEntrarAberto={() => executar(() => rpc('entrar_paddock_aberto', { p_paddock: p.id }), 'Você entrou no paddock.')} />
    );
  } else if (aba === 'campeonato') {
    const terminados = d.campeonatos.filter((c) => c.encerrado_em);
    painel = (
      <>
        {podeCriarCampeonato && !campeonatoAtual && (
          <div className="cabeca-painel pd-cabeca-fim">
            <Link to={`/paddock/${p.id}/campeonato/novo`} className="botao pequeno">+ Campeonato</Link>
          </div>
        )}
        {campeonatoAtual ? (
          <Link to={`/campeonato/${campeonatoAtual.id}`} className="cp-cartao-paddock">
            <span className="rotulo">{situacaoCampeonato(campeonatoAtual) === 'rascunho' ? '📝 Rascunho' : situacaoCampeonato(campeonatoAtual) === 'inscricoes' ? '🏆 Inscrições abertas' : '🏆 Em andamento'}</span>
            <b>{campeonatoAtual.nome}</b>
            <small>
              {campeonatoAtual.categoria} · {campeonatoAtual.etapas} etapas · {campeonatoAtual.pilotos} pilotos
              {situacaoCampeonato(campeonatoAtual) === 'inscricoes' && campeonatoAtual.inscricoes_ate && ` · até ${formatarDataHora(campeonatoAtual.inscricoes_ate).toLowerCase()}`}
            </small>
          </Link>
        ) : <p className="fraco">Nenhum campeonato agora.</p>}
        {terminados.length > 0 && (
          <>
            <span className="pd-rotulo">Terminados</span>
            <ul className="pd-linhas">
              {terminados.map((c) => (
                <li key={c.id} className="pd-linha-link">
                  <Link to={`/campeonato/${c.id}`} className="texto">
                    <b>{c.nome}</b>
                    <small className="muito-fraco">{c.categoria} · {c.etapas} etapas · {formatarDia(c.encerrado_em!).toLowerCase()}</small>
                  </Link>
                  <span className="muito-fraco" aria-hidden>›</span>
                </li>
              ))}
            </ul>
          </>
        )}
      </>
    );
  } else if (aba === 'membros') {
    painel = (
      <MembrosDoPaddock paddockId={p.id} membros={membros} meuId={piloto?.id} souLider={souLider && ativo} tetoApoiadores={d.tetoApoiadores}
        podeApoiador={pode('apoiador')} podeRemover={pode('remover')} enviando={acao.enviando} executar={executar} />
    );
  } else if (aba === 'painel') {
    painel = <PainelDoPaddock paddockId={p.id} paddockNome={p.nome} podeApoiador={pode('apoiador')} executar={executar} />;
  } else {
    // Gestão (enxugada em 22/10 e em 15/11): pedidos pendentes, convidar apoiador, recado (quando não há) e a entrada.
    painel = (
      <>
        {mostraPedidos && d.pedidos.length > 0 && (
          <div className="pd-bloco">
            <span className="pd-rotulo">Pedidos · {d.pedidos.length}</span>
            <ul className="pd-linhas">
              {d.pedidos.map((r) => (
                <li key={r.id}>
                  <span className="texto">
                    <b><LinkPiloto id={r.piloto_id} psn={r.piloto.psn_id} /></b>
                    <small className="muito-fraco">{r.mensagem ? `“${r.mensagem}” · ` : ''}{tempoRelativo(r.criado_em)}</small>
                  </span>
                  <button type="button" className="botao pequeno" disabled={acao.enviando}
                    onClick={() => executar(() => rpc('responder_pedido_paddock', { p_pedido: r.id, p_aprovar: true }),
                      `${r.piloto.psn_id} agora é membro.`)}>Aprovar</button>
                  <button type="button" className="pd-mais perigo" disabled={acao.enviando} aria-label={`Recusar ${r.piloto.psn_id}`}
                    onClick={() => executar(() => rpc('responder_pedido_paddock', { p_pedido: r.id, p_aprovar: false }),
                      `Pedido de ${r.piloto.psn_id} recusado.`)}>✕</button>
                </li>
              ))}
            </ul>
          </div>
        )}

        {pode('convidar') && (
          <ConvidarApoiador souLider={souLider} token={d.token} convites={d.convites} enviando={acao.enviando}
            apoiadores={apoiadores} teto={d.tetoApoiadores}
            onConvidar={(psn) => executar(() => rpc('convidar_paddock', { p_paddock: p.id, p_psn: psn }), `Convite de apoiador enviado para ${psn}.`)}
            onCancelarConvite={(c) => executar(() => rpc('cancelar_convite_paddock', { p_convite: c }), 'Convite desfeito.')}
            onGerarLink={() => executar(() => rpc('gerar_link_convite_paddock', { p_paddock: p.id }),
              d.token ? 'Link novo gerado. O anterior não vale mais.' : 'Link de apoiador gerado.')} />
        )}

        {pode('recado') && !d.recado && (
          <button type="button" className="pd-atalho" onClick={() => setFolha('recado')}>
            <span>Recado do paddock</span><span className="muito-fraco">Publicar ›</span>
          </button>
        )}

        {souLider ? (
          <Link to={`/paddock/${p.id}/personalizar`} className="pd-atalho">
            <span>Entrada: <b>{NOME_MODO_ENTRADA[p.modo_entrada]}</b></span>
            <span className="muito-fraco">Personalizar ›</span>
          </Link>
        ) : (
          <span className="pequeno muito-fraco">Entrada: {NOME_MODO_ENTRADA[p.modo_entrada]}</span>
        )}
      </>
    );
  }

  // Quem tem a permissão do recado mas não vê a Gestão publica pelo botão de antes.
  const recadoSemGestao = pode('recado') && !d.recado && !podeGerir;

  return (
    <div className="pagina-paddock" style={estiloDestaque(p)}>
      {/* Cabeçalho: banner, escudo, nome, papel e líder numa linha, descrição curta e o "⋯" */}
      <CapaPaddock visual={p} escudo={p.escudo_caminho} sigla={p.sigla} nome={p.nome}
        acao={(souLider || papel) && ativo ? (
          <button type="button" className="pd-sino" aria-expanded={folha === 'opcoes'} aria-label="Opções do paddock"
            onClick={() => setFolha('opcoes')}>⋯</button>
        ) : undefined}
        linha={(
          <span className="pd-linha-capa">
            {categoria && <span className={`pd-chip ${categoria.cls}`}>{categoria.nome}</span>}
            <span>Líder <LinkPiloto id={p.lider_id} psn={d.liderPsn} /></span>
          </span>
        )}>
        {p.descricao && <DescricaoPaddock texto={p.descricao} />}
        <span className="pd-numeros">
          <span><b>{membros.length}</b> membro{membros.length === 1 ? '' : 's'}</span>
          <span><b>{d.realizados}</b> lobby{d.realizados === 1 ? '' : 's'}</span>
        </span>
        <LinksPaddock links={p.links} />
      </CapaPaddock>

      {/* Cor do paddock no fundo da página, abaixo do cabeçalho */}
      <div className="fundo-paddock">
        {p.estado === 'suspenso' && (
          <p className="aviso erro">Paddock suspenso{p.motivo_suspensao ? `: ${p.motivo_suspensao}` : ''}. Os membros não conseguem abrir.</p>
        )}
        {p.estado === 'arquivado' && <p className="aviso erro">Paddock excluído (arquivado). Só o administrador vê.</p>}
        {d.meuConvite && ativo && (
          <div className="aviso ok pd-convite">
            <span>{d.meuConvite.convidado_por} convidou você para ser <b>★ piloto apoiador</b>.</span>
            <span className="linha-acoes">
              <button type="button" className="botao pequeno" disabled={acao.enviando}
                onClick={() => executar(() => rpc('responder_convite_paddock', { p_convite: d.meuConvite!.id, p_aceitar: true }), 'Agora você é piloto apoiador.')}>
                Aceitar
              </button>
              <button type="button" className="link-botao" disabled={acao.enviando}
                onClick={() => executar(() => rpc('responder_convite_paddock', { p_convite: d.meuConvite!.id, p_aceitar: false }))}>
                Recusar
              </button>
            </span>
          </div>
        )}
        {aviso && <p className="aviso ok" role="status">{aviso}</p>}
        {acao.erro && !folha && <Erro>{acao.erro}</Erro>}

        {/* Recado fixo (todos veem); quem tem a permissão edita pelo lápis */}
        {d.recado && (
          <div className="recado pd-recado">
            <p>📌 {d.recado.texto}</p>
            {pode('recado') && (
              <button type="button" className="pd-lapis" aria-label="Editar recado" onClick={() => setFolha('recado')}>✎</button>
            )}
            <small className="muito-fraco">{tempoRelativo(d.recado.publicado_em)}</small>
          </div>
        )}
        {recadoSemGestao && (
          <div><button type="button" className="botao secundario pequeno" onClick={() => setFolha('recado')}>Publicar recado</button></div>
        )}

        {/* Abas placar, com o resumo embaixo */}
        <div className="pd-seg" role="tablist" aria-label="Seções do paddock">
          {abas.map((a) => (
            <button key={a.id} type="button" role="tab" id={`aba-${a.id}`} aria-selected={aba === a.id}
              aria-controls={`painel-${a.id}`} onClick={() => mudarAba(a.id)}>
              {!!a.bolinha && <span className="pd-bolinha" aria-label={`${a.bolinha} pendente${a.bolinha === 1 ? '' : 's'}`}>{a.bolinha}</span>}
              {a.rotulo}<small>{a.resumo}</small>
            </button>
          ))}
        </div>
        <section className="pd-painel" role="tabpanel" id={`painel-${aba}`} aria-labelledby={`aba-${aba}`}>
          {painel}
        </section>
      </div>

      {folha === 'opcoes' && (
        <FolhaPaddock titulo={p.nome} onFechar={() => setFolha(null)}>
          <div className="pd-itens">
            {papel && (
              <label className="pd-item">
                <span>Silenciar avisos</span>
                <input type="checkbox" className="pd-chave" checked={d.meu?.silenciado ?? false} disabled={acao.enviando}
                  onChange={(e) => executar(() => rpc('silenciar_paddock', { p_paddock: p.id, p_silenciar: e.target.checked }))} />
              </label>
            )}
            {souLider && <Link to={`/paddock/${p.id}/personalizar`} className="pd-item"><span>Personalizar</span><span aria-hidden>›</span></Link>}
            <button type="button" className="pd-item" onClick={compartilhar}>
              <span>Compartilhar paddock</span><span className="muito-fraco">{copiado ? 'Link copiado' : '›'}</span>
            </button>
            {papel && papel !== 'lider' && (
              <div className="pd-item">
                <BotaoConfirmar classe="link-botao perigo" desabilitado={acao.enviando}
                  confirmar={eu?.apoiador_em ? 'Sair (deixa os lobbies e o apoio)' : 'Sair (deixa os lobbies que não começaram)'}
                  onConfirmar={async () => { if (await executar(() => rpc('sair_paddock', { p_paddock: p.id }))) navegar('/paddocks', { replace: true }); }}>
                  Sair do paddock
                </BotaoConfirmar>
              </div>
            )}
          </div>
          {acao.erro && <Erro>{acao.erro}</Erro>}
        </FolhaPaddock>
      )}
      {folha === 'recado' && (
        <FolhaPaddock titulo="Recado" onFechar={() => setFolha(null)}>
          <EditarRecado recado={d.recado} erro={acao.erro} enviando={acao.enviando}
            onPublicar={async (texto) => {
              if (await executar(() => rpc('publicar_recado_paddock', { p_paddock: p.id, p_texto: texto }),
                texto ? 'Recado publicado. Os membros foram avisados.' : 'Recado retirado.')) setFolha(null);
            }} />
        </FolhaPaddock>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Aba Membros (seção 18.15, parte C): busca, filtros por categoria e o menu "⋯"
// ---------------------------------------------------------------------------

type CategoriaMembro = 'lider' | 'mod' | 'apo' | 'pil';
type FiltroMembros = 'todos' | 'moderacao' | 'apo' | 'pil';
const NOME_CATEGORIA: Record<CategoriaMembro, string> = { lider: 'Líder', mod: 'Moderador', apo: '★ Apoiador', pil: 'Piloto' };
/** Nome curto de cada permissão, para a linha do moderador. */
const PERMISSAO_CURTA: Record<string, string> = {
  gerenciar_lobby: 'lobbies', sala: 'sala', convidar: 'convida', pedidos: 'pedidos', remover: 'remove', recado: 'recado', apoiador: 'apoiadores',
};

/** Dia e mês (12/10), para "Apoiador desde" e "entrou em". */
const diaMes = (iso: string) => new Date(iso).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' });

const categoriaDe = (m: MembroPaddock): CategoriaMembro =>
  m.papel === 'lider' ? 'lider' : m.papel === 'moderador' ? 'mod' : m.apoiador_em ? 'apo' : 'pil';

function MembrosDoPaddock({ paddockId, membros, meuId, souLider, tetoApoiadores, podeApoiador, podeRemover, enviando, executar }: {
  paddockId: string;
  membros: MembroPaddock[];
  meuId: string | undefined;
  /** Líder (ou administrador) com o paddock ativo: moderadores e permissões. */
  souLider: boolean;
  tetoApoiadores: number | null;
  podeApoiador: boolean;
  podeRemover: boolean;
  enviando: boolean;
  executar: (fn: () => Promise<unknown>, sucesso?: string) => Promise<boolean>;
}) {
  const [busca, setBusca] = useState('');
  const [filtro, setFiltro] = useState<FiltroMembros>('todos');
  const [menu, setMenu] = useState<string | null>(null);
  const conta = (c: CategoriaMembro) => membros.filter((m) => categoriaDe(m) === c).length;
  const termo = busca.trim().toLowerCase();
  const visiveis = membros.filter((m) => {
    const c = categoriaDe(m);
    const naCategoria = filtro === 'todos' || (filtro === 'moderacao' ? c === 'lider' || c === 'mod' : c === filtro);
    return naCategoria && (!termo || m.piloto.psn_id.toLowerCase().includes(termo));
  });
  const apoiadores = conta('apo');

  const linha = (m: MembroPaddock) => {
    const c = categoriaDe(m);
    if (c === 'lider') return 'Líder do paddock';
    if (c === 'mod') {
      const perms = m.permissoes.filter((x) => PERMISSAO_CURTA[x]).map((x) => PERMISSAO_CURTA[x]);
      return `Moderador · ${perms.length ? perms.join(', ') : 'sem permissões'}`;
    }
    if (c === 'apo') return `Apoiador desde ${diaMes(m.apoiador_em!)}`;
    return `Piloto · entrou em ${diaMes(m.entrou_em)}`;
  };

  return (
    <>
      <label className="rk-busca">
        <Icone.Busca />
        <input type="search" value={busca} onChange={(e) => setBusca(e.target.value)} placeholder="Buscar membro pelo ID da PSN"
          aria-label="Buscar membro pelo ID da PSN" autoCapitalize="off" autoCorrect="off" spellCheck={false} />
      </label>
      <div className="pd-filtros" role="group" aria-label="Filtrar membros">
        {([['todos', `Todos · ${membros.length}`], ['moderacao', `Moderação · ${conta('lider') + conta('mod')}`],
          ['apo', `Apoiadores · ${apoiadores}`], ['pil', `Pilotos · ${conta('pil')}`]] as [FiltroMembros, string][])
          .map(([f, rotulo]) => (
            <button key={f} type="button" className={f === 'apo' ? 'ex' : undefined} aria-pressed={filtro === f}
              onClick={() => { setFiltro(f); setMenu(null); }}>{rotulo}</button>
          ))}
      </div>

      {visiveis.length === 0 ? <p className="fraco">Ninguém encontrado.</p> : (
        <ul className="lista-membros pd-membros">
          {visiveis.map((m) => {
            const c = categoriaDe(m);
            const eu = m.piloto_id === meuId;
            // Líder remove qualquer membro; moderador com a permissão, só membros comuns.
            const remove = podeRemover && c !== 'lider' && !eu && (souLider || m.papel === 'membro');
            const temMenu = !eu && c !== 'lider' && ((podeApoiador && m.papel === 'membro') || souLider || remove);
            return (
              <li key={m.piloto_id} className="pd-membro">
                <span className={`pd-av ${c}`}><Avatar caminho={m.piloto.avatar_caminho} nome={m.piloto.psn_id} tamanho={36} /></span>
                <span className="texto">
                  <b><LinkPiloto id={m.piloto_id} psn={m.piloto.psn_id} /> <span className={`pd-chip ${c}`}>{NOME_CATEGORIA[c]}</span></b>
                  <small className="muito-fraco">{linha(m)}{eu ? ' · você' : ''}</small>
                </span>
                {temMenu ? (
                  <button type="button" className="pd-mais" aria-expanded={menu === m.piloto_id} aria-label={`Ações de ${m.piloto.psn_id}`}
                    onClick={() => setMenu(menu === m.piloto_id ? null : m.piloto_id)}>⋯</button>
                ) : <span />}
                {menu === m.piloto_id && (
                  <MenuMembro paddockId={paddockId} m={m} souLider={souLider} podeApoiador={podeApoiador} podeRemover={remove}
                    enviando={enviando} executar={async (fn, sucesso) => { const ok = await executar(fn, sucesso); if (ok) setMenu(null); return ok; }} />
                )}
              </li>
            );
          })}
        </ul>
      )}
      {podeApoiador && (
        <small className="muito-fraco pd-numeros">{apoiadores}{tetoApoiadores != null ? ` de ${tetoApoiadores}` : ''} apoiadores</small>
      )}
    </>
  );
}

/** Menu "⋯" de um membro: apoiador, moderador, permissões e remover, conforme quem olha. */
function MenuMembro({ paddockId, m, souLider, podeApoiador, podeRemover, enviando, executar }: {
  paddockId: string; m: MembroPaddock; souLider: boolean; podeApoiador: boolean; podeRemover: boolean; enviando: boolean;
  executar: (fn: () => Promise<unknown>, sucesso?: string) => Promise<boolean>;
}) {
  const [permissoes, setPermissoes] = useState<PermissaoPaddock[] | null>(null);
  const psn = m.piloto.psn_id;
  const moderador = m.papel === 'moderador';
  const alternar = (x: PermissaoPaddock) => setPermissoes((ps) => ps && (ps.includes(x) ? ps.filter((y) => y !== x) : [...ps, x]));

  return (
    <div className="pd-menu">
      <span className="linha-acoes">
        {podeApoiador && m.papel === 'membro' && (m.apoiador_em ? (
          <BotaoConfirmar classe="botao secundario pequeno" desabilitado={enviando} confirmar="Tirar (sai dos exclusivos)"
            onConfirmar={() => executar(() => rpc('definir_apoiador', { p_paddock: paddockId, p_piloto: m.piloto_id, p_apoiador: false }),
              `${psn} deixou de ser apoiador.`)}>
            Tirar de apoiador
          </BotaoConfirmar>
        ) : (
          <button type="button" className="botao pequeno pd-ouro" disabled={enviando}
            onClick={() => executar(() => rpc('definir_apoiador', { p_paddock: paddockId, p_piloto: m.piloto_id, p_apoiador: true }),
              `${psn} agora é piloto apoiador.`)}>
            ★ Apoiador
          </button>
        ))}
        {souLider && moderador && (
          <button type="button" className="botao secundario pequeno" disabled={enviando}
            onClick={() => setPermissoes(permissoes ? null : m.permissoes.filter((x) => x !== 'criar_lobby'))}>Permissões</button>
        )}
        {souLider && (
          <button type="button" className="botao secundario pequeno" disabled={enviando}
            onClick={() => executar(() => rpc('definir_moderador_paddock', { p_paddock: paddockId, p_piloto: m.piloto_id, p_moderador: !moderador }),
              moderador ? `${psn} deixou de ser moderador.` : `${psn} agora é moderador.`)}>
            {moderador ? 'Tirar moderador' : 'Moderador'}
          </button>
        )}
        {podeRemover && (
          <BotaoConfirmar classe="botao perigo pequeno" desabilitado={enviando} confirmar="Remover (sai dos lobbies do paddock)"
            onConfirmar={() => executar(() => rpc('remover_membro_paddock', { p_paddock: paddockId, p_piloto: m.piloto_id }),
              `${psn} foi removido. Ele só volta por convite.`)}>
            Remover
          </BotaoConfirmar>
        )}
      </span>
      {permissoes && (
        <div className="pilha" style={{ gap: '.35rem' }}>
          {PERMISSOES_PADDOCK.map((x) => (
            <label key={x.id} className="opcao">
              <input type="checkbox" checked={permissoes.includes(x.id)} onChange={() => alternar(x.id)} /> {x.nome}
            </label>
          ))}
          <div>
            <button type="button" className="botao pequeno" disabled={enviando}
              onClick={() => executar(() => rpc('definir_permissoes_moderador', { p_paddock: paddockId, p_piloto: m.piloto_id, p_permissoes: permissoes }),
                `Permissões de ${psn} salvas.`)}>Salvar permissões</button>
          </div>
        </div>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Aba Lobbies (seção 18.15, parte B): filtros, lobby trancado e a folha com o que fazer
// ---------------------------------------------------------------------------

type FiltroLobbies = 'todos' | 'paddock' | 'exclusivos';

function LobbiesDoPaddock({ paddock: p, lobbies, podeCriar, souMembro, corroNoExclusivo, enviando, onEntrarAberto }: {
  paddock: Paddock;
  lobbies: LobbyStatus[];
  podeCriar: boolean;
  /** Membro do paddock (ou administrador); quem é de fora vê tudo trancado. */
  souMembro: boolean;
  /** Corre nos exclusivos: líder, moderador, apoiador ou administrador. */
  corroNoExclusivo: boolean;
  enviando: boolean;
  onEntrarAberto: () => void;
}) {
  const [filtro, setFiltro] = useState<FiltroLobbies>('todos');
  const [aberto, setAberto] = useState<string | null>(null);
  const exclusivos = lobbies.filter((l) => l.configuracoes?.exclusivo).length;
  const visiveis = lobbies.filter((l) => filtro === 'todos' || (filtro === 'exclusivos') === !!l.configuracoes?.exclusivo);

  return (
    <>
      {(exclusivos > 0 || podeCriar) && (
      <div className="cabeca-painel pd-cabeca-lob">
      {exclusivos > 0 ? (
        <div className="pd-filtros" role="group" aria-label="Filtrar lobbies">
          {([['todos', `Todos · ${lobbies.length}`], ['paddock', `Paddock · ${lobbies.length - exclusivos}`], ['exclusivos', `★ Exclusivos · ${exclusivos}`]] as [FiltroLobbies, string][])
            .map(([f, rotulo]) => (
              <button key={f} type="button" className={f === 'exclusivos' ? 'ex' : undefined} aria-pressed={filtro === f}
                onClick={() => { setFiltro(f); setAberto(null); }}>{rotulo}</button>
            ))}
        </div>
      ) : <span />}
        {podeCriar && <Link to={`/lobbies/novo?paddock=${p.id}`} className="botao pequeno">+ Lobby</Link>}
      </div>
      )}

      {visiveis.length === 0 ? <p className="fraco">{lobbies.length ? 'Nenhum lobby neste filtro.' : 'Nenhum lobby marcado.'}</p> : (
        <ul className="pd-lobs">
          {visiveis.map((l) => {
            const exclusivo = !!l.configuracoes?.exclusivo;
            const trancado = !souMembro || (exclusivo && !corroNoExclusivo);
            const conteudo = (
              <>
                <span className="pd-lob-hora"><b>{formatarHora(l.horario_largada)}</b><small>{formatarDia(l.horario_largada)}</small></span>
                <span className="pd-lob-info">
                  <span className="pd-lob-nome">{l.nome}</span>
                  <span className="pd-lob-linha">
                    {exclusivo && <span className="pd-chip ex">★ Exclusivo</span>}
                    {l.status === 'na_pista' && <span className="pd-chip pista">Na pista</span>}
                    <span className={l.tipo === 'competitiva' ? 'pd-chip comp' : 'pd-chip ami'}>{l.tipo === 'competitiva' ? 'Competitiva' : 'Amistosa'}</span>
                    <span className="pd-lob-pista">{l.pista}</span>
                  </span>
                </span>
                {trancado
                  ? <span className="pd-cadeado" aria-label={souMembro ? 'Só apoiadores' : 'Só membros'}>🔒</span>
                  : (
                    <span className="pd-vagas" aria-label={`${l.inscritos} de ${l.vagas} vagas ocupadas`}>
                      {l.inscritos}/{l.vagas}
                      <i style={{ '--p': `${Math.min(100, Math.round((l.inscritos / Math.max(1, l.vagas)) * 100))}%` } as CSSProperties} />
                    </span>
                  )}
              </>
            );
            return (
              <li key={l.id} className={exclusivo ? 'ex' : undefined}>
                {trancado ? (
                  <button type="button" className="pd-lob" aria-expanded={aberto === l.id} onClick={() => setAberto(aberto === l.id ? null : l.id)}>
                    {conteudo}
                  </button>
                ) : <Link to={`/lobby/${l.id}`} className="pd-lob">{conteudo}</Link>}
                {trancado && aberto === l.id && (
                  <FolhaTrancado lobby={l} paddock={p} souMembro={souMembro} enviando={enviando} onEntrarAberto={onEntrarAberto} />
                )}
              </li>
            );
          })}
        </ul>
      )}
    </>
  );
}

/** O que fazer para correr num lobby trancado: entrar no paddock ou virar apoiador (seção 60.6, item 7). */
function FolhaTrancado({ lobby: l, paddock: p, souMembro, enviando, onEntrarAberto }: {
  lobby: LobbyStatus; paddock: Paddock; souMembro: boolean; enviando: boolean; onEntrarAberto: () => void;
}) {
  const exclusivo = !!l.configuracoes?.exclusivo;
  const b = bloqueioDoLobby({ exclusivo, souMembro, paddockAberto: p.modo_entrada === 'aberto', linkApoio: p.link_apoio, sigla: p.sigla });
  return (
    <div className="pd-folha pd-folha-linha">
      <b>{exclusivo && souMembro ? 'Só apoiadores' : 'Só membros'}</b>
      <span className="linha-acoes">
        {b.acao === 'entrar_paddock_aberto' && (
          <button type="button" className="botao pequeno" disabled={enviando} onClick={onEntrarAberto}>{b.texto}</button>
        )}
        {b.acao === 'link_apoio' && p.link_apoio && (
          <a href={p.link_apoio} target="_blank" rel="noopener noreferrer" className="botao pequeno pd-ouro">Apoiar ↗</a>
        )}
        <Link to={`/lobby/${l.id}`} className="botao secundario pequeno">Ver</Link>
      </span>
    </div>
  );
}

/** Editor do recado, dentro da folha: publicar, trocar ou tirar. */
function EditarRecado({ recado, erro, enviando, onPublicar }: {
  recado: { texto: string; publicado_em: string } | null;
  erro: string | null;
  enviando: boolean;
  onPublicar: (texto: string) => Promise<void>;
}) {
  const { parametros } = useSessao();
  const [texto, setTexto] = useState(recado?.texto ?? '');
  const max = parametros.paddockTextoMax;
  const enviar = (e: FormEvent) => {
    e.preventDefault();
    if (texto.length <= max) onPublicar(texto.trim());
  };
  return (
    <form className="pilha" onSubmit={enviar}>
      <label className="campo">
        <textarea value={texto} onChange={(e) => setTexto(e.target.value)} rows={3} maxLength={max + 20}
          placeholder="Ex.: Treino livre sexta às 21h" aria-label="Recado do paddock" aria-invalid={texto.length > max} />
        <small className={texto.length > max ? 'invalido' : undefined}>{texto.length}/{max}</small>
      </label>
      {erro && <Erro>{erro}</Erro>}
      <div className="linha-acoes">
        <button className="botao" disabled={enviando || texto.length > max || !texto.trim()}>Publicar</button>
        {recado && <button type="button" className="botao secundario" disabled={enviando} onClick={() => onPublicar('')}>Tirar recado</button>}
      </div>
    </form>
  );
}

/** Convite de piloto apoiador (seção 60.7): pelo ID da PSN ou pelo link; quem aceita entra como apoiador. */
function ConvidarApoiador({ souLider, token, convites, enviando, apoiadores, teto, onConvidar, onCancelarConvite, onGerarLink }: {
  souLider: boolean;
  token: string | null;
  convites: ConviteEnviado[];
  enviando: boolean;
  apoiadores: number;
  /** Teto de apoiadores (só para quem marca apoiadores; null = não mostra). */
  teto: number | null;
  onConvidar: (psn: string) => Promise<boolean>;
  onCancelarConvite: (id: string) => void;
  onGerarLink: () => void;
}) {
  const [psn, setPsn] = useState('');
  const [copiado, setCopiado] = useState(false);
  const enviar = async (e: FormEvent) => {
    e.preventDefault();
    if (psn.trim() && await onConvidar(psn.trim())) setPsn('');
  };
  const copiar = async () => {
    if (!token) return;
    try {
      await navigator.clipboard.writeText(urlConvite(token));
      setCopiado(true);
      setTimeout(() => setCopiado(false), 2000);
    } catch { /* o link continua visível para copiar à mão */ }
  };

  return (
    <div className="pd-bloco">
      <span className="pd-rotulo">★ Convidar apoiador{teto != null ? ` · ${apoiadores} de ${teto}` : ''}</span>
      <form className="pd-linha-form" onSubmit={enviar}>
        <input value={psn} onChange={(e) => setPsn(e.target.value)} placeholder="ID da PSN" aria-label="ID da PSN do piloto apoiador"
          autoCapitalize="off" autoCorrect="off" spellCheck={false} />
        <button className="botao pequeno" disabled={enviando || !psn.trim()}>Convidar</button>
      </form>
      {convites.length > 0 && (
        <ul className="pd-linhas">
          {convites.map((c) => (
            <li key={c.id}>
              <span className="texto">
                <b>{c.piloto.psn_id}</b>
                <small className="muito-fraco">aguardando · vence {formatarDia(c.vence_em).toLowerCase()}</small>
              </span>
              <button type="button" className="link-botao perigo" disabled={enviando} onClick={() => onCancelarConvite(c.id)}>Desfazer</button>
            </li>
          ))}
        </ul>
      )}
      {token ? (
        <div className="pd-link">
          <code title={urlConvite(token)}>{urlConvite(token).replace(/^https?:\/\//, '')}</code>
          <button type="button" className="botao secundario pequeno" onClick={copiar}>{copiado ? 'Copiado' : 'Copiar'}</button>
          {souLider && (
            <BotaoConfirmar classe="link-botao" desabilitado={enviando} confirmar="Gerar novo (o atual para de valer)" onConfirmar={onGerarLink}>
              Novo
            </BotaoConfirmar>
          )}
        </div>
      ) : souLider ? (
        <div><button type="button" className="link-botao" disabled={enviando} onClick={onGerarLink}>Gerar link de apoiador</button></div>
      ) : null}
    </div>
  );
}
