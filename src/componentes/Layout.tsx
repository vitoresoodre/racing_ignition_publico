import { useEffect, useState, type CSSProperties, type ReactNode } from 'react';
import { Link, NavLink, Outlet, useLocation, useOutletContext } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { useSessao, useVerPi, useVerRivais } from '../lib/sessao';
import { useApresentacaoPublica } from '../lib/apresentacaoPublica';
import { Icone } from './comuns';
import { Avatar } from './Avatar';
import { AvisoAtualizacao } from './AvisoAtualizacao';
import { AvisoVencimento } from './AvisoVencimento';
import { IconeMais, MenuMais } from './MenuMais';
import { aCadaComAbaVisivel } from '../lib/usarDados';

/** Quantidade de avisos não lidos (atualiza a cada 3 min com a aba visível e ao ler os avisos). */
export function useNaoLidas(ativo: boolean) {
  const [quantidade, setQuantidade] = useState(0);
  const { pathname } = useLocation();
  useEffect(() => {
    if (!ativo) return;
    const buscar = () =>
      supabase.from('notificacao').select('id', { count: 'exact', head: true }).is('lida_em', null)
        .then(({ count }) => setQuantidade(count ?? 0));
    buscar();
    const parar = aCadaComAbaVisivel(buscar, 180000);
    window.addEventListener('avisos-lidos', buscar);
    return () => {
      parar();
      window.removeEventListener('avisos-lidos', buscar);
    };
  }, [ativo, pathname]);
  return quantidade;
}

/**
 * Quanto do turno aberto já passou (0 a 100), para o anel da foto no topo (seção 6.5).
 * Uma leitura ao abrir o app; sem turno aberto ou sem resposta, null (anel cheio).
 */
function useAndamentoTurno(ativo: boolean) {
  const [andamento, setAndamento] = useState<number | null>(null);
  useEffect(() => {
    if (!ativo) return;
    let vivo = true;
    supabase.from('turno').select('inicio, fim').is('fechado_em', null).maybeSingle().then(({ data, error }) => {
      if (!vivo || error || !data) return;
      const t = data as { inicio: string; fim: string };
      const ini = new Date(t.inicio).getTime();
      const total = new Date(t.fim).getTime() - ini;
      if (total > 0) setAndamento(Math.min(100, Math.max(0, ((Date.now() - ini) / total) * 100)));
    });
    return () => { vivo = false; };
  }, [ativo]);
  return andamento;
}

const CHAVE_POSICAO = 'ri-minha-posicao';

/**
 * Posição do piloto no ranking geral, para o selo do Ranking na barra de baixo.
 * Guardada na sessão do navegador (abre na hora com o último valor) e atualizada ao
 * abrir o app e ao voltar ao foco. Sem resposta ou fora do ranking: null (sem selo).
 */
function useMinhaPosicao(id: string | undefined, ativo: boolean) {
  const [minha, setMinha] = useState<{ posicao: number | null; percentual: number | null }>(() => {
    try {
      const salvo = JSON.parse(sessionStorage.getItem(CHAVE_POSICAO) ?? 'null') as { id: string; posicao: number | null; percentual?: number | null } | null;
      return salvo && salvo.id === id ? { posicao: salvo.posicao, percentual: salvo.percentual ?? null } : { posicao: null, percentual: null };
    } catch {
      return { posicao: null, percentual: null };
    }
  });
  useEffect(() => {
    if (!id || !ativo) return;
    let vivo = true;
    const buscar = () => {
      supabase.from('ranking').select('posicao, percentual').eq('id', id).maybeSingle().then(({ data, error }) => {
        if (!vivo || error) return;
        const linha = data as { posicao: number; percentual: number | null } | null;
        const nova = { posicao: linha?.posicao ?? null, percentual: linha?.percentual ?? null };
        setMinha(nova);
        try { sessionStorage.setItem(CHAVE_POSICAO, JSON.stringify({ id, ...nova })); } catch { /* sem armazenamento */ }
      });
    };
    buscar();
    const aoVoltar = () => { if (document.visibilityState === 'visible') buscar(); };
    document.addEventListener('visibilitychange', aoVoltar);
    return () => {
      vivo = false;
      document.removeEventListener('visibilitychange', aoVoltar);
    };
  }, [id, ativo]);
  return ativo ? minha : { posicao: null, percentual: null };
}

/** O que o Layout já consultou e a tela aberta pode usar sem consultar de novo. */
export interface ContextoLayout {
  naoLidas: number;
  /** Posição no ranking geral (null fora do ranking ou com o PI escondido). */
  posicao: number | null;
  /** "Top X%" na última atualização das divisões. */
  percentual: number | null;
}
export const useLayout = () => useOutletContext<ContextoLayout>();

interface ItemNav {
  para: string;
  nome: string;
  curto?: string;
  icone: ReactNode;
  fim?: boolean;
  destaque?: boolean;
  classe?: string;
  selo?: string;
}

export function Layout() {
  const { sessao, piloto, verPaddock } = useSessao();
  const verRivais = useVerRivais();
  const naoLidas = useNaoLidas(!!sessao);
  const verPi = useVerPi();
  const { posicao, percentual } = useMinhaPosicao(piloto?.id, verPi);
  const andamentoTurno = useAndamentoTurno(!!sessao && verPi);
  const perfil = piloto ? `/piloto/${piloto.id}` : '/perfil';
  // Menu "Mais" da barra de baixo (seção 6.4): Instagram, Discord e os links da plataforma.
  const [mais, setMais] = useState(false);
  // A tela de login não mostra a barra do topo (lá ela só teria a marca).
  const { pathname } = useLocation();
  const semTopo = pathname === '/entrar';
  useEffect(() => { setMais(false); }, [pathname]);
  // A apresentação (seção 64) tem o próprio topo: sem o topo, a barra e o rodapé do app.
  const apresentacao = useApresentacaoPublica(!sessao && pathname === '/');
  const telaSolta = pathname === '/admin/previa-apresentacao' || (pathname === '/' && !sessao && apresentacao?.ligada !== false);
  // Brilho do fundo na cor da divisão do piloto (estilo.css, body[data-divisao]); sem divisão, laranja.
  const divisao = verPi ? piloto?.divisao ?? null : null;
  useEffect(() => {
    if (divisao) document.body.dataset.divisao = divisao;
    else delete document.body.dataset.divisao;
  }, [divisao]);

  const inicio: ItemNav = { para: '/', nome: 'Início', icone: <Icone.Inicio />, fim: true, destaque: true };
  const lobbies: ItemNav = { para: '/lobbies', nome: 'Lobbies', icone: <Icone.Lobbies /> };
  const corridas: ItemNav = { para: '/minhas', nome: 'Minhas corridas', curto: 'Corridas', icone: <Icone.Minhas /> };
  const paddock: ItemNav = { para: '/paddocks', nome: 'Paddock', icone: <Icone.Paddock /> };
  const ranking: ItemNav = { para: '/ranking', nome: 'Ranking', icone: <Icone.Ranking />, classe: 'ranking', selo: posicao ? `${posicao}º` : undefined };
  const perfilItem: ItemNav = { para: perfil, nome: 'Perfil', icone: <Icone.Perfil /> };
  const avisos: ItemNav = { para: '/avisos', nome: 'Avisos', icone: <Icone.Sino /> };
  const rivais: ItemNav = { para: '/rivais', nome: 'Rivais', icone: <Icone.Rivais /> };
  // Em cima (computador), Início vem primeiro e cabem todos. O perfil fica na foto, ao lado do sininho.
  const itensTopo = [inicio, lobbies, corridas, ...(verPaddock ? [paddock] : []), ...(verPi ? [ranking] : []), ...(verRivais ? [rivais] : [])];
  // Embaixo (celular), cinco itens com o Início no meio: Lobbies, Ranking, Início, Paddock e o Mais (seção 6.4).
  // Minhas corridas saiu da barra em 29/11 (fica no Início e no menu de cima).
  // O que a pessoa não vê dá lugar ao Perfil (e, sem os dois, a Avisos); o perfil também está na foto do topo.
  const finais = verPi && verPaddock ? [ranking, paddock]
    : verPi ? [ranking, perfilItem]
      : verPaddock ? [paddock, perfilItem]
        : [avisos, perfilItem];
  const itensBaixo = [lobbies, finais[0], inicio, finais[1]];

  if (telaSolta) return <Outlet context={{ naoLidas, posicao, percentual } satisfies ContextoLayout} />;

  return (
    <>
      {!semTopo && <header className="topo">
        <Link to="/" className="marca" aria-label="Racing Ignition, ir para o início" title="Início">
          <img src="/icons/simbolo.svg" alt="" />
          <span>Racing <b>Ignition</b></span>
        </Link>
        <span className="espaco" />
        {sessao && (
          <nav className="nav-topo" aria-label="Principal">
            {itensTopo.map((i) => (
              <NavLink key={i.nome} to={i.para} end={i.fim} className={({ isActive }) => (isActive ? 'ativo' : '')}>
                {i.nome}
              </NavLink>
            ))}
          </nav>
        )}
        {sessao && (
          <NavLink to="/ajuda" className={({ isActive }) => `sino ajuda${isActive ? ' ativo' : ''}`} aria-label="Ajuda" title="Ajuda">
            <Icone.Ajuda />
          </NavLink>
        )}
        {sessao && (
          <Link to="/avisos" className="sino" aria-label={naoLidas ? `Avisos, ${naoLidas} não lidos` : 'Avisos'}>
            <Icone.Sino />
            {naoLidas > 0 && <span className="contador">{naoLidas > 9 ? '9+' : naoLidas}</span>}
          </Link>
        )}
        {sessao && piloto && (
          <Link to={perfil} className="foto-topo" aria-label="Meu perfil" title="Meu perfil"
            style={{ '--anel': `${andamentoTurno ?? 100}%` } as CSSProperties}>
            <Avatar caminho={piloto.avatar_caminho} nome={piloto.psn_id} tamanho={34} />
          </Link>
        )}
      </header>}

      <main className={semTopo ? 'sem-topo' : undefined}>
        <AvisoAtualizacao />
        {sessao && <AvisoVencimento />}
        <Outlet context={{ naoLidas, posicao, percentual } satisfies ContextoLayout} />
        <footer className="rodape">
          {/* Na tela de entrar, a versão já aparece abaixo dos botões. */}
          {!semTopo && <span className="rodape-versao sozinha">v{__VERSAO__}</span>}
          <span className="rodape-social">
            <a href="https://www.instagram.com/racingignition/" target="_blank" rel="noopener" aria-label="Instagram do Racing Ignition">
              <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2"
                strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                <rect x="3" y="3" width="18" height="18" rx="5" />
                <circle cx="12" cy="12" r="4" />
                <circle cx="17.5" cy="6.5" r=".6" fill="currentColor" />
              </svg>
              <span>@racingignition</span>
            </a>
          </span>
          <span className="rodape-legal">
            <a href="/regras/">Regras da pista</a>
            <Link to="/termos">Termos de uso</Link>
            <Link to="/privacidade">Privacidade</Link>
          </span>
        </footer>
      </main>

      {sessao && (
        <nav className="nav-baixo" aria-label="Principal">
          {itensBaixo.map((i) => (
            <NavLink key={i.nome} to={i.para} end={i.fim}
              aria-label={i.selo ? `${i.nome}, você é o ${i.selo}` : undefined}
              className={({ isActive }) => [isActive ? 'ativo' : '', i.destaque ? 'inicio' : '', i.classe ?? ''].join(' ').trim()}>
              {i.destaque ? <span className="botao-inicio">{i.icone}</span> : i.icone}
              {i.selo && <span className="selo-pos" aria-hidden>{i.selo}</span>}
              {i.curto ?? i.nome}
            </NavLink>
          ))}
          <button type="button" className={mais ? 'ativo' : undefined} aria-haspopup="dialog" aria-expanded={mais} onClick={() => setMais(true)}>
            <IconeMais />
            Mais
          </button>
        </nav>
      )}
      {sessao && mais && <MenuMais onFechar={() => setMais(false)} />}
    </>
  );
}
