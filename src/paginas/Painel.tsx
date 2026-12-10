import { emAvaliacao, textoAvaliacao } from '../lib/avaliacao';
import { useEffect, type ReactNode } from 'react';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { DISCORD_COMUNIDADE, IconeDiscord } from '../componentes/DiscordComunidade';
import { CarrosselInicio } from '../componentes/CarrosselInicio';
import { Link, useNavigate } from 'react-router-dom';
import {
  ehAdministrador, usePodeCriarCampeonato, usePodeCriarTime, usePodePagar, usePodeSalvarLobby, useSessao, useVerComissario, useVerPi,
} from '../lib/sessao';
import { CartaoCopaGojira } from '../componentes/CartaoCopaGojira';
import { CartaoExposicaoPinturas } from '../componentes/CartaoExposicaoPinturas';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarPI } from '../lib/formato';
import { NOME_PLANO } from '../lib/planos';
import { CHAVE_CONVITE_PENDENTE } from '../lib/paddock';
import { carregarNumeros, carregarPaddock, ehNovidade } from '../lib/inicio';
import { ChipDivisao, Erro, Icone } from '../componentes/comuns';
import { GuiaIphone } from '../componentes/GuiaIphone';
import { Avatar } from '../componentes/Avatar';
import { useLayout } from '../componentes/Layout';
import { CartaoAgoraCorrida, CartaoAgoraHost, agoraDasCorridas, carregarMinhasCorridas } from './MinhasCorridas';
import { baixarGuia, textoTurno } from './Ranking';

type Etiqueta = 'novo' | 'admin';

interface Rapida { para: string; titulo: string; linha: string; icone: ReactNode; principal?: boolean; etiqueta?: Etiqueta }

interface Item {
  titulo: string;
  descricao: string;
  icone: ReactNode;
  /** Destino; sem ele, `href` (site de fora) ou `acao` (ex.: baixar o guia). */
  para?: string;
  href?: string;
  acao?: () => void;
  /** Informação à direita (texto simples). */
  lado?: ReactNode;
  /** Contador laranja à direita (só aparece acima de zero). */
  contador?: number | null;
  etiqueta?: Etiqueta;
}

const TEXTO_ETIQUETA: Record<Etiqueta, string> = { novo: 'NOVO', admin: 'SÓ ADMIN' };
const contar = (n: number) => (n > 99 ? '99+' : String(n));

/**
 * Início (seção 39 da especificação): cabeçalho com PI, posição e turno; cartão "agora";
 * "Organizar uma corrida" em botões grandes; e o resto das funções em grupos de lista.
 * Cada item só aparece para quem já pode usar a função. A tela abre na hora, com o que
 * a sessão já tem, e os números entram quando chegam.
 */
export function Painel() {
  const { piloto, parametros, verPaddock, sair } = useSessao();
  const { naoLidas, posicao, percentual } = useLayout();
  const navegar = useNavigate();

  // Link de convite aberto antes do login: continua nele.
  useEffect(() => {
    try {
      const pendente = sessionStorage.getItem(CHAVE_CONVITE_PENDENTE);
      if (pendente) {
        sessionStorage.removeItem(CHAVE_CONVITE_PENDENTE);
        navegar(pendente, { replace: true });
      }
    } catch { /* sem armazenamento: nada a fazer */ }
  }, [navegar]);

  const verPi = useVerPi();
  const verComissario = useVerComissario();
  const podePagar = usePodePagar();
  const podeCriarTime = usePodeCriarTime();
  const podeSalvarLobby = usePodeSalvarLobby();
  const podeCriarCampeonato = usePodeCriarCampeonato();
  const admin = ehAdministrador(piloto);
  const porTurno = verPi && parametros.modoDivisao === 1;
  const meuId = piloto?.id ?? '';
  const guia = useAcao();

  // Três blocos independentes: nenhum segura a tela nem os outros.
  const corridas = useDados(async () => (meuId ? carregarMinhasCorridas(meuId, false) : null), [meuId]);
  const numeros = useDados(() => carregarNumeros({ turno: porTurno, comissario: verComissario }), [porTurno, verComissario]);
  const paddock = useDados(async () => (verPaddock && meuId ? carregarPaddock(meuId, podeCriarCampeonato) : null),
    [verPaddock, meuId, podeCriarCampeonato]);

  if (!piloto) return null;

  const agora = corridas.dados ? agoraDasCorridas(corridas.dados, parametros) : null;
  const turno = numeros.dados?.turno ?? null;
  const pad = paddock.dados;

  const rapidas: Rapida[] = [
    { para: '/lobbies/novo', titulo: 'Criar lobby', linha: parametros.moduloPi || admin ? 'Competitiva ou amistosa' : 'Marque uma corrida e chame a galera', icone: <Icone.Criar />, principal: true },
    ...(podeSalvarLobby ? [{
      para: '/lobbies/novo?modelos=1', titulo: 'Lobbies salvos', linha: 'Crie de novo com 2 toques', icone: <Icone.Modelo />,
      etiqueta: parametros.moduloLobbySalvo < 1 ? 'admin' as const : undefined,
    }] : []),
    ...(podeCriarTime ? [{
      para: '/lobbies/novo?time=1', titulo: 'Corrida em time', linha: 'Amistosa em duplas', icone: <Icone.Time />,
      etiqueta: parametros.moduloCorridaTime < 1 ? 'admin' as const : ehNovidade('time') ? 'novo' as const : undefined,
    }] : []),
    ...(verPaddock ? [{
      para: pad?.campeonato?.para ?? '/paddocks', titulo: 'Campeonato', linha: pad?.campeonato?.linha ?? 'Inscrições e classificação',
      icone: <Icone.Ranking />, etiqueta: ehNovidade('campeonato') ? 'novo' as const : undefined,
    }] : []),
  ];

  const grupos: { titulo: string; itens: Item[] }[] = [
    {
      titulo: 'Correr',
      itens: [
        {
          para: '/lobbies', titulo: 'Lobbies', descricao: 'Encontre uma corrida e entre no grid', icone: <Icone.Lobbies />,
          lado: numeros.dados?.marcados != null ? `${numeros.dados.marcados} marcado${numeros.dados.marcados === 1 ? '' : 's'}` : null,
        },
        {
          para: '/minhas', titulo: 'Minhas corridas', icone: <Icone.Minhas />,
          descricao: verPi ? 'Inscrições, resultados e lobbies criados' : 'Inscrições e lobbies criados',
          contador: agora?.esperandoHost.length,
        },
        ...(verPi ? [{
          para: '/ranking', titulo: 'Ranking', descricao: `Quem pontuou nos últimos ${parametros.janelaRankingDias} dias`, icone: <Icone.Ranking />,
          lado: posicao ? `${posicao}º` : null,
        }] : []),
      ],
    },
    {
      titulo: 'Paddock',
      itens: verPaddock ? [
        {
          para: '/paddocks', titulo: 'Meus paddocks', descricao: 'Seus grupos e os lobbies deles', icone: <Icone.Paddock />,
          lado: !pad?.paddocks.length ? null : pad.paddocks.length === 1 ? pad.paddocks[0].sigla : `${pad.paddocks.length} paddocks`,
        },
        { para: '/paddocks?aba=explorar', titulo: 'Explorar paddocks', descricao: 'Ache um grupo para entrar', icone: <Icone.Busca /> },
        { para: '/paddocks?aba=convites', titulo: 'Convites', descricao: 'Convites e pedidos de entrada', icone: <Icone.Carta />, contador: pad?.convites },
      ] : [],
    },
    {
      // Discord fora dos banners (seção 39.2): uma linha, como as outras funções.
      titulo: 'Comunidade',
      itens: [
        { href: DISCORD_COMUNIDADE, titulo: 'Discord do Racing Ignition', descricao: 'Combine corridas e ache grid', icone: <IconeDiscord tamanho={20} /> },
      ],
    },
    {
      titulo: 'Você',
      itens: [
        {
          para: `/piloto/${piloto.id}`, titulo: 'Meu perfil', icone: <Icone.Perfil />,
          descricao: verPi ? 'PI, histórico, selos dos turnos' : 'Foto, nome no GT7 e frase',
        },
        {
          para: '/avisos', titulo: 'Avisos', icone: <Icone.Sino />, contador: naoLidas,
          descricao: naoLidas ? `${naoLidas} não lido${naoLidas > 1 ? 's' : ''}` : 'Tudo em dia',
        },
        ...(podePagar ? [{
          para: '/planos', titulo: 'Planos', descricao: 'Piloto, Plus, Elite e Líder do Paddock', icone: <Icone.Estrela />,
          lado: NOME_PLANO[piloto.plano], etiqueta: parametros.moduloPagamento < 1 ? 'admin' as const : undefined,
        }] : []),
        ...(verPi ? [{
          acao: () => { guia.executar(baixarGuia); }, titulo: 'Como funciona o PI', icone: <Icone.Documento />,
          descricao: guia.enviando ? 'Baixando…' : 'Guia em PDF',
        }] : []),
        { para: '/perfil/configuracoes', titulo: 'Configurações', descricao: 'Notificações, senha e sair', icone: <Icone.Engrenagem /> },
        { para: '/ajuda', titulo: 'Ajuda', descricao: 'Dúvidas frequentes e como usar o app', icone: <Icone.Ajuda /> },
      ],
    },
    {
      titulo: 'Administração',
      itens: [
        ...(verComissario ? [{
          para: '/comissario', titulo: 'Painel do comissário', descricao: 'Resultados pendentes e contestações', icone: <Icone.Supervisor />,
          contador: numeros.dados?.comissario,
        }] : []),
        ...(admin ? [
          { para: '/usuarios', titulo: 'Usuários', descricao: 'Contas, papéis e planos', icone: <Icone.Usuarios /> },
          { para: '/admin/assinaturas', titulo: 'Assinaturas', descricao: 'Quem pagou um plano e até quando vale', icone: <Icone.Carta /> },
          { para: '/admin/paddocks', titulo: 'Paddocks', descricao: 'Todos os paddocks, suspender e restaurar', icone: <Icone.Paddock /> },
          { para: '/admin/eventos', titulo: 'Eventos', descricao: 'Corridas com pontos em dobro e insígnia do vencedor', icone: <Icone.Estrela /> },
        ] : []),
      ],
    },
  ];

  const inicioTurno = turno ? new Date(turno.inicio).getTime() : 0;
  const progresso = turno ? Math.min(100, Math.max(0, ((Date.now() - inicioTurno) / (new Date(turno.fim).getTime() - inicioTurno)) * 100)) : 0;

  return (
    <div className="in">
      <PuxarParaAtualizar aoAtualizar={() => Promise.all([corridas.recarregar(true), numeros.recarregar(true), paddock.recarregar(true)])} />
      <GuiaIphone />

      {/* 1. Cabeçalho: foto, PI e divisão, posição no ranking e o turno */}
      <header className="in-ola">
        <Link to={`/piloto/${piloto.id}`} className="foto-inicio" aria-label="Meu perfil">
          <Avatar caminho={piloto.avatar_caminho} nome={piloto.psn_id} tamanho={58} />
        </Link>
        <div className="in-ola-texto">
          <p>Olá, <b>{piloto.psn_id}</b></p>
          {verPi ? (
            <div className="in-pi">
              {emAvaliacao(piloto)
                ? <b>{textoAvaliacao(piloto.corridas_competitivas, parametros.avaliacaoCorridas)}</b>
                : <><b>{formatarPI(piloto.pi)}</b><span>PI</span></>}
              <ChipDivisao piloto={piloto} limite={parametros.corridasAteEstabelecido} />
            </div>
          ) : piloto.frase && <p className="frase">“{piloto.frase}”</p>}
        </div>
        {verPi && posicao && (
          <Link to="/ranking" className="in-posicao" aria-label={`Você é o ${posicao}º no ranking. Abrir o Ranking`}>
            <b>{posicao}º</b>
            <small>no ranking</small>
          </Link>
        )}
        {porTurno && turno && (
          <div className="in-turno">
            <span>{textoTurno(turno)}{percentual != null && ` · Top ${percentual}%`}</span>
            <span className="in-trilho" role="progressbar" aria-label="Andamento do turno" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(progresso)}>
              <i style={{ width: `${progresso}%` }} />
            </span>
          </div>
        )}
      </header>

      {/* 2. Cartão "agora": o mesmo de Minhas corridas, no máximo um; sempre acima dos banners */}
      {agora?.agoraCriado ? (
        <CartaoAgoraHost l={agora.agoraCriado} semPrazo={agora.semPrazo(agora.agoraCriado)} moduloPi={parametros.moduloPi}
          prazoHoras={parametros.prazoResultadoHoras} encerraHoras={parametros.encerramentoAutoHoras} />
      ) : agora?.agoraParticipei ? (
        <CartaoAgoraCorrida p={agora.agoraParticipei} confirmacaoMin={parametros.confirmacaoMinAntes} />
      ) : null}

      {/* Banners num carrossel só (seção 39.2); a ordem é a prioridade: ao vivo/hoje, depois com prazo.
          Todo banner novo entra aqui com data de fim. */}
      <CarrosselInicio>
        {/* Copa GOJIRA: nos dias de etapa, com a live na Twitch (sem ✕) */}
        <CartaoCopaGojira />
        {/* Exposição das pinturas com votação aberta (seção 79), com ✕ */}
        <CartaoExposicaoPinturas fechavel />
      </CarrosselInicio>

      {/* 3. Organizar uma corrida */}
      <section className="in-grupo" aria-labelledby="in-organizar">
        <h2 id="in-organizar">Organizar uma corrida</h2>
        <div className="in-rapidas">
          {rapidas.map((r) => (
            <Link key={r.titulo} to={r.para} className={`in-rapida${r.principal ? ' principal' : ''}`}>
              {r.etiqueta && <span className={`in-etq ${r.etiqueta}`}>{TEXTO_ETIQUETA[r.etiqueta]}</span>}
              <span className="in-rapida-icone">{r.icone}</span>
              <span><b>{r.titulo}</b><small>{r.linha}</small></span>
            </Link>
          ))}
        </div>
      </section>

      {/* 4 a 7. Correr, Paddock, Você e Administração (grupo vazio não aparece) */}
      <div className="in-grupos">
        {grupos.filter((g) => g.itens.length > 0).map((g) => (
          <section key={g.titulo} className="in-grupo" aria-label={g.titulo}>
            <h2>{g.titulo}</h2>
            <div className="in-lista">
              {g.itens.map((i) => {
                const corpo = (
                  <>
                    <span className="in-icone">{i.icone}</span>
                    <span className="in-texto"><b>{i.titulo}</b><small>{i.descricao}</small></span>
                    <span className="in-lado">
                      {i.etiqueta && <span className={`in-etq ${i.etiqueta}`}>{TEXTO_ETIQUETA[i.etiqueta]}</span>}
                      {!i.etiqueta && i.lado}
                      {!!i.contador && <span className="in-conta" aria-label={`${i.contador} pendente${i.contador > 1 ? 's' : ''}`}>{contar(i.contador)}</span>}
                    </span>
                    <span className="in-seta" aria-hidden>›</span>
                  </>
                );
                return i.para
                  ? <Link key={i.titulo} to={i.para} className="in-item">{corpo}</Link>
                  : i.href
                  ? <a key={i.titulo} href={i.href} target="_blank" rel="noopener noreferrer" className="in-item">{corpo}</a>
                  : <button key={i.titulo} type="button" className="in-item" disabled={guia.enviando} onClick={i.acao}>{corpo}</button>;
              })}
            </div>
            {g.titulo === 'Você' && guia.erro && <Erro>{guia.erro}</Erro>}
          </section>
        ))}
      </div>

      {/* 8. Sair da conta, logo antes do rodapé */}
      <button type="button" className="botao perigo in-sair" onClick={async () => { await sair(); navegar('/entrar', { replace: true }); }}>
        Sair da conta
      </button>
    </div>
  );
}
