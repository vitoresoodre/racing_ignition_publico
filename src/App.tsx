import { useEffect, type ReactNode } from 'react';
import { BrowserRouter, Link, Navigate, Route, Routes, useLocation, useParams } from 'react-router-dom';
import { ProvedorSessao, useSessao, useVerComissario, useVerPi } from './lib/sessao';
import { Layout } from './componentes/Layout';
import { Carregando, Vazio } from './componentes/comuns';
import { CompletarCadastro } from './componentes/CompletarCadastro';
import { ContaEmExclusao } from './componentes/ContaEmExclusao';
import { PesquisaEquipamento, usePrecisaPesquisaEquipamento } from './componentes/PesquisaEquipamento';
import { AceitarTermos } from './componentes/AceitarTermos';
import { BoasVindasPlus, precisaBoasVindasPlus } from './componentes/BoasVindasPlus';
import { NovidadeF1, usePrecisaNovidadeF1 } from './componentes/NovidadeF1';
import { NovidadeF1Competitiva, usePrecisaNovidadeF1Competitiva } from './componentes/NovidadeF1Competitiva';
import { NovidadeViceCity, usePrecisaNovidadeViceCity } from './componentes/NovidadeViceCity';
import { TutorialPuxar, usePrecisaTutorialPuxar } from './componentes/TutorialPuxar';
import { NovidadeTracados, usePrecisaNovidadeTracados } from './componentes/NovidadeTracados';
import { PaginaAvaliacao, TelaResultadoAvaliacao, usePrecisaTelaAvaliacao } from './componentes/ResultadoAvaliacao';
import { NovidadeApoio, usePrecisaNovidadeApoio } from './componentes/NovidadeApoio';
import { NovidadeCopaGojira, usePrecisaNovidadeCopaGojira } from './componentes/NovidadeCopaGojira';
import { NovidadePinturas, usePrecisaNovidadePinturas } from './componentes/NovidadePinturas';
import { NovidadeCopaGrid, usePrecisaNovidadeCopaGrid } from './componentes/NovidadeCopaGrid';
import { NovidadeFimTurno, NovidadeRetrospectiva, usePrecisaNovidadeFimTurno, usePrecisaNovidadeRetrospectiva } from './componentes/NovidadeTurno';
import { Entrar, NovaSenha } from './paginas/Entrar';
import { Lobbies } from './paginas/Lobbies';
import { Painel } from './paginas/Painel';
import { LobbyDetalhe } from './paginas/LobbyDetalhe';
import { CriarLobby, EditarLobby } from './paginas/CriarLobby';
import { Resultado } from './paginas/Resultado';
import { Ranking } from './paginas/Ranking';
import { Perfil } from './paginas/Perfil';
import { PerfilEditar } from './paginas/PerfilEditar';
import { Configuracoes } from './paginas/Configuracoes';
import { MinhasCorridas } from './paginas/MinhasCorridas';
import { Supervisor } from './paginas/Supervisor';
import { Usuarios } from './paginas/Usuarios';
import { Termos, Privacidade } from './paginas/Legal';
import { Avisos } from './paginas/Avisos';
import { Ajuda } from './paginas/Ajuda';
import { Paddocks } from './paginas/Paddocks';
import { PaddockPagina } from './paginas/PaddockPagina';
import { PaddockForm } from './paginas/PaddockForm';
import { PaddockPersonalizar } from './paginas/PaddockPersonalizar';
import { ConviteLink } from './paginas/ConviteLink';
import { AdminPaddocks } from './paginas/AdminPaddocks';
import { AdminAssinaturas } from './paginas/AdminAssinaturas';
import { Planos } from './paginas/Planos';
import { CampeonatoCriar } from './paginas/CampeonatoCriar';
import { CampeonatoPagina } from './paginas/CampeonatoPagina';
import { AdminEventos, EventoPagina } from './paginas/Eventos';
import { AdminSelos } from './paginas/AdminSelos';
import { AdminLoja } from './paginas/AdminLoja';
import { Loja } from './paginas/Loja';
import { Lideres } from './paginas/Lideres';
import { Trofeus } from './paginas/Trofeus';
import { Retrospectiva } from './paginas/Retrospectiva';
import { Rivais } from './paginas/Rivais';
import { ExposicaoPinturas } from './paginas/ExposicaoPinturas';
import { Comparar } from './paginas/Comparar';
import { CHAVE_CONVITE_PENDENTE } from './lib/paddock';
import { Apresentacao } from './paginas/Apresentacao';
import { useApresentacaoPublica } from './lib/apresentacaoPublica';


/** Páginas que exigem login (todas, menos entrar, nova senha, termos e privacidade). */
function ComLogin({ children }: { children: ReactNode }) {
  const { sessao, piloto, carregando, recuperandoSenha, parametrosProntos, precisaAceitarTermos } = useSessao();
  const pesquisa = usePrecisaPesquisaEquipamento();
  const novidadeF1 = usePrecisaNovidadeF1();
  const novidadeF1Competitiva = usePrecisaNovidadeF1Competitiva();
  const novidadeApoio = usePrecisaNovidadeApoio();
  const novidadeTracados = usePrecisaNovidadeTracados();
  const novidadeFimTurno = usePrecisaNovidadeFimTurno();
  const novidadeRetrospectiva = usePrecisaNovidadeRetrospectiva();
  const novidadeCopaGojira = usePrecisaNovidadeCopaGojira();
  const novidadeCopaGrid = usePrecisaNovidadeCopaGrid();
  const novidadePinturas = usePrecisaNovidadePinturas();
  const novidadeViceCity = usePrecisaNovidadeViceCity();
  const tutorialPuxar = usePrecisaTutorialPuxar();
  const telaAvaliacao = usePrecisaTelaAvaliacao();
  const { pathname } = useLocation();
  if (recuperandoSenha) return <Navigate to="/nova-senha" replace />;
  if (carregando) return <Carregando />;
  if (!sessao) {
    if (pathname.startsWith('/convite/')) {
      try { sessionStorage.setItem(CHAVE_CONVITE_PENDENTE, pathname); } catch { /* sem armazenamento: abre o link de novo */ }
    }
    return <Navigate to="/entrar" replace />;
  }
  if (!piloto || !parametrosProntos) return <Carregando />;
  if (precisaAceitarTermos) return <AceitarTermos />;
  // Conta do Xbox (seção 62.8) não tem nome no GT7.
  if (!piloto.nome_gt7 && piloto.plataforma !== 'xbox') return <CompletarCadastro />;
  // Excluir minha conta (seção 28.1): até o prazo, só dá para reativar ou sair.
  if (piloto.exclusao_pedida_em) return <ContaEmExclusao />;
  // Teste grátis do Plus (seção 29.7): a tela de boas-vindas por cima, no primeiro acesso.
  if (precisaBoasVindasPlus(piloto)) return <>{children}<BoasVindasPlus /></>;
  // Pesquisa controle ou volante (seção 58): por cima, para quem ainda não respondeu; depois, a novidade da F1 (seção 62.9)
  // e a da competitiva de F1 (62.11; quem fecha a da F1 já fica com as duas vistas); depois, a do plano pelo apoio (29.9a);
  // depois, a dos traçados (seções 6.2 e 66). O resultado da avaliação do novato (68.4) vem antes de todas as novidades;
  // o fim do Turno 1 e a retrospectiva, logo depois (05/11).
  return <>{children}{pesquisa ? <PesquisaEquipamento /> : telaAvaliacao ? <TelaResultadoAvaliacao /> : tutorialPuxar ? <TutorialPuxar /> : novidadePinturas ? <NovidadePinturas /> : novidadeCopaGrid ? <NovidadeCopaGrid /> : novidadeCopaGojira ? <NovidadeCopaGojira /> : novidadeViceCity ? <NovidadeViceCity /> : novidadeFimTurno ? <NovidadeFimTurno />
    : novidadeRetrospectiva ? <NovidadeRetrospectiva /> : novidadeF1 ? <NovidadeF1 /> : novidadeF1Competitiva ? <NovidadeF1Competitiva />
    : novidadeApoio ? <NovidadeApoio /> : novidadeTracados && <NovidadeTracados />}</>;
}

/** Ranking e resultado: com o módulo PI desligado, só o administrador entra. */
function SoComPi({ children, senao }: { children: ReactNode; senao: string }) {
  return useVerPi() ? <>{children}</> : <Navigate to={senao} replace />;
}

/** Paddock: só quem o enxerga (conforme a liberação `modulo_paddock`). */
function SoPaddock({ children }: { children: ReactNode }) {
  return useSessao().verPaddock ? <>{children}</> : <Navigate to="/" replace />;
}

/** Endereço antigo "Editar paddock": a edição agora fica em Personalizar. */
function ParaPersonalizar() {
  const { id = '' } = useParams();
  return <Navigate to={`/paddock/${id}/personalizar`} replace />;
}

function SoComissario({ children }: { children: ReactNode }) {
  return useVerComissario() ? <>{children}</> : <Navigate to="/" replace />;
}

/**
 * "/": quem está logado vai para o Início; quem não está vê a apresentação (seção 64) com
 * `modulo_apresentacao` = 1, ou é levado para entrar, como antes.
 */
function Raiz() {
  const { sessao, carregando, recuperandoSenha } = useSessao();
  const apresentacao = useApresentacaoPublica(!sessao);
  if (!sessao && !carregando && !recuperandoSenha) {
    if (!apresentacao) return <Carregando />;
    if (apresentacao.ligada) return <Apresentacao />;
  }
  return <ComLogin><Painel /></ComLogin>;
}

/** Resultado de um lobby: sem o módulo PI, volta para o lobby. */
function RotaResultado() {
  const { id = '' } = useParams();
  return <SoComPi senao={`/lobby/${id}`}><Resultado /></SoComPi>;
}

/** Atalho para o próprio perfil (espera os dados do piloto carregarem). */
function MeuPerfil() {
  const { piloto } = useSessao();
  return piloto ? <Navigate to={`/piloto/${piloto.id}`} replace /> : <Carregando />;
}

function IrParaRegras() {
  useEffect(() => { window.location.replace(`/regras/${window.location.hash}`); }, []);
  return null;
}

export function App() {
  return (
    <ProvedorSessao>
      <BrowserRouter>
        <Routes>
          <Route element={<Layout />}>
            <Route path="/entrar" element={<Entrar />} />
            <Route path="/nova-senha" element={<NovaSenha />} />
            {/* /apoie saiu do ar em 20/10 (v1.86.3); o código fica em src/paginas/Apoie.tsx para voltar com uma linha. */}
            <Route path="/termos" element={<Termos />} />
            {/* Página estática em public/regras/ (seção 26.15): se o app pegar a rota, recarrega fora dele. */}
            <Route path="/regras" element={<IrParaRegras />} />
            <Route path="/privacidade" element={<Privacidade />} />
            <Route path="/ranking" element={<ComLogin><SoComPi senao="/"><Ranking /></SoComPi></ComLogin>} />
            <Route path="/piloto/:id" element={<ComLogin><Perfil /></ComLogin>} />
            <Route path="/piloto/:id/editar" element={<ComLogin><PerfilEditar /></ComLogin>} />
            <Route path="/perfil/configuracoes" element={<ComLogin><Configuracoes /></ComLogin>} />
            <Route path="/planos" element={<ComLogin><Planos /></ComLogin>} />
            <Route path="/" element={<Raiz />} />
            <Route path="/lobbies" element={<ComLogin><Lobbies /></ComLogin>} />
            <Route path="/lobbies/novo" element={<ComLogin><CriarLobby /></ComLogin>} />
            <Route path="/lobby/:id" element={<ComLogin><LobbyDetalhe /></ComLogin>} />
            <Route path="/lobby/:id/editar" element={<ComLogin><EditarLobby /></ComLogin>} />
            <Route path="/lobby/:id/resultado" element={<ComLogin><RotaResultado /></ComLogin>} />
            <Route path="/perfil" element={<ComLogin><MeuPerfil /></ComLogin>} />
            <Route path="/minhas" element={<ComLogin><MinhasCorridas /></ComLogin>} />
            <Route path="/avisos" element={<ComLogin><Avisos /></ComLogin>} />
            <Route path="/ajuda" element={<ComLogin><Ajuda /></ComLogin>} />
            <Route path="/comissario" element={<ComLogin><SoComissario><Supervisor /></SoComissario></ComLogin>} />
            <Route path="/usuarios" element={<ComLogin><Usuarios /></ComLogin>} />
            <Route path="/paddocks" element={<ComLogin><SoPaddock><Paddocks /></SoPaddock></ComLogin>} />
            <Route path="/paddocks/novo" element={<ComLogin><SoPaddock><PaddockForm /></SoPaddock></ComLogin>} />
            <Route path="/paddock/:id" element={<ComLogin><SoPaddock><PaddockPagina /></SoPaddock></ComLogin>} />
            <Route path="/paddock/:id/personalizar" element={<ComLogin><SoPaddock><PaddockPersonalizar /></SoPaddock></ComLogin>} />
            <Route path="/paddock/:id/editar" element={<ComLogin><SoPaddock><ParaPersonalizar /></SoPaddock></ComLogin>} />
            <Route path="/paddock/:id/campeonato/novo" element={<ComLogin><SoPaddock><CampeonatoCriar /></SoPaddock></ComLogin>} />
            <Route path="/campeonato/:id" element={<ComLogin><SoPaddock><CampeonatoPagina /></SoPaddock></ComLogin>} />
            <Route path="/convite/:token" element={<ComLogin><ConviteLink /></ComLogin>} />
            <Route path="/admin/paddocks" element={<ComLogin><AdminPaddocks /></ComLogin>} />
            <Route path="/admin/assinaturas" element={<ComLogin><AdminAssinaturas /></ComLogin>} />
            <Route path="/admin/eventos" element={<ComLogin><AdminEventos /></ComLogin>} />
            <Route path="/comparar/:id" element={<ComLogin><Comparar /></ComLogin>} />
            <Route path="/lideres" element={<ComLogin><Lideres /></ComLogin>} />
            <Route path="/trofeus" element={<ComLogin><Trofeus /></ComLogin>} />
            <Route path="/retrospectiva" element={<ComLogin><Retrospectiva /></ComLogin>} />
            <Route path="/rivais" element={<ComLogin><Rivais /></ComLogin>} />
            <Route path="/pinturas/:id" element={<ComLogin><ExposicaoPinturas /></ComLogin>} />
            <Route path="/avaliacao" element={<ComLogin><PaginaAvaliacao /></ComLogin>} />
            <Route path="/avaliacao/:id" element={<ComLogin><PaginaAvaliacao /></ComLogin>} />
            <Route path="/admin/selos" element={<ComLogin><AdminSelos /></ComLogin>} />
            <Route path="/admin/loja" element={<ComLogin><AdminLoja /></ComLogin>} />
            <Route path="/loja" element={<ComLogin><Loja /></ComLogin>} />
            <Route path="/admin/previa-termos" element={<ComLogin><AceitarTermos previa /></ComLogin>} />
            <Route path="/admin/previa-teste-plus" element={<ComLogin><BoasVindasPlus previa /></ComLogin>} />
            <Route path="/admin/previa-pesquisa" element={<ComLogin><PesquisaEquipamento previa /></ComLogin>} />
            <Route path="/admin/previa-apresentacao" element={<ComLogin><Apresentacao previa /></ComLogin>} />
            <Route path="/admin/previa-novidade-f1" element={<ComLogin><NovidadeF1 previa /></ComLogin>} />
            <Route path="/admin/previa-novidade-f1-competitiva" element={<ComLogin><NovidadeF1Competitiva previa /></ComLogin>} />
            <Route path="/admin/previa-novidade-tracados" element={<ComLogin><NovidadeTracados previa /></ComLogin>} />
            <Route path="/admin/previa-fim-turno" element={<ComLogin><NovidadeFimTurno previa /></ComLogin>} />
            <Route path="/admin/previa-novidade-retrospectiva" element={<ComLogin><NovidadeRetrospectiva previa /></ComLogin>} />
            <Route path="/admin/previa-pinturas" element={<ComLogin><NovidadePinturas previa /></ComLogin>} />
            <Route path="/admin/previa-copa-gojira" element={<ComLogin><NovidadeCopaGojira previa /></ComLogin>} />
            <Route path="/admin/previa-copa-grid" element={<ComLogin><NovidadeCopaGrid previa /></ComLogin>} />
            <Route path="/admin/previa-vice-city" element={<ComLogin><NovidadeViceCity previa /></ComLogin>} />
            <Route path="/admin/previa-puxar" element={<ComLogin><TutorialPuxar previa /></ComLogin>} />
            <Route path="/admin/previa-novidade-apoio" element={<ComLogin><NovidadeApoio previa /></ComLogin>} />
            <Route path="/evento/:id" element={<ComLogin><EventoPagina /></ComLogin>} />
            <Route path="/supervisor" element={<Navigate to="/comissario" replace />} />
            <Route path="*" element={<ComLogin><Vazio acao={<Link to="/" className="botao">Ir para o início</Link>}>Página não encontrada.</Vazio></ComLogin>} />
          </Route>
        </Routes>
      </BrowserRouter>
    </ProvedorSessao>
  );
}
