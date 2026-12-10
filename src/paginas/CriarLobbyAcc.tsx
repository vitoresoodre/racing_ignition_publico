import { useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { Link, useNavigate, useSearchParams } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { useAcao } from '../lib/usarDados';
import { normalizarDiscord } from '../lib/discord';
import { deCampoDataHora, formatarDataHora, linhasDeRegras, paraCampoDataHora } from '../lib/formato';
import { useSessao } from '../lib/sessao';
import type { Configuracoes, LobbyStatus } from '../lib/tipos';
import { Erro } from '../componentes/comuns';
import { ConteudoCartaoLobby, type Host } from './Lobbies';
import { avisoCotaLobby } from '../lib/cotas';
import { AvisoCota, useMinhasCotas } from '../componentes/AvisoCota';
import { Escudo } from '../componentes/Escudo';
import { botaoOnde, rotuloOnde, textoOnde, type ModoOnde } from '../lib/ondeLobby';
import {
  CHAVES_ACC, CLASSES_ACC, CORRIDA_ACC_MAX, CORRIDA_ACC_MIN, CORRIDA_ACC_RAPIDOS, PISTAS_ACC, QUALY_ACC_RAPIDOS,
  TREINO_ACC_MAX, TREINO_ACC_RAPIDOS, carrosDoTexto, minutosDoCampo, textoMinutos,
} from '../lib/acc';
import {
  CORRIDA_APOS_MAX_MIN, CORRIDA_APOS_PADRAO_MIN, Etapa, REGIOES, daquiAUmaHora, diaMes, emMinutos, paddocksParaCriar,
  somarMinutos, type EstadoEtapa, type OpcaoPaddock,
  OpcaoFastLobby,
} from '../componentes/FormLobbyComum';

/** Etapas do formulário do ACC (as mesmas linhas do GT7 e da F1, com o conteúdo do ACC). */
type IdEtapa = 'basico' | 'carros' | 'horario' | 'sessoes' | 'extras';

/** Valor do seletor de pista para digitar uma que não está na lista. */
const OUTRA = '__outra';
/** Máximo da qualificação (o mesmo `qualificacao_max_min` do banco). */
const QUALY_ACC_MAX = 180;

/**
 * Criar / Editar lobby de ACC (seção 71): só amistosa, PS5 e Xbox juntos, entra pelo nome do
 * cadastro (ID da PSN ou Gamertag); configuração enxuta (classe, pista, treino, classificação e
 * corrida em minutos); senha da sala opcional; até `acc_vagas_max` vagas. Mesmo visual do
 * Criar lobby do GT7 e da F1 (seção 34).
 */
export function FormLobbyAcc({ editando, topo }: { editando?: LobbyStatus; topo?: ReactNode }) {
  const cfg: Configuracoes = editando?.configuracoes ?? {};
  const inicioAtual = editando ? paraCampoDataHora(editando.horario_largada) : daquiAUmaHora();
  const { parametros, piloto, verPaddock } = useSessao();
  const navegar = useNavigate();
  const [busca] = useSearchParams();
  const { enviando, erro, executar } = useAcao();
  const cotas = useMinhasCotas();
  const vagasMax = parametros.accVagasMax;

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

  const [nome, setNome] = useState(editando?.nome ?? '');
  // Pista: da lista do ACC ou digitada ("Outra pista").
  const pistaInicial = editando?.pista ?? '';
  const [escolhaPista, setEscolhaPista] = useState(() =>
    !pistaInicial ? '' : (PISTAS_ACC as readonly string[]).includes(pistaInicial) ? pistaInicial : OUTRA);
  const [pistaDigitada, setPistaDigitada] = useState(() =>
    pistaInicial && !(PISTAS_ACC as readonly string[]).includes(pistaInicial) ? pistaInicial : '');
  const pista = escolhaPista === OUTRA ? pistaDigitada.trim() : escolhaPista;
  const [classe, setClasse] = useState(editando?.categoria && (CLASSES_ACC as readonly string[]).includes(editando.categoria) ? editando.categoria : 'GT3');
  const [carrosTexto, setCarrosTexto] = useState((cfg.carros_permitidos ?? []).join('\n'));
  const [vagas, setVagas] = useState(editando?.vagas ?? vagasMax);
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
  const [treino, setTreino] = useState(cfg.acc_treino_min ? String(cfg.acc_treino_min) : '');
  const [qualy, setQualy] = useState(cfg.qualificacao_min ? String(cfg.qualificacao_min) : '');
  const [corrida, setCorrida] = useState(cfg.minutos ? String(cfg.minutos) : '');
  const [regrasTexto, setRegrasTexto] = useState((cfg.regras_host ?? []).join('\n'));
  const [regiao, setRegiao] = useState(editando?.regiao ?? '');
  const [discord, setDiscord] = useState(cfg.discord ?? (editando ? '' : piloto?.discord_convite ?? ''));
  const [fast, setFast] = useState(!!cfg.fast_lobby);
  const [senha, setSenha] = useState('');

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

  const regras = linhasDeRegras(regrasTexto);
  const limiteRegras = parametros.regrasHostMax;
  const limiteCaracteres = parametros.regrasHostMaxCaracteres;
  const erroRegras = regras.length > limiteRegras
    ? `No máximo ${limiteRegras} regras (uma por linha).`
    : regras.some((r) => r.length > limiteCaracteres) ? `Cada regra pode ter no máximo ${limiteCaracteres} caracteres.` : null;
  const carros = carrosDoTexto(carrosTexto);
  const erroCarros = carros.length > 100 ? 'No máximo 100 carros.'
    : carros.some((c) => c.length > 80) ? 'Cada carro pode ter no máximo 80 caracteres.' : null;
  const corridaAposMin = horaCorrida && horaLobby ? (emMinutos(horaCorrida) - emMinutos(horaLobby) + 1440) % 1440 : null;
  const noPassado = !editando && !!horario && new Date(horario).getTime() <= Date.now();
  const erroCorrida = corridaAposMin !== null && corridaAposMin > CORRIDA_APOS_MAX_MIN
    ? `A corrida precisa começar depois do início do lobby (até ${CORRIDA_APOS_MAX_MIN / 60} h depois).` : null;
  const discordFinal = normalizarDiscord(discord);

  // Tempos: treino 0 a 120 (0 = sem treino), classificação 1 a 180, corrida 5 a 240 (obrigatória).
  const minTreino = minutosDoCampo(treino);
  const minQualy = minutosDoCampo(qualy);
  const minCorrida = minutosDoCampo(corrida);
  const erroTreino = minTreino !== null && !(minTreino >= 0 && minTreino <= TREINO_ACC_MAX) ? `Treino: de 0 a ${TREINO_ACC_MAX} minutos.` : null;
  const erroQualy = minQualy !== null && !(minQualy >= 1 && minQualy <= QUALY_ACC_MAX) ? `Classificação: de 1 a ${QUALY_ACC_MAX} minutos.` : null;
  const erroMinCorrida = minCorrida !== null && !(minCorrida >= CORRIDA_ACC_MIN && minCorrida <= CORRIDA_ACC_MAX)
    ? `Corrida: de ${CORRIDA_ACC_MIN} a ${CORRIDA_ACC_MAX} minutos.` : null;

  const faltas: { nome: string; etapa: IdEtapa; campo: string }[] = [];
  if (!editando && privado && !ondeValido) faltas.push({ nome: 'paddock', etapa: 'basico', campo: 'cl-paddocks' });
  if (nome.trim().length < 3) faltas.push({ nome: 'nome', etapa: 'basico', campo: 'nome-lobby' });
  if (!pista) faltas.push({ nome: 'pista', etapa: 'basico', campo: escolhaPista === OUTRA ? 'pista-outra' : 'pista-acc' });
  if (erroCarros) faltas.push({ nome: 'carros permitidos', etapa: 'carros', campo: 'carros-acc' });
  if (!editando && (!data || !horaLobby)) faltas.push({ nome: 'horário', etapa: 'horario', campo: data ? 'hora-lobby' : 'data-lobby' });
  if (!horaCorrida) faltas.push({ nome: 'início da corrida', etapa: 'horario', campo: 'hora-corrida' });
  if (erroTreino) faltas.push({ nome: 'treino', etapa: 'sessoes', campo: 'acc-treino' });
  if (erroQualy) faltas.push({ nome: 'classificação', etapa: 'sessoes', campo: 'acc-qualy' });
  if (minCorrida === null || erroMinCorrida) faltas.push({ nome: 'duração da corrida', etapa: 'sessoes', campo: 'acc-corrida' });
  if (discordFinal === null) faltas.push({ nome: 'link do Discord', etapa: 'extras', campo: 'link-discord' });
  const faltaEm = (e: IdEtapa) => faltas.some((f) => f.etapa === e);
  const avisoLobby = !editando && cotas ? avisoCotaLobby(cotas, 'amistosa', !!ondeValido) : null;
  const travaPlano = cotas?.valendo && avisoLobby?.esgotada ? avisoLobby.texto : null;

  const estados: Record<IdEtapa, EstadoEtapa> = {
    basico: faltaEm('basico') ? 'falta' : 'ok',
    carros: faltaEm('carros') ? 'falta' : 'ok',
    horario: faltaEm('horario') || noPassado || erroCorrida ? 'falta' : 'ok',
    sessoes: faltaEm('sessoes') ? 'falta' : 'ok',
    extras: erroRegras || faltaEm('extras') ? 'falta' : regras.length || regiao || senha.trim() || discordFinal ? 'ok' : 'opcional',
  };

  // Editando: mantém as chaves que o formulário não conhece (ex.: exclusivo).
  const outras = Object.fromEntries(Object.entries(cfg).filter(([k]) => !CHAVES_ACC.includes(k)));
  const montarConfiguracoes = (): Configuracoes => ({
    ...outras,
    ...(minTreino ? { acc_treino_min: minTreino } : {}),
    ...(minQualy ? { qualificacao_min: minQualy } : {}),
    ...(minCorrida ? { minutos: minCorrida } : {}),
    ...(regras.length ? { regras_host: regras } : {}),
    ...(corridaAposMin !== null ? { corrida_apos_min: corridaAposMin } : {}),
    ...(carros.length ? { carros_permitidos: carros } : {}),
    ...(discordFinal ? { discord: discordFinal } : {}),
    ...(fast ? { fast_lobby: true } : {}),
  });

  async function enviar(e: FormEvent) {
    e.preventDefault();
    if (travaPlano) { document.getElementById('cl-aviso-cota')?.scrollIntoView({ behavior: 'smooth', block: 'center' }); return; }
    if (faltas.length) { abrirEm(faltas[0].etapa, faltas[0].campo); return; }
    if (noPassado) { abrirEm('horario', 'hora-lobby'); return; }
    if (erroCorrida) { abrirEm('horario', 'hora-corrida'); return; }
    if (erroRegras) { abrirEm('extras', 'regras-host'); return; }
    const configuracoes = montarConfiguracoes();
    if (editando) {
      const ok = await executar(() => rpc('editar_lobby', {
        p_lobby: editando.id, p_nome: nome.trim(), p_pista: pista, p_vagas: vagas,
        p_categoria: classe, p_carro: null, p_bop: true, p_regiao: regiao || null, p_configuracoes: configuracoes,
      }));
      if (ok) navegar(`/lobby/${editando.id}`, { replace: true });
      return;
    }
    let criado = '';
    const ok = await executar(async () => {
      criado = await rpc<string>('criar_lobby', {
        p_nome: nome.trim(),
        p_pista: pista,
        p_tipo: 'amistosa',
        p_vagas: vagas,
        p_horario_largada: deCampoDataHora(horario),
        p_categoria: classe,
        p_carro: null,
        p_bop: true,
        p_regiao: regiao || null,
        p_configuracoes: configuracoes,
        p_codigo_sala: senha.trim() || null,
        ...(ondeValido ? { p_paddock: ondeValido } : {}),
        p_jogo: 'acc',
      });
    });
    if (ok) navegar(`/lobby/${criado}`, { replace: true });
  }

  const horarioPrevia = editando ? editando.horario_largada : horario && !Number.isNaN(new Date(horario).getTime()) ? deCampoDataHora(horario) : '';
  const previa = {
    ...(editando ?? {}),
    id: editando?.id ?? 'novo',
    nome, pista, tipo: 'amistosa', vagas, jogo: 'acc',
    formato_time: null,
    categoria: classe,
    carro: null,
    regiao: regiao || null,
    horario_largada: horarioPrevia,
    configuracoes: { ...(regras.length ? { regras_host: regras } : {}), ...(modoOnde === 'exclusivo' ? { exclusivo: true } : {}) },
    inscritos: editando?.inscritos ?? 0,
    na_fila: editando?.na_fila ?? 0,
    adiado: editando?.adiado ?? false,
    status: 'aberto',
  } as LobbyStatus;
  const hostPrevia: Host | undefined = editando && editando.host_id !== piloto?.id
    ? hostEditando ?? undefined
    : piloto ? { psn_id: piloto.psn_id, avatar_caminho: piloto.avatar_caminho } : undefined;

  const resumoBasico = [nome.trim(), pista].filter(Boolean).join(' · ') || 'falta preencher';
  const resumoCarros = [classe, carros.length ? `${carros.length} carro${carros.length > 1 ? 's' : ''}` : 'todos os carros da classe'].join(' · ');
  const dataResumo = editando ? formatarDataHora(editando.horario_largada) : `${diaMes(data)} ${horaLobby}`;
  const resumoHorario = `${dataResumo} · ${vagas} vagas`;
  const resumoSessoes = [minTreino ? `treino ${textoMinutos(minTreino)}` : null, minQualy ? `quali ${textoMinutos(minQualy)}` : null,
    minCorrida && !erroMinCorrida ? `corrida ${textoMinutos(minCorrida)}` : null].filter(Boolean).join(' · ') || 'falta a corrida';
  const resumoExtras = [regras.length && `${regras.length} regra${regras.length > 1 ? 's' : ''}`, regiao, senha.trim() && 'senha ok', discordFinal && 'Discord']
    .filter(Boolean).join(' · ') || 'nada informado';
  const alternarEtapa = (id: IdEtapa) => setAberta((atual) => (atual === id ? null : id));
  const pronto = `ACC · Amistosa · ${classe} · ${editando ? formatarDataHora(editando.horario_largada) : `${diaMes(data)} às ${horaLobby}`} · ${vagas} vagas`;

  /** Campo de minutos com atalhos (toque no atalho de novo para limpar). */
  const campoMinutos = (id: string, rotulo: string, valor: string, mudar: (v: string) => void, rapidos: number[],
    ajuda: string, erroCampo: string | null) => (
    <div className="campo">
      <span id={`rotulo-${id}`}>{rotulo}</span>
      <div className="cl-chips" role="group" aria-labelledby={`rotulo-${id}`}>
        {rapidos.map((m) => (
          <button key={m} type="button" className="cl-chip" aria-pressed={valor === String(m)}
            onClick={() => mudar(valor === String(m) ? '' : String(m))}>{m} min</button>
        ))}
      </div>
      <input id={id} value={valor} onChange={(e) => mudar(e.target.value.replace(/\D/g, ''))} inputMode="numeric" maxLength={3}
        placeholder="Minutos" aria-labelledby={`rotulo-${id}`} aria-invalid={!!erroCampo} />
      {erroCampo ? <small className="erro-campo">{erroCampo}</small> : <small>{ajuda}</small>}
    </div>
  );

  return (
    <form className="cl" onSubmit={enviar} noValidate>
      <h1>{editando ? 'Editar lobby de ACC' : 'Criar lobby'}</h1>
      {topo}
      {editando && (
        <p className="fraco pequeno">
          Dá para mudar até o início do lobby. Grid e fila recebem um aviso com o que mudou; as presenças confirmadas continuam valendo.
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

      <p className="fraco pequeno">
        Lobby de ACC amistoso: não vale PI e o resultado é opcional. PS5 e Xbox correm juntos; cada piloto entra pelo nome
        do cadastro (ID da PSN ou Gamertag). A senha da sala é opcional.
      </p>

      {!editando && cotas && (
        <div id="cl-aviso-cota"><AvisoCota cotas={cotas} aviso={avisoLobby} /></div>
      )}

      <OpcaoFastLobby marcado={fast} onMudar={setFast} competitiva={false} />

      <span className="cl-rotulo">Prévia na lista de lobbies</span>
      <div className={`lb-cartao cl-previa${mostrarOnde ? ' com-fita' : ''}`} aria-hidden>
        {mostrarOnde && <span className={`cl-fita ${modoOnde}`}>{rotuloOnde(modoOnde, paddockEscolhido?.sigla)}</span>}
        <ConteudoCartaoLobby l={previa} moduloPi={parametros.moduloPi} host={hostPrevia} sigla={paddockEscolhido?.sigla ?? null} />
      </div>

      <div className="cl-etapas">
        <Etapa id="basico" titulo="O básico" sub="Nome e pista" resumo={resumoBasico} estado={estados.basico}
          aberta={aberta === 'basico'} onAlternar={alternarEtapa}>
          <label className="campo">
            <span>Nome do lobby</span>
            <input id="nome-lobby" value={nome} onChange={(e) => setNome(e.target.value)} maxLength={60}
              placeholder="Ex.: GT3 de quinta" aria-invalid={nome.length > 0 && nome.trim().length < 3} />
            <small>De 3 a 60 caracteres.</small>
          </label>
          <label className="campo">
            <span>Pista</span>
            <select id="pista-acc" value={escolhaPista} onChange={(e) => setEscolhaPista(e.target.value)}>
              <option value="">Escolher pista</option>
              {PISTAS_ACC.map((p) => <option key={p}>{p}</option>)}
              <option value={OUTRA}>Outra pista…</option>
            </select>
          </label>
          {escolhaPista === OUTRA && (
            <label className="campo">
              <span>Qual pista?</span>
              <input id="pista-outra" value={pistaDigitada} onChange={(e) => setPistaDigitada(e.target.value)} maxLength={80}
                placeholder="Como aparece no jogo" />
            </label>
          )}
        </Etapa>

        <Etapa id="carros" titulo="Carros" sub="Classe e carros permitidos" resumo={resumoCarros} estado={estados.carros}
          aberta={aberta === 'carros'} onAlternar={alternarEtapa}>
          <div className="campo">
            <span id="rotulo-classe">Classe</span>
            <div className="cl-chips" role="group" aria-labelledby="rotulo-classe">
              {CLASSES_ACC.map((c) => (
                <button key={c} type="button" className="cl-chip" aria-pressed={classe === c} onClick={() => setClasse(c)}>{c}</button>
              ))}
            </div>
            <small>O BoP do ACC é fixo do jogo: vale sempre.</small>
          </div>
          <label className="campo">
            <span>Carros permitidos</span>
            <textarea id="carros-acc" value={carrosTexto} onChange={(e) => setCarrosTexto(e.target.value)} rows={3}
              aria-invalid={!!erroCarros} placeholder={'Opcional, um por linha. Ex.:\nPorsche 992 GT3 R\nFerrari 296 GT3'} />
            {erroCarros ? <small className="erro-campo">{erroCarros}</small>
              : <small>Sem lista, vale qualquer carro da classe.</small>}
          </label>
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
            : <small className="muito-fraco">O início do lobby é a hora de entrar na sala. O início da corrida é só informativo.</small>}
          <div className="campo">
            <span id="rotulo-vagas">Vagas</span>
            <div className="cl-passo" role="group" aria-labelledby="rotulo-vagas">
              <button type="button" aria-label="Menos uma vaga" disabled={vagas <= vagasMin} onClick={() => setVagas((v) => Math.max(vagasMin, v - 1))}>−</button>
              <output aria-live="polite">{vagas}</output>
              <button type="button" aria-label="Mais uma vaga" disabled={vagas >= vagasMax} onClick={() => setVagas((v) => Math.min(vagasMax, v + 1))}>+</button>
            </div>
            {editando ? <small>Só dá para aumentar: hoje são {editando.vagas}. As vagas a mais puxam a fila na hora.</small>
              : <small>Até {vagasMax}, o máximo da sala do ACC no console.</small>}
          </div>
        </Etapa>

        <Etapa id="sessoes" titulo="Sessões" sub="Treino, classificação e corrida" resumo={resumoSessoes} estado={estados.sessoes}
          aberta={aberta === 'sessoes'} onAlternar={alternarEtapa}>
          {campoMinutos('acc-treino', 'Treino (opcional)', treino, setTreino, TREINO_ACC_RAPIDOS,
            `Até ${TREINO_ACC_MAX} minutos. Vazio ou 0: sem treino.`, erroTreino)}
          {campoMinutos('acc-qualy', 'Classificação (opcional)', qualy, setQualy, QUALY_ACC_RAPIDOS,
            `De 1 a ${QUALY_ACC_MAX} minutos. Vazio: sem classificação.`, erroQualy)}
          {campoMinutos('acc-corrida', 'Corrida', corrida, setCorrida, CORRIDA_ACC_RAPIDOS,
            `Obrigatória, de ${CORRIDA_ACC_MIN} a ${CORRIDA_ACC_MAX} minutos. Com os tempos, o site estima até que horas o lobby vai.`, erroMinCorrida)}
        </Etapa>

        <Etapa id="extras" titulo="Regras, região, Discord e senha" sub="Opcional" resumo={resumoExtras} estado={estados.extras}
          aberta={aberta === 'extras'} onAlternar={alternarEtapa}>
          <label className="campo">
            <span>Regras do host</span>
            <textarea id="regras-host" value={regrasTexto} onChange={(e) => setRegrasTexto(e.target.value)} rows={3}
              className="regras-host-campo" aria-invalid={!!erroRegras}
              placeholder={'Uma regra por linha. Ex.:\nRespeitar os limites de pista\nSem ultrapassar na bandeira amarela'} />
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
          {!editando && (
            <label className="campo">
              <span>Senha da sala</span>
              <input value={senha} onChange={(e) => setSenha(e.target.value)} maxLength={6} placeholder="Opcional" autoCapitalize="off" />
              <small>Opcional, até 6 caracteres. Se informar, só o grid vê. Dá para pôr depois em Gerenciar lobby.</small>
            </label>
          )}
        </Etapa>
      </div>

      {erro && <Erro>{erro}</Erro>}
      {editando && <Link to={`/lobby/${editando.id}`} className="link-botao cl-voltar">Voltar sem salvar</Link>}
      <div className="barra-acao cl-barra">
        {mostrarOnde && <span className={`cl-chip-onde ${modoOnde}`}>{rotuloOnde(modoOnde, paddockEscolhido?.sigla)} · ACC</span>}
        <button className={`botao largo${faltas.length || travaPlano ? ' cl-travado' : ''}`} disabled={enviando}
          aria-disabled={faltas.length > 0 || !!travaPlano} aria-describedby="cl-barra-texto">
          {editando ? (enviando ? 'Salvando…' : 'Salvar alterações') : (enviando ? 'Criando…' : mostrarOnde ? botaoOnde(modoOnde) : 'Criar lobby')}
        </button>
        <small id="cl-barra-texto">
          {travaPlano ? <b>{travaPlano}</b>
            : faltas.length ? <>Falta: <b>{faltas.map((f) => f.nome).join(', ')}</b></> : pronto}
        </small>
      </div>
    </form>
  );
}
