import { useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { Link, useNavigate, useSearchParams } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { useAcao } from '../lib/usarDados';
import { normalizarDiscord } from '../lib/discord';
import { deCampoDataHora, formatarDataHora, linhasDeRegras, paraCampoDataHora } from '../lib/formato';
import { ehAdministrador, usePodeCompetitivaDupla, usePodeCompetitivaF1, usePodeCriarTime, useSessao, useVerAgenda } from '../lib/sessao';
import type { Configuracoes, FormatoTime, LobbyStatus, TipoCorrida } from '../lib/tipos';
import { Erro } from '../componentes/comuns';
import { nomeCurtoDaPista } from '../lib/pistas';
import { EscolherPista } from '../componentes/EscolherPista';
import { ConteudoCartaoLobby, type Host } from './Lobbies';
import { avisoCotaLobby } from '../lib/cotas';
import { AvisoCota, useMinhasCotas } from '../componentes/AvisoCota';
import { Escudo } from '../componentes/Escudo';
import { botaoOnde, rotuloOnde, textoOnde, type ModoOnde } from '../lib/ondeLobby';
import {
  ASSISTENCIAS_F1, CATEGORIAS_F1, CHAVES_F1, CLIMA_F1, COLISOES_F1, CORTE_CURVA_F1, DANO_F1, DISTANCIA_F1, EQUIPES_F1,
  F1_CORRIDAS_MAX, NOME_CATEGORIA_F1, PISTAS_F1_RAPIDAS, QUALIFICACAO_F1, QUALIFICACAO_F1_MIN, SAFETY_CAR_F1, VAGAS_MAX,
  textoDistancia, textoPerformance,
} from '../lib/f1';
import {
  CORRIDA_APOS_MAX_MIN, CORRIDA_APOS_PADRAO_MIN, Etapa, REGIOES, daquiAUmaHora, diaMes, emMinutos, paddocksParaCriar,
  somarMinutos, type EstadoEtapa, type OpcaoPaddock,
  OpcaoFastLobby,
} from '../componentes/FormLobbyComum';

/** Etapas do formulário da F1 (as mesmas linhas do GT7, com o conteúdo da F1). */
type IdEtapa = 'basico' | 'carros' | 'horario' | 'corrida' | 'ajustes' | 'extras';

/** '' não informado, 'sim' ou 'nao' (as opções sim/não da configuração). */
type SimNao = '' | 'sim' | 'nao';
const deSimNao = (v: boolean | undefined): SimNao => (v == null ? '' : v ? 'sim' : 'nao');

const FORMATOS: { valor: FormatoTime | ''; nome: string; explicacao: string }[] = [
  { valor: '', nome: 'Individual', explicacao: 'Cada um por si.' },
  { valor: 'escolha', nome: 'Dupla: escolha', explicacao: 'Cada piloto convida o parceiro de equipe; quem ficar sem par é sorteado no início do lobby.' },
  { valor: 'aleatorio', nome: 'Dupla: sorteio', explicacao: 'As duplas são sorteadas no início do lobby entre quem confirmou presença.' },
];

/**
 * Criar / Editar lobby de F1 (seção 62): amistosa ou, desde 28/10, competitiva (62.11: mesmo PI do GT7,
 * uma corrida só, F1 ou F2 com performance igual); sem código da sala (o host convida pelo EA ID),
 * até 20 vagas. Mesmo visual do Criar lobby do GT7 (seção 34).
 */
export function FormLobbyF1({ editando, topo }: { editando?: LobbyStatus; topo?: ReactNode }) {
  const cfg: Configuracoes = editando?.configuracoes ?? {};
  const inicioAtual = editando ? paraCampoDataHora(editando.horario_largada) : daquiAUmaHora();
  const { parametros, piloto, verPaddock } = useSessao();
  const navegar = useNavigate();
  const [busca] = useSearchParams();
  const { enviando, erro, executar } = useAcao();
  const cotas = useMinhasCotas();

  // "Onde": Público ou Privado (num paddock). Não muda depois de criado.
  const [privado, setPrivado] = useState(!!busca.get('paddock'));
  const [onde, setOnde] = useState(busca.get('paddock') ?? '');
  const [paddocks, setPaddocks] = useState<OpcaoPaddock[]>([]);
  useEffect(() => {
    if (!verPaddock || editando) return;
    paddocksParaCriar(piloto?.papel === 'administrador').then(setPaddocks).catch(() => setPaddocks([]));
  }, [verPaddock, piloto?.papel, editando]);
  const [paddockDoLobby, setPaddockDoLobby] = useState<OpcaoPaddock | null>(null);
  useEffect(() => {
    if (!editando?.paddock_id) return;
    supabase.from('paddock').select('id, nome, sigla, escudo_caminho').eq('id', editando.paddock_id).maybeSingle()
      .then(({ data }) => setPaddockDoLobby((data as OpcaoPaddock | null) ?? null));
  }, [editando?.paddock_id]);
  const ondeValido = privado && paddocks.some((p) => p.id === onde) ? onde : '';
  useEffect(() => {
    if (privado && !onde && paddocks.length === 1) setOnde(paddocks[0].id);
  }, [privado, onde, paddocks]);
  const modoOnde: ModoOnde = editando
    ? (editando.paddock_id ? (editando.configuracoes?.exclusivo ? 'exclusivo' : 'privado') : 'publico')
    : (privado ? 'privado' : 'publico');
  const mostrarOnde = !!editando || verPaddock;
  const paddockEscolhido = editando ? paddockDoLobby : paddocks.find((p) => p.id === ondeValido) ?? null;

  // Tipo (seção 62.11): a competitiva aparece com o módulo dela; na edição, travado.
  const podeCompetitiva = usePodeCompetitivaF1();
  const admin = ehAdministrador(piloto);
  // ?tipo=competitiva (link da novidade, seção 62.11) já abre na competitiva.
  const [tipo, setTipo] = useState<TipoCorrida>(editando?.tipo ?? (podeCompetitiva && busca.get('tipo') === 'competitiva' ? 'competitiva' : 'amistosa'));
  const competitiva = tipo === 'competitiva';
  const mostrarTipo = editando ? editando.tipo === 'competitiva' : podeCompetitiva;
  const verAgenda = useVerAgenda();

  const [nome, setNome] = useState(editando?.nome ?? '');
  const [pista, setPista] = useState(editando?.pista ?? '');
  // Mais de uma corrida (seção 62.10): as corridas 2 e 3, cada uma com circuito e distância.
  const [corridasExtra, setCorridasExtra] = useState<{ pista: string; distancia: string }[]>(
    () => (cfg.f1_corridas ?? []).map((c) => ({ pista: c.pista, distancia: c.distancia ?? '' })));
  const mudarCorrida = (i: number, mudanca: Partial<{ pista: string; distancia: string }>) =>
    setCorridasExtra((atual) => atual.map((c, n) => (n === i ? { ...c, ...mudanca } : c)));
  const totalCorridas = 1 + corridasExtra.length;
  const [categoria, setCategoria] = useState(editando?.categoria ?? 'F1');
  const [bop, setBop] = useState(editando?.bop ?? true);
  // Equipes que valem (só na categoria F1): todas marcadas = sem lista.
  const [equipes, setEquipes] = useState<string[]>(cfg.carros_permitidos?.length ? cfg.carros_permitidos : EQUIPES_F1);
  const podeCriarTime = usePodeCriarTime();
  const podeCompetitivaDupla = usePodeCompetitivaDupla();
  const [formato, setFormato] = useState<FormatoTime | ''>(editando?.formato_time ?? '');
  const [vagas, setVagas] = useState(editando?.vagas ?? VAGAS_MAX.f1);
  const vagasMin = editando ? editando.vagas : 2;
  const [data, setData] = useState(() => inicioAtual.slice(0, 10));
  const [horaLobby, setHoraLobby] = useState(() => inicioAtual.slice(11, 16));
  const [horaCorrida, setHoraCorrida] = useState(() =>
    somarMinutos(inicioAtual.slice(11, 16), cfg.corrida_apos_min ?? CORRIDA_APOS_PADRAO_MIN));
  const horario = data && horaLobby ? `${data}T${horaLobby}` : '';
  const mudarHoraLobby = (nova: string) => {
    if (horaLobby && nova && horaCorrida) setHoraCorrida(somarMinutos(horaCorrida, emMinutos(nova) - emMinutos(horaLobby)));
    setHoraLobby(nova);
  };
  const [qualificacao, setQualificacao] = useState(cfg.f1_qualificacao ?? '');
  const [distancia, setDistancia] = useState(cfg.f1_distancia ?? '');
  const [voltaFormacao, setVoltaFormacao] = useState<SimNao>(deSimNao(cfg.f1_volta_formacao));
  const [parcFerme, setParcFerme] = useState<SimNao>(deSimNao(cfg.f1_parc_ferme));
  const [clima, setClima] = useState(cfg.clima ?? '');
  const [dano, setDano] = useState(cfg.dano ?? '');
  const [safetyCar, setSafetyCar] = useState(cfg.f1_safety_car ?? '');
  const [colisoes, setColisoes] = useState(cfg.f1_colisoes ?? '');
  const [corteCurva, setCorteCurva] = useState(cfg.f1_corte_curva ?? '');
  const [assistencias, setAssistencias] = useState(cfg.f1_assistencias ?? '');
  const [fantasma, setFantasma] = useState<SimNao>(deSimNao(cfg.fantasma));
  // Crossplay é o normal na F1 (a plataforma usa o EA ID): começa ligado.
  const [crossplay, setCrossplay] = useState<SimNao>(editando ? deSimNao(cfg.crossplay) : 'sim');
  const [regrasTexto, setRegrasTexto] = useState((cfg.regras_host ?? []).join('\n'));
  const [regiao, setRegiao] = useState(editando?.regiao ?? '');
  const [discord, setDiscord] = useState(cfg.discord ?? (editando ? '' : piloto?.discord_convite ?? ''));
  const [fast, setFast] = useState(!!cfg.fast_lobby);

  const [aberta, setAberta] = useState<IdEtapa | null>('basico');
  const [focar, setFocar] = useState<string | null>(null);
  const abrirEm = (etapa: IdEtapa, campo: string) => { setAberta(etapa); setFocar(campo); };
  useEffect(() => {
    if (!focar) return;
    const alvo = document.getElementById(focar);
    if (alvo) {
      alvo.focus({ preventScroll: true });
      alvo.scrollIntoView({ behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'center' });
    }
    setFocar(null);
  }, [focar, aberta]);

  const [hostEditando, setHostEditando] = useState<Host | null>(null);
  useEffect(() => {
    if (!editando || editando.host_id === piloto?.id) return;
    supabase.from('piloto').select('psn_id, avatar_caminho').eq('id', editando.host_id).maybeSingle()
      .then(({ data: h }) => setHostEditando((h as Host | null) ?? null));
  }, [editando, piloto?.id]);

  // Competitiva: F1 ou F2 com performance igual (o F1 World tem carros montados); o administrador fica de fora.
  const categorias = competitiva && !admin ? CATEGORIAS_F1.filter((c) => c !== 'F1 World') : CATEGORIAS_F1;
  const bopFinal = competitiva && !admin ? true : bop;
  const listaEquipes = categoria === 'F1' ? EQUIPES_F1 : null;
  const equipesValidas = listaEquipes ? equipes.filter((e) => listaEquipes.includes(e)) : [];
  const todasEquipes = !!listaEquipes && equipesValidas.length === listaEquipes.length;
  const podeDupla = competitiva ? podeCompetitivaDupla : podeCriarTime;
  const formatoValido = editando ? editando.formato_time : podeDupla ? formato || null : null;
  const mostrarFormato = editando ? !!editando.formato_time : podeDupla;

  const regras = linhasDeRegras(regrasTexto);
  const limiteRegras = parametros.regrasHostMax;
  const limiteCaracteres = parametros.regrasHostMaxCaracteres;
  const erroRegras = regras.length > limiteRegras
    ? `No máximo ${limiteRegras} regras (uma por linha).`
    : regras.some((r) => r.length > limiteCaracteres) ? `Cada regra pode ter no máximo ${limiteCaracteres} caracteres.` : null;
  const corridaAposMin = horaCorrida && horaLobby ? (emMinutos(horaCorrida) - emMinutos(horaLobby) + 1440) % 1440 : null;
  const noPassado = !editando && !!horario && new Date(horario).getTime() <= Date.now();
  const erroCorrida = corridaAposMin !== null && corridaAposMin > CORRIDA_APOS_MAX_MIN
    ? `A corrida precisa começar depois do início do lobby (até ${CORRIDA_APOS_MAX_MIN / 60} h depois).` : null;
  const discordFinal = normalizarDiscord(discord);
  // O host entra no grid ao criar: sem EA ID, o banco recusa (crossplay).
  const semEaId = !editando && !piloto?.ea_id;

  const faltas: { nome: string; etapa: IdEtapa; campo: string }[] = [];
  if (!editando && privado && !ondeValido) faltas.push({ nome: 'paddock', etapa: 'basico', campo: 'cl-paddocks' });
  if (nome.trim().length < 3) faltas.push({ nome: 'nome', etapa: 'basico', campo: 'nome-lobby' });
  if (!pista.trim()) faltas.push({ nome: 'pista', etapa: 'basico', campo: 'pista' });
  corridasExtra.forEach((c, i) => {
    if (!c.pista.trim()) faltas.push({ nome: `circuito da corrida ${i + 2}`, etapa: 'basico', campo: `pista-${i + 2}` });
  });
  if (competitiva && !(categorias as readonly string[]).includes(categoria)) faltas.push({ nome: 'categoria', etapa: 'carros', campo: 'categoria-f1' });
  if (listaEquipes && !equipesValidas.length) faltas.push({ nome: 'equipes', etapa: 'carros', campo: 'equipes-permitidas' });
  if (!editando && (!data || !horaLobby)) faltas.push({ nome: 'horário', etapa: 'horario', campo: data ? 'hora-lobby' : 'data-lobby' });
  if (!horaCorrida) faltas.push({ nome: 'início da corrida', etapa: 'horario', campo: 'hora-corrida' });
  // Qualificação obrigatória na competitiva, como no GT7 (Agenda, seção 59).
  const qualyObrigatoria = competitiva && verAgenda;
  if (qualyObrigatoria && (!qualificacao || qualificacao === 'Sem qualificação')) faltas.push({ nome: 'qualificação', etapa: 'corrida', campo: 'rotulo-qualy' });
  if (discordFinal === null) faltas.push({ nome: 'link do Discord', etapa: 'extras', campo: 'link-discord' });
  const faltaEm = (e: IdEtapa) => faltas.some((f) => f.etapa === e);
  const avisoLobby = !editando && cotas ? avisoCotaLobby(cotas, tipo, !!ondeValido) : null;
  const travaPlano = cotas?.valendo && avisoLobby?.esgotada ? avisoLobby.texto : null;

  const estados: Record<IdEtapa, EstadoEtapa> = {
    basico: faltaEm('basico') ? 'falta' : 'ok',
    carros: faltaEm('carros') ? 'falta' : 'ok',
    horario: faltaEm('horario') || noPassado || erroCorrida ? 'falta' : 'ok',
    corrida: faltaEm('corrida') ? 'falta' : competitiva || qualificacao || distancia || voltaFormacao || parcFerme ? 'ok' : 'opcional',
    ajustes: clima || dano || safetyCar || colisoes || corteCurva || assistencias || fantasma || crossplay ? 'ok' : 'opcional',
    extras: erroRegras || faltaEm('extras') ? 'falta' : regras.length || regiao || discordFinal ? 'ok' : 'opcional',
  };

  // Editando: mantém as chaves que o formulário não conhece (ex.: exclusivo).
  const outras = Object.fromEntries(Object.entries(cfg).filter(([k]) => !CHAVES_F1.includes(k)));
  const minutosQualy = qualificacao ? QUALIFICACAO_F1_MIN[qualificacao] : null;
  const montarConfiguracoes = (): Configuracoes => ({
    ...outras,
    ...(qualificacao ? { f1_qualificacao: qualificacao } : {}),
    ...(minutosQualy ? { qualificacao_min: minutosQualy } : {}),
    ...(distancia ? { f1_distancia: distancia } : {}),
    ...(voltaFormacao ? { f1_volta_formacao: voltaFormacao === 'sim' } : {}),
    ...(parcFerme ? { f1_parc_ferme: parcFerme === 'sim' } : {}),
    ...(clima ? { clima } : {}),
    ...(dano ? { dano } : {}),
    ...(safetyCar ? { f1_safety_car: safetyCar } : {}),
    ...(colisoes ? { f1_colisoes: colisoes } : {}),
    ...(corteCurva ? { f1_corte_curva: corteCurva } : {}),
    ...(assistencias ? { f1_assistencias: assistencias } : {}),
    ...(fantasma ? { fantasma: fantasma === 'sim' } : {}),
    ...(crossplay ? { crossplay: crossplay === 'sim' } : {}),
    ...(regras.length ? { regras_host: regras } : {}),
    ...(corridaAposMin !== null ? { corrida_apos_min: corridaAposMin } : {}),
    ...(listaEquipes && !todasEquipes ? { carros_permitidos: equipesValidas } : {}),
    ...(discordFinal ? { discord: discordFinal } : {}),
    ...(fast ? { fast_lobby: true } : {}),
    ...(corridasExtra.length ? { f1_corridas: corridasExtra.map((c) => ({ pista: c.pista.trim(), ...(c.distancia ? { distancia: c.distancia } : {}) })) } : {}),
  });

  async function enviar(e: FormEvent) {
    e.preventDefault();
    if (semEaId) { document.getElementById('cl-aviso-ea')?.scrollIntoView({ behavior: 'smooth', block: 'center' }); return; }
    if (travaPlano) { document.getElementById('cl-aviso-cota')?.scrollIntoView({ behavior: 'smooth', block: 'center' }); return; }
    if (faltas.length) { abrirEm(faltas[0].etapa, faltas[0].campo); return; }
    if (noPassado) { abrirEm('horario', 'hora-lobby'); return; }
    if (erroCorrida) { abrirEm('horario', 'hora-corrida'); return; }
    if (erroRegras) { abrirEm('extras', 'regras-host'); return; }
    const configuracoes = montarConfiguracoes();
    if (editando) {
      const ok = await executar(() => rpc('editar_lobby', {
        p_lobby: editando.id, p_nome: nome.trim(), p_pista: pista.trim(), p_vagas: vagas,
        p_categoria: categoria, p_carro: null, p_bop: bopFinal, p_regiao: regiao || null, p_configuracoes: configuracoes,
      }));
      if (ok) navegar(`/lobby/${editando.id}`, { replace: true });
      return;
    }
    let criado = '';
    const ok = await executar(async () => {
      criado = await rpc<string>('criar_lobby', {
        p_nome: nome.trim(),
        p_pista: pista.trim(),
        p_tipo: tipo,
        p_vagas: vagas,
        p_horario_largada: deCampoDataHora(horario),
        p_categoria: categoria,
        p_carro: null,
        p_bop: bopFinal,
        p_regiao: regiao || null,
        p_configuracoes: configuracoes,
        ...(ondeValido ? { p_paddock: ondeValido } : {}),
        ...(formatoValido ? { p_formato_time: formatoValido } : {}),
        p_jogo: 'f1',
      });
    });
    if (ok) navegar(`/lobby/${criado}`, { replace: true });
  }

  const horarioPrevia = editando ? editando.horario_largada : horario && !Number.isNaN(new Date(horario).getTime()) ? deCampoDataHora(horario) : '';
  const previa = {
    ...(editando ?? {}),
    id: editando?.id ?? 'novo',
    nome, pista: pista.trim(), tipo, vagas, jogo: 'f1',
    formato_time: formatoValido,
    categoria,
    carro: null,
    regiao: regiao || null,
    horario_largada: horarioPrevia,
    configuracoes: { ...(regras.length ? { regras_host: regras } : {}), ...(modoOnde === 'exclusivo' ? { exclusivo: true } : {}),
      ...(corridasExtra.length ? { f1_corridas: corridasExtra.map((c) => ({ pista: c.pista.trim() })) } : {}) },
    inscritos: editando?.inscritos ?? 0,
    na_fila: editando?.na_fila ?? 0,
    adiado: editando?.adiado ?? false,
    status: 'aberto',
  } as LobbyStatus;
  const hostPrevia: Host | undefined = editando && editando.host_id !== piloto?.id
    ? hostEditando ?? undefined
    : piloto ? { psn_id: piloto.psn_id, avatar_caminho: piloto.avatar_caminho } : undefined;

  const resumoBasico = [nome.trim(), pista.trim() && nomeCurtoDaPista(pista), totalCorridas > 1 && `${totalCorridas} corridas`]
    .filter(Boolean).join(' · ') || 'falta preencher';
  const resumoCarros = [categoria, textoPerformance(bopFinal).toLowerCase(),
    listaEquipes && !todasEquipes ? `${equipesValidas.length} equipes` : null].filter(Boolean).join(' · ');
  const dataResumo = editando ? formatarDataHora(editando.horario_largada) : `${diaMes(data)} ${horaLobby}`;
  const resumoHorario = `${dataResumo} · ${vagas} vagas`;
  const resumoCorrida = [qualificacao && (qualificacao === 'Sem qualificação' ? 'sem quali' : `quali ${qualificacao.toLowerCase()}`),
    textoDistancia(distancia), voltaFormacao === 'sim' && 'volta de formação', parcFerme === 'sim' && 'parc fermé']
    .filter(Boolean).join(' · ') || 'não informado';
  const resumoAjustes = [clima, crossplay && (crossplay === 'sim' ? 'crossplay' : 'sem crossplay'), dano && `danos ${dano.toLowerCase()}`,
    safetyCar && `SC ${safetyCar.toLowerCase()}`, colisoes && `colisões ${colisoes.toLowerCase()}`]
    .filter(Boolean).join(' · ') || 'não informado';
  const resumoExtras = [regras.length && `${regras.length} regra${regras.length > 1 ? 's' : ''}`, regiao, discordFinal && 'Discord']
    .filter(Boolean).join(' · ') || 'nada informado';
  const alternarEtapa = (id: IdEtapa) => setAberta((atual) => (atual === id ? null : id));
  const pronto = `F1 · ${competitiva ? 'Competitiva' : 'Amistosa'}${formatoValido ? ' em dupla' : ''}${totalCorridas > 1 ? ` · ${totalCorridas} corridas` : ''} · ${editando ? formatarDataHora(editando.horario_largada) : `${diaMes(data)} às ${horaLobby}`} · ${vagas} vagas`;

  const seletor = (id: string, rotulo: string, valor: string, mudar: (v: string) => void, opcoes: readonly string[]) => (
    <label className="campo">
      <span>{rotulo}</span>
      <select id={id} value={valor} onChange={(e) => mudar(e.target.value)}>
        <option value="">Não informar</option>
        {opcoes.map((o) => <option key={o}>{o}</option>)}
      </select>
    </label>
  );
  const simNao = (rotulo: string, valor: SimNao, mudar: (v: SimNao) => void, sim = 'Sim', nao = 'Não') => (
    <label className="campo">
      <span>{rotulo}</span>
      <select value={valor} onChange={(e) => mudar(e.target.value as SimNao)}>
        <option value="">Não informar</option>
        <option value="sim">{sim}</option>
        <option value="nao">{nao}</option>
      </select>
    </label>
  );

  return (
    <form className="cl" onSubmit={enviar} noValidate>
      <h1>{editando ? 'Editar lobby de F1' : 'Criar lobby'}</h1>
      {topo}
      {editando && (
        <p className="fraco pequeno">
          Dá para mudar até o início do lobby. Grid e fila recebem um aviso com o que mudou; as presenças confirmadas continuam valendo.
        </p>
      )}

      {semEaId && (
        <p className="aviso" id="cl-aviso-ea">
          Para criar um lobby de F1, informe o seu <b>EA ID</b> no perfil: é por ele que os pilotos se encontram no jogo (crossplay).{' '}
          {piloto && <Link to={`/piloto/${piloto.id}/editar?secao=ea`}>Informar o EA ID</Link>}
        </p>
      )}

      {mostrarOnde && (
        <section className="cl-onde-bloco" aria-label={editando ? 'Onde é o lobby (não muda)' : 'Onde vai ser o lobby'}>
          <span className="cl-rotulo">Onde vai ser o lobby?</span>
          <div className="cl-onde-cartoes" role="group" aria-label="Público ou privado">
            <button type="button" className="cl-onde-op publico" aria-pressed={modoOnde === 'publico'}
              disabled={!!editando && modoOnde !== 'publico'}
              onClick={() => { if (editando) return; setPrivado(false); setOnde(''); }}>
              <span className="ic" aria-hidden>🌐</span><b>Público</b><small>Todos da plataforma veem e participam</small>
            </button>
            <button type="button" className="cl-onde-op privado" aria-pressed={modoOnde !== 'publico'}
              disabled={editando ? modoOnde === 'publico' : paddocks.length === 0}
              onClick={() => { if (!editando) setPrivado(true); }}>
              <span className="ic" aria-hidden>🔒</span><b>Privado</b>
              <small>{!editando && paddocks.length === 0 ? 'Você não está em nenhum paddock'
                : 'Dentro de um paddock: todos veem, só membros participam'}</small>
            </button>
          </div>
          {modoOnde !== 'publico' && (
            <div className="cl-paddocks" id="cl-paddocks" tabIndex={-1} role="group" aria-label="Em qual paddock?">
              <span>Em qual paddock?</span>
              {editando ? (
                paddockDoLobby && (
                  <span className="cl-pad" aria-pressed>
                    <Escudo caminho={paddockDoLobby.escudo_caminho ?? null} sigla={paddockDoLobby.sigla} tamanho={28} />
                    <span>{paddockDoLobby.nome}</span>
                  </span>
                )
              ) : paddocks.map((p) => (
                <button key={p.id} type="button" className="cl-pad" aria-pressed={ondeValido === p.id} onClick={() => setOnde(p.id)}>
                  <Escudo caminho={p.escudo_caminho ?? null} sigla={p.sigla} tamanho={28} />
                  <span>{p.nome}</span>
                </button>
              ))}
            </div>
          )}
          <div className={`cl-faixa ${modoOnde}`} role="status">
            <span className="ic" aria-hidden>{modoOnde === 'publico' ? '🌐' : modoOnde === 'exclusivo' ? '★' : '🔒'}</span>
            <span>
              <b>LOBBY {rotuloOnde(modoOnde, paddockEscolhido?.sigla).replace(/^\S+ /, '')}</b>
              {textoOnde(modoOnde, paddockEscolhido?.nome)} Não muda depois de criado.
            </span>
          </div>
        </section>
      )}

      {mostrarTipo && (
        <div className="rk-abas cl-abas" role="group" aria-label={editando ? 'Tipo (não muda)' : 'Tipo'}>
          <button type="button" aria-pressed={competitiva} disabled={!!editando && !competitiva}
            onClick={() => {
              if (editando) return;
              setTipo('competitiva');
              // Uma corrida só, F1 ou F2 com performance igual (seção 62.11).
              setCorridasExtra([]);
              if (!admin) { setBop(true); if (categoria === 'F1 World') setCategoria('F1'); }
            }}>
            <span className="aba">Competitiva<small>Vale PI · F1/F2 iguais · mín. {parametros.minimoPilotosCompetitiva}</small></span>
          </button>
          <button type="button" aria-pressed={!competitiva} disabled={!!editando && competitiva}
            onClick={() => !editando && setTipo('amistosa')}>
            <span className="aba">Amistosa<small>Não mexe no PI · até {F1_CORRIDAS_MAX} corridas</small></span>
          </button>
        </div>
      )}

      <p className="fraco pequeno">
        {competitiva
          ? <>Competitiva de F1: vale o mesmo PI do GT7, com print do resultado obrigatório e contestação. Uma corrida só; abaixo de {parametros.minimoPilotosCompetitiva} pilotos no grid, vira amistosa na largada.</>
          : <>Lobby de F1 amistoso: não vale PI e o resultado é opcional.</>}
        {' '}Não tem código da sala: o host convida o grid pelo EA ID no jogo.
      </p>

      {!editando && cotas && (
        <div id="cl-aviso-cota"><AvisoCota cotas={cotas} aviso={avisoLobby} /></div>
      )}

      {mostrarFormato && (
        <div className="cl-onde" role="group" aria-label={editando ? 'Formato (não muda)' : 'Formato'}>
          <span>Formato:</span>
          {FORMATOS.filter((f) => !editando || f.valor === formato).map((f) => (
            <button key={f.valor} type="button" className="cl-chip" aria-pressed={formato === f.valor}
              disabled={!!editando} onClick={() => setFormato(f.valor)}>
              {f.nome}
            </button>
          ))}
          <span>{FORMATOS.find((f) => f.valor === formato)?.explicacao}{formato && ' A dupla corre na mesma equipe; o resultado soma os pontos de cada dupla.'}</span>
        </div>
      )}

      <OpcaoFastLobby marcado={fast} onMudar={setFast} competitiva={competitiva} />

      <span className="cl-rotulo">Prévia na lista de lobbies</span>
      <div className={`lb-cartao cl-previa${mostrarOnde ? ' com-fita' : ''}`} aria-hidden>
        {mostrarOnde && <span className={`cl-fita ${modoOnde}`}>{rotuloOnde(modoOnde, paddockEscolhido?.sigla)}</span>}
        <ConteudoCartaoLobby l={previa} moduloPi={parametros.moduloPi} host={hostPrevia} sigla={paddockEscolhido?.sigla ?? null} />
      </div>

      <div className="cl-etapas">
        <Etapa id="basico" titulo="O básico" sub={totalCorridas > 1 ? 'Nome e circuitos' : 'Nome e circuito'} resumo={resumoBasico} estado={estados.basico}
          aberta={aberta === 'basico'} onAlternar={alternarEtapa}>
          <label className="campo">
            <span>Nome do lobby</span>
            <input id="nome-lobby" value={nome} onChange={(e) => setNome(e.target.value)} maxLength={60}
              placeholder="Ex.: GP de quinta" aria-invalid={nome.length > 0 && nome.trim().length < 3} />
            <small>De 3 a 60 caracteres.</small>
          </label>
          <div className="campo">
            <span className="rotulo-campo">{totalCorridas > 1 ? 'Circuito da corrida 1' : 'Circuito'}</span>
            <EscolherPista id="pista" jogo="f1" valor={pista} onEscolher={setPista} rapidas={PISTAS_F1_RAPIDAS} rotulo="Escolher circuito" />
          </div>
          {corridasExtra.map((c, i) => (
            <div key={i} className="cl-corrida-f1" role="group" aria-label={`Corrida ${i + 2}`}>
              <div className="campo">
                <span className="rotulo-campo">Circuito da corrida {i + 2}</span>
                <EscolherPista id={`pista-${i + 2}`} jogo="f1" valor={c.pista} onEscolher={(p) => mudarCorrida(i, { pista: p })}
                  rotulo="Escolher circuito" />
              </div>
              <div className="campo">
                <span id={`rotulo-distancia-${i + 2}`}>Distância da corrida {i + 2}</span>
                <div className="cl-chips" role="group" aria-labelledby={`rotulo-distancia-${i + 2}`}>
                  {DISTANCIA_F1.map((d) => (
                    <button key={d} type="button" className="cl-chip pequeno" aria-pressed={c.distancia === d}
                      onClick={() => mudarCorrida(i, { distancia: c.distancia === d ? '' : d })}>{d}</button>
                  ))}
                </div>
              </div>
              <button type="button" className="link-botao" onClick={() => setCorridasExtra((atual) => atual.filter((_, n) => n !== i))}>
                Tirar a corrida {i + 2}
              </button>
            </div>
          ))}
          {!competitiva && totalCorridas < F1_CORRIDAS_MAX && (
            <button type="button" className="botao secundario pequeno" onClick={() => {
              setCorridasExtra((atual) => [...atual, { pista: '', distancia: '' }]);
              setFocar(`pista-${totalCorridas + 1}`);
            }}>+ Adicionar corrida</button>
          )}
          {competitiva ? <small className="muito-fraco">A competitiva tem uma corrida só (várias corridas, só na amistosa).</small> : <small className="muito-fraco">
            Até {F1_CORRIDAS_MAX} corridas em sequência, na mesma sala, com o mesmo grid. Cada uma tem o seu circuito e a sua distância;
            a qualificação e a configuração da sala valem para todas.
          </small>}
        </Etapa>

        <Etapa id="carros" titulo="Carros" sub="Categoria e performance" resumo={resumoCarros} estado={estados.carros}
          aberta={aberta === 'carros'} onAlternar={alternarEtapa}>
          <label className="campo">
            <span>Categoria</span>
            <select id="categoria-f1" value={categoria} onChange={(e) => setCategoria(e.target.value)}>
              {categorias.map((c) => <option key={c} value={c}>{NOME_CATEGORIA_F1[c]}</option>)}
            </select>
          </label>
          <div className="campo">
            <span id="rotulo-performance">Performance dos carros</span>
            <div className="cl-chips" role="group" aria-labelledby="rotulo-performance">
              <button type="button" className="cl-chip" aria-pressed={bopFinal} onClick={() => setBop(true)}>Igual</button>
              <button type="button" className="cl-chip" aria-pressed={!bopFinal} disabled={competitiva && !admin} onClick={() => setBop(false)}>Realista</button>
            </div>
            <small>{competitiva && !admin ? 'Na competitiva, sempre igual: todos os carros com o mesmo desempenho.'
              : 'Igual: todos os carros com o mesmo desempenho. Realista: cada equipe como na temporada.'}</small>
          </div>
          {listaEquipes && (
            <details className="cl-carros" id="equipes-permitidas">
              <summary>
                Equipes permitidas: <b>{todasEquipes ? `todas (${listaEquipes.length})` : `${equipesValidas.length} de ${listaEquipes.length}`}</b>
              </summary>
              <div className="linha-acoes">
                <button type="button" className="link-botao" onClick={() => setEquipes(listaEquipes)}>Marcar todas</button>
                <button type="button" className="link-botao" onClick={() => setEquipes([])}>Desmarcar todas</button>
              </div>
              <div className="cl-chips">
                {listaEquipes.map((t) => (
                  <button key={t} type="button" className="cl-chip pequeno" aria-pressed={equipesValidas.includes(t)}
                    onClick={() => setEquipes((atual) => (atual.includes(t) ? atual.filter((x) => x !== t)
                      : listaEquipes.filter((x) => x === t || atual.includes(x))))}>
                    {t}
                  </button>
                ))}
              </div>
              <small className="muito-fraco">Toque para tirar ou pôr. Na corrida em dupla, cada dupla escolhe a sua equipe entre estas.</small>
            </details>
          )}
        </Etapa>

        <Etapa id="horario" titulo="Horário e vagas" sub="Quando e quantos" resumo={resumoHorario} estado={estados.horario}
          aberta={aberta === 'horario'} onAlternar={alternarEtapa}>
          {editando ? (
            <div className="cl-duas">
              <div className="campo">
                <span>Início do lobby</span>
                <p className="cl-fixo">{formatarDataHora(editando.horario_largada)}</p>
              </div>
              <label className="campo">
                <span>Início da corrida</span>
                <input id="hora-corrida" type="time" value={horaCorrida} onChange={(e) => setHoraCorrida(e.target.value)} aria-invalid={!!erroCorrida} />
              </label>
            </div>
          ) : (
            <>
              <label className="campo">
                <span>Data</span>
                <input id="data-lobby" type="date" value={data} onChange={(e) => setData(e.target.value)}
                  min={paraCampoDataHora(new Date().toISOString()).slice(0, 10)} />
              </label>
              <div className="cl-duas">
                <label className="campo">
                  <span>Início do lobby</span>
                  <input id="hora-lobby" type="time" value={horaLobby} onChange={(e) => mudarHoraLobby(e.target.value)} aria-invalid={noPassado} />
                </label>
                <label className="campo">
                  <span>Início da corrida</span>
                  <input id="hora-corrida" type="time" value={horaCorrida} onChange={(e) => setHoraCorrida(e.target.value)} aria-invalid={!!erroCorrida} />
                </label>
              </div>
            </>
          )}
          {noPassado ? <small className="erro-campo">O início do lobby precisa ser no futuro.</small>
            : erroCorrida ? <small className="erro-campo">{erroCorrida}</small>
            : editando ? <small className="muito-fraco">Para mudar o início do lobby, use "Adiar" em Gerenciar lobby.</small>
            : <small className="muito-fraco">O início do lobby é a hora de entrar na sala (o host manda os convites). O início da corrida é só informativo.</small>}
          <div className="campo">
            <span id="rotulo-vagas">Vagas</span>
            <div className="cl-passo" role="group" aria-labelledby="rotulo-vagas">
              <button type="button" aria-label="Menos uma vaga" disabled={vagas <= vagasMin} onClick={() => setVagas((v) => Math.max(vagasMin, v - 1))}>−</button>
              <output aria-live="polite">{vagas}</output>
              <button type="button" aria-label="Mais uma vaga" disabled={vagas >= VAGAS_MAX.f1} onClick={() => setVagas((v) => Math.min(VAGAS_MAX.f1, v + 1))}>+</button>
            </div>
            {editando ? <small>Só dá para aumentar: hoje são {editando.vagas}. As vagas a mais puxam a fila na hora.</small>
              : <small>Até {VAGAS_MAX.f1}, o grid cheio da F1.</small>}
          </div>
        </Etapa>

        <Etapa id="corrida" titulo="Corrida" sub={qualyObrigatoria ? 'Qualificação e distância' : 'Qualificação e distância (opcional)'} resumo={resumoCorrida} estado={estados.corrida}
          aberta={aberta === 'corrida'} onAlternar={alternarEtapa}>
          <div className="campo">
            <span id="rotulo-qualy">Qualificação</span>
            <div className="cl-chips" role="group" aria-labelledby="rotulo-qualy">
              {QUALIFICACAO_F1.map((q) => (
                <button key={q} type="button" className="cl-chip" aria-pressed={qualificacao === q}
                  onClick={() => setQualificacao((atual) => (atual === q ? '' : q))}>{q}</button>
              ))}
            </div>
            <small>Curta: 18 min. Completa: Q1, Q2 e Q3. One-shot: uma volta só. Toque de novo para não informar.</small>
            {qualyObrigatoria && (
              <small className={!qualificacao || qualificacao === 'Sem qualificação' ? 'cl-falta' : undefined}>
                Obrigatória na competitiva (One-shot, Curta ou Completa): com ela, o site estima até que horas o lobby vai.
              </small>
            )}
          </div>
          <div className="campo">
            <span id="rotulo-distancia">{totalCorridas > 1 ? 'Distância da corrida 1' : 'Distância da corrida'}</span>
            <div className="cl-chips" role="group" aria-labelledby="rotulo-distancia">
              {DISTANCIA_F1.map((d) => (
                <button key={d} type="button" className="cl-chip" aria-pressed={distancia === d}
                  onClick={() => setDistancia((atual) => (atual === d ? '' : d))}>{d}</button>
              ))}
            </div>
            <small>Com a qualificação e a distância, o site estima até que horas o lobby vai.</small>
          </div>
          <div className="cl-duas">
            {simNao('Volta de formação', voltaFormacao, setVoltaFormacao)}
            {simNao('Parc fermé', parcFerme, setParcFerme)}
          </div>
        </Etapa>

        <Etapa id="ajustes" titulo="Configuração da sala" sub="Opcional · clima, crossplay, danos, safety car e colisões" resumo={resumoAjustes}
          estado={estados.ajustes} aberta={aberta === 'ajustes'} onAlternar={alternarEtapa}>
          <div className="cl-duas">
            {seletor('f1-clima', 'Clima', clima, setClima, CLIMA_F1)}
            {simNao('Crossplay', crossplay, setCrossplay, 'Ligado (PS5, Xbox e PC)', 'Desligado')}
            {seletor('f1-dano', 'Danos', dano, setDano, DANO_F1)}
            {seletor('f1-sc', 'Safety car', safetyCar, setSafetyCar, SAFETY_CAR_F1)}
            {seletor('f1-colisoes', 'Colisões', colisoes, setColisoes, COLISOES_F1)}
            {simNao('Fantasma', fantasma, setFantasma, 'Com fantasma', 'Sem fantasma')}
            {seletor('f1-corte', 'Corte de curva', corteCurva, setCorteCurva, CORTE_CURVA_F1)}
            {seletor('f1-assist', 'Assistências', assistencias, setAssistencias, ASSISTENCIAS_F1)}
          </div>
          <small className="muito-fraco cl-junto">Escolha como está na sala do jogo. Com o crossplay ligado, entram pilotos de PS5, Xbox e PC.</small>
        </Etapa>

        <Etapa id="extras" titulo="Regras, região e Discord" sub="Opcional" resumo={resumoExtras} estado={estados.extras}
          aberta={aberta === 'extras'} onAlternar={alternarEtapa}>
          <label className="campo">
            <span>Regras do host</span>
            <textarea id="regras-host" value={regrasTexto} onChange={(e) => setRegrasTexto(e.target.value)} rows={3}
              className="regras-host-campo" aria-invalid={!!erroRegras}
              placeholder={'Uma regra por linha. Ex.:\nSem DRS na primeira volta\nRespeitar as bandeiras azuis'} />
            {erroRegras
              ? <small className="erro-campo">{erroRegras}</small>
              : <small>Uma por linha, até {limiteRegras} regras de {limiteCaracteres} caracteres. Aparecem em destaque no lobby.</small>}
          </label>
          <label className="campo">
            <span>Região</span>
            <select value={regiao} onChange={(e) => setRegiao(e.target.value)}>
              <option value="">Não informar</option>
              {REGIOES.map((r) => <option key={r}>{r}</option>)}
            </select>
          </label>
          <label className="campo">
            <span>Link do Discord</span>
            <input id="link-discord" value={discord} onChange={(e) => setDiscord(e.target.value)} maxLength={120}
              inputMode="url" autoCapitalize="off" autoCorrect="off" spellCheck={false}
              placeholder="discord.gg/seu-convite" aria-invalid={discordFinal === null} />
            {discordFinal === null
              ? <small className="erro-campo">Use um convite do Discord: discord.gg/… ou discord.com/invite/…</small>
              : <small>Opcional. Quem vê o lobby ganha um botão para entrar no servidor.</small>}
          </label>
        </Etapa>
      </div>

      {erro && <Erro>{erro}</Erro>}
      {editando && <Link to={`/lobby/${editando.id}`} className="link-botao cl-voltar">Voltar sem salvar</Link>}
      <div className="barra-acao cl-barra">
        {mostrarOnde && <span className={`cl-chip-onde ${modoOnde}`}>{rotuloOnde(modoOnde, paddockEscolhido?.sigla)} · F1{competitiva ? ' · COMPETITIVA' : ''}</span>}
        <button className={`botao largo${faltas.length || travaPlano || semEaId ? ' cl-travado' : ''}`} disabled={enviando}
          aria-disabled={faltas.length > 0 || !!travaPlano || semEaId} aria-describedby="cl-barra-texto">
          {editando ? (enviando ? 'Salvando…' : 'Salvar alterações') : (enviando ? 'Criando…' : mostrarOnde ? botaoOnde(modoOnde) : 'Criar lobby')}
        </button>
        <small id="cl-barra-texto">
          {semEaId ? <b>Falta o seu EA ID no perfil.</b> : travaPlano ? <b>{travaPlano}</b>
            : faltas.length ? <>Falta: <b>{faltas.map((f) => f.nome).join(', ')}</b></> : pronto}
        </small>
      </div>
    </form>
  );
}
