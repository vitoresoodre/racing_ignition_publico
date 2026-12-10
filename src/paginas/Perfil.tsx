import { emAvaliacao, textoAvaliacao } from '../lib/avaliacao';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { Link, useLocation, useParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { usePodeIncidente, useSessao, useVerCarta, useVerPi, useVerRivais, useVerSelos } from '../lib/sessao';
import { NOME_FAIXA, textoDaFicha, type FichaConduta } from '../lib/conduta';
import { SuspensaoPerfil } from '../componentes/SuspensaoPerfil';
import { indicadoresDe, resumoDosNiveis, selosEmDestaque } from '../lib/selos';
import { carregarIndicadores } from '../lib/indicadores';
import { contarTitulos, GradeInsignias, ListaTitulos } from '../componentes/IndicadoresPerfil';
import { ehPlanoLider, materialPermitido, NOME_PLANO, PLANOS, planoVigente, type Plano } from '../lib/planos';
import { useAcao, useDados } from '../lib/usarDados';
import { classeDelta, formatarDelta, formatarDia, formatarPI } from '../lib/formato';
import type { CorridaDoPerfil, EventoPiDoPerfil, PapelPaddock, Piloto, SeloTurno } from '../lib/tipos';
import { Carregando, ChipDivisao, Erro, SoDivisao, useMostrarProvisorio, Vazio } from '../componentes/comuns';
import { NOME_PAPEL_PADDOCK, urlEscudo } from '../lib/paddock';
import { urlAvatar } from '../lib/avatar';
import { selosDeEvento } from '../lib/eventos';
import { Escudo } from '../componentes/Escudo';
import { CapaPiloto } from '../componentes/CapaPiloto';
import { CartaPiloto } from '../componentes/CartaPiloto';
import { SalaTrofeusPerfil } from '../componentes/SalaTrofeusPerfil';
import { ArquetipoChip } from '../componentes/ArquetipoPerfil';
import { CompartilharCarta, SetaCompartilhar } from '../componentes/CompartilharCarta';
import { NOME_EQUIPAMENTO } from '../componentes/PesquisaEquipamento';
import type { DadosImagemCarta } from '../lib/imagemCarta';
import type { CartaDoPiloto } from '../lib/carta';
import { cartaComVisual } from '../lib/loja';
import { COLUNAS_PILOTO } from '../lib/colunasPiloto';

interface PaddockDoPiloto { id: string; nome: string; sigla: string; escudo_caminho: string | null; papel: PapelPaddock }
/** Lobby disputado (já começou, com o piloto no grid): base das "Últimas corridas" sem resultado de PI. */
interface LobbyDisputado { id: string; nome: string; pista: string; horario_largada: string; tipo: string }

async function carregar(id: string, verPaddock: boolean, verSelos: boolean, verCarta: boolean) {
  const agora = new Date().toISOString();
  const [piloto, ranking, corridas, paddocks, disputados, criados, ultimos, turnos, eventos, indicadores, carta] = await Promise.all([
    supabase.from('piloto').select(COLUNAS_PILOTO).eq('id', id).maybeSingle(),
    supabase.from('ranking').select('posicao').eq('id', id).maybeSingle(),
    supabase.rpc('perfil_corridas', { p_piloto: id }),
    verPaddock ? supabase.rpc('paddocks_do_piloto', { p_piloto: id }) : Promise.resolve({ data: [], error: null }),
    // Participação (vale com o módulo PI desligado): lobbies que já começaram com o piloto no grid, sem os cancelados.
    supabase.from('inscricao').select('lobby_id, lobby!inner(estado, horario_largada)', { count: 'exact', head: true })
      .eq('piloto_id', id).eq('situacao', 'grid').neq('lobby.estado', 'cancelado').lte('lobby.horario_largada', agora),
    supabase.from('lobby').select('id', { count: 'exact', head: true }).eq('host_id', id).neq('estado', 'cancelado'),
    supabase.from('lobby').select('id, nome, pista, horario_largada, tipo, inscricao!inner(piloto_id)')
      .eq('inscricao.piloto_id', id).eq('inscricao.situacao', 'grid').neq('estado', 'cancelado').lte('horario_largada', agora)
      .order('horario_largada', { ascending: false }).limit(10),
    // Seção 30: selos dos turnos fechados e ajustes de PI fora de corrida (reinício do turno).
    supabase.from('turno_classificacao').select('*').eq('piloto_id', id).order('turno_numero', { ascending: false }),
    supabase.from('historico_pi').select('pi_antes, pi_depois, delta_total, evento:pi_evento!inner(tipo, turno_numero, apos_ordem, criado_em)')
      .eq('piloto_id', id).not('evento_id', 'is', null),
    // Seção 40: os números por trás dos selos (null enquanto o módulo não abre para o usuário).
    verSelos ? carregarIndicadores(id) : Promise.resolve(null),
    // Seção 48: a Carta do Piloto (null enquanto o módulo não abre para o usuário; se falhar, o perfil de antes).
    verCarta ? cartaComVisual(id) : Promise.resolve({ data: null, error: null }),
  ]);
  return {
    piloto: dados(piloto) as Piloto | null,
    posicao: (ranking.data as { posicao: number } | null)?.posicao ?? null,
    corridas: (dados(corridas) ?? []) as CorridaDoPerfil[],
    paddocks: (dados(paddocks) ?? []) as PaddockDoPiloto[],
    // Contagens e listas que falharem ficam de fora da tela, sem derrubar o perfil.
    lobbiesDisputados: disputados.error ? null : disputados.count ?? 0,
    lobbiesCriados: criados.error ? null : criados.count ?? 0,
    ultimosLobbies: (ultimos.error ? [] : ultimos.data ?? []) as LobbyDisputado[],
    turnos: (turnos.error ? [] : turnos.data ?? []) as SeloTurno[],
    eventos: (eventos.error ? [] : eventos.data ?? []) as unknown as EventoPiDoPerfil[],
    // Selos de vencedor de evento (seção 42): definitivos.
    selosEvento: await selosDeEvento(id),
    indicadores,
    carta: (carta.error ? null : carta.data) as CartaDoPiloto | null,
  };
}

/** Corridas com PI e ajustes fora de corrida, na ordem da fila do PI (o ajuste vem depois da corrida `apos_ordem`). */
type ItemPi = { tipo: 'corrida'; c: CorridaDoPerfil; chave: number } | { tipo: 'evento'; e: EventoPiDoPerfil; chave: number };

function linhaDoTempo(corridas: CorridaDoPerfil[], eventos: EventoPiDoPerfil[]): ItemPi[] {
  return [
    ...corridas.filter((c) => c.pi_depois !== null).map((c): ItemPi => ({ tipo: 'corrida', c, chave: c.ordem })),
    ...eventos.map((e): ItemPi => ({ tipo: 'evento', e, chave: e.evento.apos_ordem + 0.5 })),
  ].sort((a, b) => a.chave - b.chave);
}

const piDepois = (i: ItemPi) => (i.tipo === 'corrida' ? i.c.pi_depois! : Number(i.e.pi_depois));
const piAntes = (i: ItemPi) => (i.tipo === 'corrida' ? i.c.pi_depois! - (i.c.delta_total ?? 0) : Number(i.e.pi_antes));

function tituloEvento(e: EventoPiDoPerfil): string {
  if (e.evento.tipo === 'conduta') return 'Penalidade de conduta';
  if (e.evento.tipo === 'sem_codigo') return 'Lobby sem código da sala';
  if (e.evento.tipo === 'compressao') return 'Ajuste do PI';
  return e.evento.tipo === 'reinicio' ? `Reinício do turno ${e.evento.turno_numero}` : 'Novo PI inicial';
}

function explicacaoEvento(e: EventoPiDoPerfil): string {
  if (e.evento.tipo === 'conduta') return 'Pontos tirados pelo comissário num incidente de corrida';
  if (e.evento.tipo === 'sem_codigo') return 'Punição ao host: o lobby chegou ao início sem o código da sala e foi cancelado';
  if (e.evento.tipo === 'compressao') return 'Todos se aproximam do meio para diminuir a distância; a ordem se mantém';
  return e.evento.tipo === 'reinicio'
    ? 'Todos se aproximam do meio; a ordem se mantém'
    : `O PI inicial passou a ${formatarPI(Number(e.pi_depois))} para quem ainda não tinha corrido`;
}

/** Evolução do PI corrida a corrida; o reinício do turno aparece como uma linha tracejada. `mini`: no cartão do PI, sem a linha de base. */
function Grafico({ itens, mini }: { itens: ItemPi[]; mini?: boolean }) {
  if (itens.length === 0) return null;
  const inicial = piAntes(itens[0]);
  const pontos = [inicial, ...itens.map(piDepois)];
  if (pontos.length < 3) return null; // a partir de 2 pontos
  const min = Math.min(...pontos, inicial) - 10;
  const max = Math.max(...pontos, inicial) + 10;
  const x = (i: number) => (i / (pontos.length - 1)) * 100;
  const y = (v: number) => 100 - ((v - min) / (max - min)) * 100;
  const linha = pontos.map((v, i) => `${x(i)},${y(v)}`).join(' ');
  return (
    <svg className={mini ? 'grafico mini' : 'grafico'} viewBox="0 0 100 100" preserveAspectRatio="none" role="img"
      aria-label={`PI de ${formatarPI(pontos[0])} para ${formatarPI(pontos[pontos.length - 1])} em ${pontos.length - 1} corridas`}>
      {!mini && <line className="base" x1="0" x2="100" y1={y(inicial)} y2={y(inicial)} />}
      <polygon className="area" points={`0,100 ${linha} 100,100`} />
      <polyline className="traco" points={linha} />
      {itens.map((item, i) => item.tipo === 'evento' && (
        <line key={i} className="reinicio" x1={x(i + 1)} x2={x(i + 1)} y1="0" y2="100">
          <title>{`${tituloEvento(item.e)}: ${formatarPI(piAntes(item))} → ${formatarPI(piDepois(item))}. ${explicacaoEvento(item.e)}.`}</title>
        </line>
      ))}
    </svg>
  );
}

type Aba = 'trofeus' | 'insignias' | 'titulos' | 'corridas' | 'numeros' | 'conduta';
/** Aba escolhida no perfil: lembrada enquanto o app estiver aberto (seção 49). */
let abaGuardada: Aba = 'trofeus';

/**
 * Perfil = vitrine do piloto (seção 49, por cima das seções 19 e 40.5; reorganizado em 04/11, 49.5):
 * a carta (ou a foto redonda) com os botões (Rivais no próprio perfil), a identidade numa linha com
 * os selos principais (o resto em "Sobre"), o cartão do PI e as abas Troféus, Insígnias, Corridas e
 * Conduta (esta só para o dono e os comissários). A aba Títulos saiu (redundante, 04/11).
 * Configuração fica em telas à parte (Editar perfil e Configurações).
 */
export function Perfil() {
  const { id = '' } = useParams();
  const { piloto: eu, parametros, verPaddock } = useSessao();
  const verSelos = useVerSelos();
  const verRivais = useVerRivais();
  const verCarta = useVerCarta();
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregar(id, verPaddock, verSelos, verCarta), [id, verPaddock, verSelos, verCarta]);
  // Ficha de conduta (seção 26.10): só com o incidente liberado; completa para o dono e os comissários.
  const verConduta = usePodeIncidente();
  const { dados: ficha, recarregar: recarregarFicha } = useDados(() => (verConduta ? rpc<FichaConduta | null>('ficha_conduta', { p_piloto: id }) : Promise.resolve(null)),
    [id, verConduta]);
  const papel = useAcao();
  const material = useAcao();
  const verPi = useVerPi();
  const mostrarProvisorio = useMostrarProvisorio();
  const [aba, setAbaLocal] = useState<Aba>(abaGuardada);
  const [todasCorridas, setTodasCorridas] = useState(false);
  const [compartilhando, setCompartilhando] = useState(false);
  const fecharCompartilhar = useCallback(() => setCompartilhando(false), []);
  // "Perfil atualizado." vem do Editar perfil.
  const aviso = (useLocation().state as { aviso?: string } | null)?.aviso;

  useEffect(() => { window.scrollTo(0, 0); setTodasCorridas(false); setCompartilhando(false); }, [id]);

  const setAba = (a: Aba) => { abaGuardada = a; setAbaLocal(a); };

  // Dados da imagem da carta (só o dono compartilha), a partir do que o perfil já carregou.
  const indicadores = d?.indicadores ?? null;
  const selos = useMemo(() => (indicadores ? indicadoresDe(indicadores.marcos, parametros.selos) : null), [indicadores, parametros.selos]);
  const dadosImagem = useMemo((): DadosImagemCarta | null => {
    if (!d?.piloto || !d.carta) return null;
    const recortada = d.carta.foto_sem_fundo ?? null;
    return {
      psnId: d.piloto.psn_id,
      carta: d.carta,
      insignias: selos ? selosEmDestaque(selos) : [],
      fotoUrl: urlAvatar(recortada ?? d.piloto.avatar_caminho),
      semFundo: !!recortada,
      escudoUrl: urlEscudo(d.carta.paddock?.escudo_caminho),
    };
  }, [d, selos]);

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d?.piloto) return <Vazio>Piloto não encontrado.</Vazio>;

  const { piloto, posicao, corridas, paddocks, lobbiesDisputados, lobbiesCriados, ultimosLobbies, turnos, eventos, selosEvento, carta } = d;
  const itensPi = linhaDoTempo(corridas, eventos);
  // Corridas: as corridas do perfil (inclusive amistosas) com os ajustes do PI entre elas.
  const historico: ItemPi[] = [
    ...corridas.map((c): ItemPi => ({ tipo: 'corrida', c, chave: c.ordem })),
    ...eventos.map((e): ItemPi => ({ tipo: 'evento', e, chave: e.evento.apos_ordem + 0.5 })),
  ].sort((a, b) => b.chave - a.chave);
  const correu = corridas.filter((c) => c.status !== 'DNS');
  const fin = correu.filter((c) => c.status === 'FIN');
  const competitivas = correu.filter((c) => c.tipo_final === 'competitiva').length;
  const dnf = correu.filter((c) => c.status === 'DNF').length;
  const dsq = correu.filter((c) => c.status === 'DSQ').length;
  const souEu = eu?.id === piloto.id;
  const souAdmin = eu?.papel === 'administrador';
  // Barra do provisório: só no Elo (com os pontos de 25 a 0 todos pontuam igual).
  const provisorio = mostrarProvisorio && (piloto.status_pi === 'provisorio' || (parametros.modoDivisao !== 1 && !piloto.divisao));
  const semCompetitivas = piloto.corridas_competitivas === 0 && correu.length === 0;
  const desde = new Date(piloto.criado_em).toLocaleDateString('pt-BR', { month: 'short', year: 'numeric' }).replace('.', '');
  // Com o PI visível e resultados publicados, as corridas mostram posição e PI; senão, os lobbies disputados.
  const comResultado = verPi && corridas.length > 0;
  const abas: Aba[] = ['trofeus', ...(selos ? ['insignias'] as Aba[] : ['numeros'] as Aba[]), 'corridas', ...(ficha?.completo ? ['conduta'] as Aba[] : [])];
  const abaAtual: Aba = abas.includes(aba) ? aba : abas[0];
  const editar = (souEu || souAdmin) && (
    <Link to={`/piloto/${piloto.id}/editar`} className="botao secundario pequeno">Editar{carta ? '' : ' perfil'}</Link>
  );
  const comparar = selos && !souEu && (
    <Link to={`/comparar/${piloto.id}`} className="botao secundario pf-comparar">⇅ Comparar comigo</Link>
  );
  const nTitulos = indicadores ? contarTitulos(indicadores.titulos, selosEvento) : 0;
  const disputadas = lobbiesDisputados ?? ultimosLobbies.length;
  const linhaPi = [
    posicao && <span key="p"><b>{posicao}º</b> no ranking</span>,
    piloto.divisao && piloto.divisao_percentual && <span key="t">Top {piloto.divisao_percentual}%</span>,
    dnf > 0 && <span key="dnf">{dnf} DNF</span>,
    dsq > 0 && <span key="dsq">{dsq} DSQ</span>,
    piloto.faltas > 0 && <span key="f">{piloto.faltas} falta{piloto.faltas === 1 ? '' : 's'}</span>,
  ].filter(Boolean);
  const corridasVisiveis = todasCorridas ? historico : historico.slice(0, 5);
  const textoAba: Record<Aba, [string, string]> = {
    insignias: ['Insígnias', selos ? resumoDosNiveis(selos) || 'nenhuma ainda' : ''],
    titulos: ['Títulos', `${nTitulos} conquistado${nTitulos === 1 ? '' : 's'}`],
    corridas: ['Corridas', comResultado
      ? `${competitivas} competitiva${competitivas === 1 ? '' : 's'}`
      : `${disputadas} disputada${disputadas === 1 ? '' : 's'}`],
    numeros: ['Números', `desde ${desde}`],
    trofeus: ['Troféus', 'a sala'],
    conduta: ['Conduta', ficha?.completo ? NOME_FAIXA[ficha.faixa] : ''],
  };
  // Selos principais na linha da identidade; o resto fica no "Sobre" (seção 49.5).
  const paddockPrincipal = paddocks.find((p) => p.papel === 'lider') ?? paddocks[0];
  const outrosPaddocks = paddocks.filter((p) => p !== paddockPrincipal);
  const planoSelo = (planoVigente(piloto) === 'plus' || planoVigente(piloto) === 'elite') && (parametros.moduloPlanos || souAdmin);
  const temSobre = !!(piloto.equipamento || piloto.plataforma === 'xbox' || piloto.ea_id || paddockPrincipal || piloto.papel !== 'piloto'
    || (piloto.lider_paddock && verPaddock) || planoSelo || (!carta && verPi) || (!selos && selosEvento.length));

  return (
    <>
      <PuxarParaAtualizar aoAtualizar={() => Promise.all([recarregar(true), recarregarFicha(true)])} />
      {aviso && <p className="aviso ok" role="status" style={{ marginBottom: '1rem' }}>{aviso}</p>}

      {/* 1. Topo: banner + carta (ou foto redonda) e os botões logo embaixo */}
      <CapaPiloto piloto={piloto} desde={carta ? undefined : selos ? desde : undefined}
        acao={carta ? undefined : editar}
        carta={carta && (
          <CartaPiloto psnId={piloto.psn_id} avatarCaminho={piloto.avatar_caminho} carta={carta} emAvaliacao={!!piloto.em_avaliacao}
            insignias={selos ? selosEmDestaque(selos) : []} comoTitulo />
        )}>
        {carta && (souEu || comparar || editar) && (
          <div className="pf-botoes">
            {/* Só o dono compartilha a própria carta */}
            {souEu && dadosImagem && (
              <button type="button" className="botao pf-compartilhar" onClick={() => setCompartilhando(true)}>
                <SetaCompartilhar />Compartilhar carta
              </button>
            )}
            {souEu && verRivais && <Link to="/rivais" className="botao secundario pf-rivais">⚔ Rivais</Link>}
            {comparar}
            {editar}
          </div>
        )}
      </CapaPiloto>
      {!carta && (comparar || (souEu && verRivais)) && (
        <div className="pf-botoes sem-carta">{souEu && verRivais && <Link to="/rivais" className="botao secundario pf-rivais">⚔ Rivais</Link>}{comparar}</div>
      )}

      {/* 2. Identidade: uma linha com os selos principais; o resto em "Sobre" (seção 49.5) */}
      <section className="pf-id" aria-label="Identidade">
        {carta && <span className="gt7">{[piloto.nome_gt7 && `GT7: ${piloto.nome_gt7}`, `desde ${desde}`].filter(Boolean).join(' · ')}</span>}
        {piloto.frase && <p className="frase">“{piloto.frase}”</p>}
        <div className="pf-chips">
          <ArquetipoChip pilotoId={piloto.id} />
          {paddockPrincipal && (
            <Link to={`/paddock/${paddockPrincipal.id}`} className="pf-chip" title={`${paddockPrincipal.nome} · ${NOME_PAPEL_PADDOCK[paddockPrincipal.papel]}`}>
              <Escudo caminho={paddockPrincipal.escudo_caminho} sigla={paddockPrincipal.sigla} tamanho={20} />
              <span>{paddockPrincipal.nome}</span>
            </Link>
          )}
          {ficha?.piloto_limpo && <span className="selo conduta-limpo" title="Nenhum incidente procedente nos últimos 60 dias">✓ Piloto limpo</span>}
        </div>
        {temSobre && (
          <details className="pf-sobre">
            <summary>Sobre</summary>
            <div className="pf-chips">
              {piloto.equipamento && <span className="pf-chip" title="No que corre (pesquisa)">{piloto.equipamento === 'volante' ? '🛞' : '🎮'} {NOME_EQUIPAMENTO[piloto.equipamento]}</span>}
              {/* Conta do Xbox (seção 62.8): o nome no app é a Gamertag */}
              {piloto.plataforma === 'xbox' && <span className="pf-chip" title="Conta do Xbox: o nome no app é a Gamertag">🟩 Xbox</span>}
              {/* EA ID (seção 62): o nome na F1 */}
              {piloto.ea_id && <span className="pf-chip" title="EA ID: o nome na F1 (crossplay)">🏁 EA {piloto.ea_id}</span>}
              {/* A carta já mostra a divisão; sem ela, o chip continua */}
              {!carta && verPi && <ChipDivisao piloto={piloto} limite={parametros.corridasAteEstabelecido} />}
              {paddockPrincipal && <span className="pf-chip">{paddockPrincipal.nome} <span className="muito-fraco">· {NOME_PAPEL_PADDOCK[paddockPrincipal.papel]}</span></span>}
              {outrosPaddocks.map((p) => (
                <Link key={p.id} to={`/paddock/${p.id}`} className="pf-chip" title={`${p.nome} · ${NOME_PAPEL_PADDOCK[p.papel]}`}>
                  <Escudo caminho={p.escudo_caminho} sigla={p.sigla} tamanho={20} />
                  <span>{p.nome}</span>
                  <span className="muito-fraco">· {NOME_PAPEL_PADDOCK[p.papel]}</span>
                </Link>
              ))}
              {piloto.papel !== 'piloto' && <span className="selo">{piloto.papel === 'administrador' ? 'Administrador' : 'Comissário'}</span>}
              {piloto.lider_paddock && verPaddock && <span className="selo">Líder do paddock</span>}
              {/* Selo do plano: só depois que a cobrança começar; até lá, só o administrador vê. */}
              {planoSelo && <span className="selo">{NOME_PLANO[planoVigente(piloto)]}</span>}
              {!selos && selosEvento.map((s) => (
                <Link key={s.evento_id} to={`/evento/${s.evento_id}`} className="selo evento" title={`Venceu o evento com ${formatarDelta(Number(s.pontos))}`}>
                  🏆 {s.evento?.nome ?? 'Evento'}
                </Link>
              ))}
            </div>
          </details>
        )}
      </section>

      {/* 3. Cartão do PI: com o módulo PI desligado, só o administrador vê (com aviso) */}
      {verPi && (
        <section className="pf-pi" aria-label="PI">
          {!parametros.moduloPi && <p className="aviso-admin">Visível só para você: módulo PI desligado</p>}
          <div className="pf-pi-topo">
            {emAvaliacao(piloto) ? (
              <div className="pf-pi-valor"><b>{textoAvaliacao(piloto.corridas_competitivas, parametros.avaliacaoCorridas)}</b></div>
            ) : (
              <>
                <div className="pf-pi-valor"><b>{formatarPI(piloto.pi)}</b><span>PI</span></div>
                <Grafico itens={itensPi} mini />
              </>
            )}
          </div>
          {emAvaliacao(piloto) && (
            <p className="pf-pi-linha">Nas primeiras competitivas o piloto fica fora do ranking; o PI e a divisão aparecem no fim da avaliação.</p>
          )}
          {!emAvaliacao(piloto) && piloto.avaliacao_concluida_em && (souEu || souAdmin) && (
            <p className="pf-pi-linha"><Link to={souEu ? '/avaliacao' : `/avaliacao/${piloto.id}`}>Ver o resultado da avaliação</Link></p>
          )}
          {linhaPi.length > 0 && <p className="pf-pi-linha">{linhaPi.flatMap((el, n) => (n > 0 ? [' · ', el] : [el]))}</p>}
          {semCompetitivas && <p className="pf-pi-linha">Ainda sem corridas competitivas.</p>}
          {provisorio && <BarraProvisorio corridas={piloto.corridas_competitivas} limite={parametros.corridasAteEstabelecido} porTurno={parametros.modoDivisao === 1} />}
          {turnos.length > 0 && <TurnosAnteriores turnos={turnos} />}
        </section>
      )}

      {/* 4. Abas estilo placar (as do Ranking), uma aberta por vez */}
      <div className="rk-abas pf-abas" role="tablist" aria-label="Perfil">
        {abas.map((a) => (
          <button key={a} type="button" role="tab" id={`aba-${a}`} aria-selected={abaAtual === a} aria-pressed={abaAtual === a}
            aria-controls="painel-perfil" onClick={() => setAba(a)}>
            <span className="aba">{textoAba[a][0]}<small>{textoAba[a][1]}</small></span>
          </button>
        ))}
      </div>

      <section className="pf-painel" id="painel-perfil" role="tabpanel" aria-labelledby={`aba-${abaAtual}`}>
        {abaAtual === 'trofeus' && <SalaTrofeusPerfil pilotoId={piloto.id} souEu={souEu} />}
        {abaAtual === 'conduta' && ficha?.completo && (
          <div className="pf-conduta">
            <span className={`selo conduta-${ficha.faixa}`}>{NOME_FAIXA[ficha.faixa]}</span>
            <p className="pequeno fraco">{textoDaFicha(ficha)} {souEu ? 'Só você e os comissários veem a sua faixa; os outros veem o selo "Piloto limpo".' : 'Só o piloto e os comissários veem a faixa.'}</p>
            <SuspensaoPerfil pilotoId={piloto.id} psnId={piloto.psn_id} suspensao={ficha.suspensao ?? null} souEu={souEu}
              papelDoPiloto={piloto.papel} onMudou={() => recarregarFicha(true)} />
          </div>
        )}
        {abaAtual === 'insignias' && selos && <GradeInsignias indicadores={selos} comProgresso={souEu || souAdmin} />}
        {abaAtual === 'titulos' && indicadores && <ListaTitulos titulos={indicadores.titulos} eventos={selosEvento} />}
        {abaAtual === 'numeros' && (
          <dl className="numeros">
            {lobbiesDisputados !== null && <div><dt>Disputados</dt><dd>{lobbiesDisputados}</dd></div>}
            {lobbiesCriados !== null && <div><dt>Criados</dt><dd>{lobbiesCriados}</dd></div>}
            <div><dt>Desde</dt><dd className="data">{desde}</dd></div>
            {verPi && !semCompetitivas && (
              <>
                <div><dt>Corridas</dt><dd>{correu.length}</dd></div>
                <div><dt>Vitórias</dt><dd>{fin.filter((c) => c.posicao === 1).length}</dd></div>
                <div><dt>Pódios</dt><dd>{fin.filter((c) => (c.posicao ?? 99) <= 3).length}</dd></div>
              </>
            )}
          </dl>
        )}
        {abaAtual === 'corridas' && (comResultado ? (
          <>
            <ol className="mc-resultados">
              {corridasVisiveis.map((item) => item.tipo === 'evento' ? (
                <li key={`e${item.chave}`}>
                  <div className="mc-res pf-reinicio">
                    <span className="mc-selo st" aria-hidden>↺</span>
                    <span className="mc-info">
                      <b>{tituloEvento(item.e)}</b>
                      <small>{explicacaoEvento(item.e)} · {formatarDia(item.e.evento.criado_em)}</small>
                    </span>
                    <span className="mc-dir">
                      <span className={`mc-delta ${classeDelta(Number(item.e.delta_total))}`}>{formatarDelta(Number(item.e.delta_total))}</span>
                    </span>
                  </div>
                </li>
              ) : <LinhaCorridaPerfil key={item.c.corrida_id} c={item.c} emAval={emAvaliacao(piloto)} />)}
            </ol>
            {historico.length > 5 && (souEu
              ? <Link to="/minhas" className="mc-mais pf-mais">Ver todas as corridas</Link>
              : !todasCorridas && <button type="button" className="mc-mais pf-mais" onClick={() => setTodasCorridas(true)}>Ver todas as corridas</button>)}
          </>
        ) : ultimosLobbies.length === 0 ? (
          <p className="fraco">Nenhuma corrida disputada ainda.</p>
        ) : (
          <ol className="mc-resultados">
            {ultimosLobbies.map((l) => (
              <li key={l.id}>
                <Link to={`/lobby/${l.id}`} className="mc-res">
                  <span className="mc-selo st" aria-hidden>🏁</span>
                  <span className="mc-info">
                    <b>{l.nome}</b>
                    <small>{[l.pista, formatarDia(l.horario_largada)].filter(Boolean).join(' · ')}</small>
                    {l.tipo === 'amistosa' && <span className="mc-tags"><span className="mc-tag">Amistosa</span></span>}
                  </span>
                  <span className="mc-dir" />
                </Link>
              </li>
            ))}
          </ol>
        ))}
      </section>

      {/* 5. Administrador: material da carta e permissões, recolhidos (seção 49.5) */}
      {souAdmin && (
        <details className="secao pf-admin">
          <summary>Administração <span className="aviso-admin">só você vê</span></summary>
      {/* 5a. Administrador: material da carta de qualquer piloto, inclusive o dele (seção 48.3a) */}
      {souAdmin && carta && (
        <section className="pilha">
          <h2>Carta</h2>
          <label className="campo" style={{ maxWidth: 280 }}>
            <span>Material da carta</span>
            <select value={piloto.carta_material ?? ''} disabled={material.enviando}
              onChange={async (e) => {
                const escolhido = (e.target.value || null) as Plano | null;
                if (await material.executar(() => rpc('definir_carta_material', { p_piloto: piloto.id, p_material: escolhido }))) recarregar(true);
              }}>
              <option value="">Do plano ({NOME_PLANO[planoVigente(piloto)]})</option>
              {PLANOS.map((p) => (
                <option key={p} value={p} disabled={!materialPermitido(p, planoVigente(piloto))}>
                  {NOME_PLANO[p]}{materialPermitido(p, planoVigente(piloto)) ? '' : ' (acima do plano)'}
                </option>
              ))}
            </select>
            <small>Muda só a aparência da carta, para todos que a veem; o plano não muda. Vai até o nível do plano do piloto.</small>
          </label>
          {material.erro && <Erro>{material.erro}</Erro>}
        </section>
      )}

      {/* 5. Administrador vendo outro piloto: permissões dele */}
      {souAdmin && !souEu && piloto.papel !== 'administrador' && (
        <section className="pilha">
          <h2>Permissões</h2>
          <div>
            <button type="button" className="botao secundario" disabled={papel.enviando}
              onClick={async () => {
                if (await papel.executar(() => rpc('definir_supervisor', { p_piloto: piloto.id, p_supervisor: piloto.papel !== 'supervisor' }))) recarregar(true);
              }}>
              {piloto.papel === 'supervisor' ? 'Remover de comissário' : 'Tornar comissário'}
            </button>
          </div>
          <label className="campo" style={{ maxWidth: 280 }}>
            <span>Plano</span>
            <select value={piloto.plano} disabled={papel.enviando}
              onChange={async (e) => {
                const plano = e.target.value as Plano;
                if (await papel.executar(() => rpc('definir_plano', { p_piloto: piloto.id, p_plano: plano }))) recarregar(true);
              }}>
              {PLANOS.map((p) => <option key={p} value={p}>{NOME_PLANO[p]}</option>)}
            </select>
            {ehPlanoLider(piloto.plano) && <small>Sair do plano Líder do Paddock suspende o paddock dele.</small>}
          </label>
          {papel.erro && <Erro>{papel.erro}</Erro>}
        </section>
      )}

        </details>
      )}

      {/* 6. Configurações: só no próprio perfil, sempre por último */}
      {souEu && (
        <section className="secao">
          <ul className="lista-conta">
            <li>
              <Link to="/perfil/configuracoes">
                <span className="texto"><b>⚙ Configurações</b><small>Avisos, senha, administração e sair</small></span>
                <span className="seta" aria-hidden>›</span>
              </Link>
            </li>
          </ul>
        </section>
      )}

      {compartilhando && dadosImagem && <CompartilharCarta dados={dadosImagem} onFechar={fecharCompartilhar} />}
    </>
  );
}

/** Uma corrida na aba Corridas, no estilo de Minhas corridas: selo da posição, pista · dia e a variação do PI. */
function LinhaCorridaPerfil({ c, emAval = false }: { c: CorridaDoPerfil; emAval?: boolean }) {
  const selo = c.status === 'FIN'
    ? <span className={`mc-selo${c.posicao && c.posicao <= 3 ? ` p${c.posicao}` : ''}`}>{c.posicao}º</span>
    : <span className={`mc-selo st ${c.status}`}>{c.status}</span>;
  const corpo = (
    <>
      {selo}
      <span className="mc-info">
        <b>{c.lobby_nome}</b>
        <small>{[c.pista, formatarDia(c.horario_largada)].filter(Boolean).join(' · ')}</small>
        {c.tipo_final === 'amistosa' && <span className="mc-tags"><span className="mc-tag">Amistosa</span></span>}
      </span>
      <span className="mc-dir">
        {emAval && c.delta_total !== null ? <span className="mc-delta nada">avaliação</span> : c.delta_total === null
          ? <span className="mc-delta nada">sem PI</span>
          : <span className={`mc-delta ${classeDelta(c.delta_total)}`}>{formatarDelta(c.delta_total)}</span>}
      </span>
    </>
  );
  return <li>{c.lobby_id ? <Link to={`/lobby/${c.lobby_id}`} className="mc-res">{corpo}</Link> : <div className="mc-res">{corpo}</div>}</li>;
}

/**
 * Turnos anteriores (seção 30), recolhidos no cartão do PI: o retrato de cada fechamento
 * (divisão, turno, Top % e o PI do fechamento → do reinício).
 */
function TurnosAnteriores({ turnos }: { turnos: SeloTurno[] }) {
  return (
    <details className="pf-turnos">
      <summary>Turnos anteriores ({turnos.length})</summary>
      <ul>
        {turnos.map((t) => (
          <li key={t.turno_numero} title={`${t.posicao}º de ${t.total} no fechamento`}>
            <SoDivisao divisao={t.divisao_nova} />
            <span>
              {t.turno_numero === 0 ? 'Classificação inicial' : `Turno ${t.turno_numero}`} · Top {t.percentual}%
              <small> · PI {formatarPI(t.pi_fechamento)}{t.pi_reinicio !== null ? ` → ${formatarPI(t.pi_reinicio)} no reinício` : ''}</small>
            </span>
          </li>
        ))}
      </ul>
    </details>
  );
}

/** Explica o provisório na própria tela: 8 segmentos, um por competitiva. */
function BarraProvisorio({ corridas, limite, porTurno }: { corridas: number; limite: number; porTurno: boolean }) {
  const faltam = Math.max(0, limite - corridas);
  return (
    <div className="provisorio-barra">
      <div className="provisorio-linha">
        <div className="segmentos-pi" role="img" aria-label={`${corridas} de ${limite} corridas competitivas`}
          style={{ gridTemplateColumns: `repeat(${limite}, 1fr)` }}>
          {Array.from({ length: limite }, (_, i) => <i key={i} className={i < corridas ? 'cheio' : undefined} />)}
        </div>
        <span className="provisorio-conta" aria-hidden>{Math.min(corridas, limite)}/{limite}</span>
      </div>
      <p className="pequeno fraco">
        {porTurno ? (
          <>Nas {limite} primeiras competitivas o PI anda mais rápido. Falta{faltam === 1 ? '' : 'm'} {faltam} para
          sair do provisório. A divisão é atualizada uma vez por dia. Amistosas e faltas não contam.</>
        ) : (
          <>Falta{faltam === 1 ? '' : 'm'} {faltam} corrida{faltam === 1 ? '' : 's'} competitiva{faltam === 1 ? '' : 's'} para
          ganhar divisão e entrar no ranking. Amistosas e faltas não contam.</>
        )}
      </p>
    </div>
  );
}
