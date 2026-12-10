import { useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { useAcao, useDados } from '../lib/usarDados';
import { normalizarDiscord } from '../lib/discord';
import { PNEUS, deCampoDataHora, formatarDataHora, linhasDeRegras, paraCampoDataHora, textoParadas } from '../lib/formato';
import { REGRA_VGT } from '../componentes/Multiclasse';
import { ehAdministrador, usePodeCompetitivaDupla, usePodeCriarTime, usePodeLobbyEstruturado, usePodeMulticlasse, usePodeSalvarLobby, useSessao, useVerAcc, useVerAgenda, useVerF1 } from '../lib/sessao';
import type { Classe, Configuracoes, FormatoTime, LobbyStatus, TipoCorrida } from '../lib/tipos';
import { jogoDo, type Jogo } from '../lib/f1';
import { CORRIDA_APOS_MAX_MIN, CORRIDA_APOS_PADRAO_MIN, EscolhaJogo, Etapa, OpcaoFastLobby, REGIOES, daquiAUmaHora, diaMes, emMinutos, paddocksParaCriar, somarMinutos, type EstadoEtapa, type OpcaoPaddock } from '../componentes/FormLobbyComum';
import { FormLobbyF1 } from './CriarLobbyF1';
import { FormLobbyAcc } from './CriarLobbyAcc';
import { CLASSES } from '../lib/tipos';
import { Carregando, Erro, Vazio } from '../componentes/comuns';
import { nomeCurtoDaPista } from '../lib/pistas';
import { escolhaProvavel, nomeDaEscolha, nomesDoCatalogo } from '../lib/catalogoPistas';
import { EscolherPista } from '../componentes/EscolherPista';
import { ConteudoCartaoLobby, type Host } from './Lobbies';
import { CARRO_LIVRE_LIMITES, CARRO_MAX_CARACTERES, CARROS_PERMITIDOS_MAX, PP_MAXIMO, PP_MINIMO, carrosDaCategoria, conferirCarroLivre, marcaDoCarro, modelosDigitados, sugestoesDigitadas, textoCarroLivre, textosDoCarroLivre, CARRO_LIVRE_SUGESTOES_MAX } from '../lib/carros';
import type { ChaveLimite, TextosCarroLivre } from '../lib/carros';
import { carregarLobbiesSalvos, carregarLobbiesSalvosDoPaddock, salvarLobby, type DadosDoLobby, type LobbySalvo, type LobbySalvoDoPaddock } from '../lib/lobbiesSalvos';
import { ListaLobbiesSalvos, SalvarModelo } from '../componentes/LobbiesSalvos';
import { etapasEntre } from '../lib/campeonato';
import { avisoCotaLobby } from '../lib/cotas';
import { AvisoCota, useMinhasCotas } from '../componentes/AvisoCota';
import { Escudo } from '../componentes/Escudo';
import { botaoOnde, rotuloOnde, textoOnde, type ModoOnde } from '../lib/ondeLobby';

/** Corrida em time (seção 35): formato escolhido na criação (amistosa e, desde 24/10, competitiva, 35.9). */
const FORMATOS: { valor: FormatoTime | ''; nome: string; explicacao: string }[] = [
  { valor: '', nome: 'Individual', explicacao: 'Cada um por si.' },
  { valor: 'escolha', nome: 'Dupla: escolha', explicacao: 'Cada piloto convida o parceiro; quem ficar sem par é sorteado no início do lobby.' },
  { valor: 'aleatorio', nome: 'Dupla: sorteio', explicacao: 'As duplas são sorteadas no início do lobby entre quem confirmou presença.' },
];

// "Fórmula" (19/10): carros de fórmula do GT7; sem lista no app, o host digita os modelos.
export const CATEGORIAS = ['Gr.1', 'Gr.2', 'Gr.3', 'Gr.4', 'Gr.B', 'Fórmula'];
const MULTIPLICADORES = ['Desligado', '1x', '2x', '3x', '4x', '5x', '6x', '7x', '8x', '9x', '10x'];
const DANO = ['Nenhum', 'Leve', 'Pesado', 'Campeonato'];
const CLIMA = ['Fixo (seco)', 'Chuva', 'Variável'];
/** Nomes das pistas do GT7 no catálogo (seção 66), sem o reverso: a lista simples do campeonato. */
export const PISTAS = nomesDoCatalogo('gt7');
/** Marcas do GT7 para a amistosa de marca única (sugestões do campo Carro; o texto continua livre). */
const MARCAS = [
  'Abarth', 'Alfa Romeo', 'Alpine', 'Amuse', 'Aston Martin', 'Audi', 'Autobianchi', 'BMW', 'Bugatti', 'Chaparral',
  'Chevrolet', 'Citroën', 'Daihatsu', 'De Tomaso', 'Dodge', 'Ferrari', 'Fiat', 'Ford', 'Genesis', 'Honda', 'Hyundai',
  'Infiniti', 'Jaguar', 'Jeep', 'Lamborghini', 'Lancia', 'Lexus', 'Maserati', 'Mazda', 'McLaren', 'Mercedes-AMG',
  'Mercedes-Benz', 'Mini', 'Mitsubishi', 'Nissan', 'Opel', 'Pagani', 'Peugeot', 'Plymouth', 'Pontiac', 'Porsche',
  'RE Amemiya', 'Renault', 'RUF', 'Shelby', 'Subaru', 'Suzuki', 'Tesla', 'Toyota', 'TVR', 'Volkswagen',
];
/** Tempo de qualificação máximo (parâmetro `qualificacao_max_min`; o banco confere de novo). */
const QUALIFICACAO_MAX_MIN = 180;

/** Chaves das configurações que o formulário edita; as outras (ex.: "pneus" dos lobbies antigos) são mantidas. */
const CHAVES_DO_FORMULARIO = ['qualificacao_min', 'carros_por_classe', 'voltas', 'minutos', 'pneus_permitidos', 'pneus_obrigatorios', 'paradas', 'troca_composto', 'regras_host',
  'corrida_apos_min', 'desgaste', 'combustivel', 'reabastecimento', 'ultrapassagem', 'clima', 'dano', 'so_carros_rua', 'fantasma', 'grid_invertido', 'multiclasse', 'carros_permitidos', 'pp_maximo', 'carro_livre', 'discord', 'fast_lobby'];

/** Multiclasse (seção 55): categoria das duas classes e a regra que o banco põe sempre, em primeiro. */
export const CATEGORIA_MULTICLASSE = 'Gr.1 + Gr.3';
export { REGRA_VGT };

/**
 * Criar lobby: com a F1 (seção 62) ou o ACC (seção 71) liberados, a primeira escolha é o jogo;
 * cada um tem o seu formulário. O jogo fica no endereço (?jogo=f1 ou ?jogo=acc), junto com o
 * paddock dos atalhos.
 */
export function CriarLobby() {
  const verF1 = useVerF1();
  const verAcc = useVerAcc();
  const { piloto } = useSessao();
  const [busca, setBusca] = useSearchParams();
  // Conta do Xbox (seção 62.8) não corre GT7: só F1 e, com ele liberado, ACC (seção 71.2).
  const xbox = piloto?.plataforma === 'xbox';
  const jogos: Jogo[] = [...(xbox ? [] : ['gt7' as const]), ...(verF1 || xbox ? ['f1' as const] : []), ...(verAcc ? ['acc' as const] : [])];
  const pedido = busca.get('jogo');
  const jogo: Jogo = jogos.find((j) => j === pedido) ?? jogos[0];
  const escolher = (j: Jogo) => setBusca((atual) => {
    const novo = new URLSearchParams(atual);
    if (j === jogos[0]) novo.delete('jogo'); else novo.set('jogo', j);
    return novo;
  }, { replace: true });
  const topo = jogos.length > 1 ? <EscolhaJogo jogo={jogo} onEscolher={escolher} jogos={jogos} /> : null;
  if (jogo === 'acc') return <FormLobbyAcc key="acc" topo={topo} />;
  return jogo === 'f1' ? <FormLobbyF1 key="f1" topo={topo} /> : <FormLobby key="gt7" topo={topo} />;
}

/**
 * Editar lobby (seção 5.7): o mesmo formulário, preenchido. Vale até o início do lobby.
 * Tipo, horário (pelo Adiar), "Onde" e código da sala não mudam aqui.
 */
export function EditarLobby() {
  const { id = '' } = useParams();
  const { dados: d, erro, carregando } = useDados(async () => {
    const lobby = dados(await supabase.from('lobby_status').select('*').eq('id', id).maybeSingle()) as LobbyStatus | null;
    const etapa = lobby?.paddock_id ? (await etapasEntre([id]).catch(() => new Set<string>())).has(id) : false;
    return { lobby, etapa };
  }, [id]);
  const lobby = d?.lobby ?? null;
  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!lobby) return <Vazio acao={<Link to="/lobbies" className="botao">Ver lobbies</Link>}>Lobby não encontrado.</Vazio>;
  if (lobby.estado !== 'agendado' || Date.now() >= new Date(lobby.horario_largada).getTime()) {
    return <Vazio acao={<Link to={`/lobby/${id}`} className="botao">Voltar ao lobby</Link>}>O lobby já começou: não dá mais para editar.</Vazio>;
  }
  if (jogoDo(lobby) === 'f1') return <FormLobbyF1 key={lobby.id} editando={lobby} />;
  if (jogoDo(lobby) === 'acc') return <FormLobbyAcc key={lobby.id} editando={lobby} />;
  return <FormLobby key={lobby.id} editando={lobby} etapaDeCampeonato={d?.etapa} />;
}

/** Etapas do formulário (seção 34): uma aberta por vez. */
type IdEtapa = 'basico' | 'carros' | 'horario' | 'corrida' | 'corrida2' | 'ajustes' | 'extras';

/** Quantas pistas aparecem como atalho embaixo do campo Pista. */
const PISTAS_RAPIDAS = 4;

/**
 * As pistas mais usadas nos lobbies dos últimos 30 dias, já com o traçado (seção 66): o nome digitado
 * vira o do catálogo quando dá para reconhecer o traçado. Sem dados, as primeiras da lista.
 */
async function pistasMaisUsadas(): Promise<string[]> {
  const desde = new Date(Date.now() - 30 * 86400_000).toISOString();
  const { data } = await supabase.from('lobby').select('pista').eq('jogo', 'gt7').gte('horario_largada', desde).limit(1000);
  const contagem = new Map<string, number>();
  for (const { pista } of (data ?? []) as { pista: string }[]) {
    const e = escolhaProvavel(pista);
    if (!e || e.pista.jogo !== 'gt7') continue;
    const nome = nomeDaEscolha(e);
    contagem.set(nome, (contagem.get(nome) ?? 0) + 1);
  }
  const usadas = [...contagem.entries()].sort((a, b) => b[1] - a[1]).map(([p]) => p);
  return [...usadas, ...PISTAS_PADRAO.filter((p) => !usadas.includes(p))].slice(0, PISTAS_RAPIDAS);
}

/** Atalhos sem dados de uso. */
const PISTAS_PADRAO = ['Circuit de Spa-Francorchamps · Completo', 'Autodromo Nazionale Monza · Completo',
  'Daytona International Speedway · Misto', 'WeatherTech Raceway Laguna Seca'];

/**
 * Criar lobby / Editar lobby (seção 34 da especificação): tipo em abas estilo placar,
 * "Onde" em chips, prévia ao vivo do cartão da tela Lobbies, etapas em lista (uma aberta
 * por vez) e a barra fixa embaixo. As regras e o que vai para criar_lobby / editar_lobby
 * são os mesmos de antes.
 */
function FormLobby({ editando, etapaDeCampeonato, topo }: { editando?: LobbyStatus; etapaDeCampeonato?: boolean; topo?: ReactNode }) {
  const cfg: Configuracoes = editando?.configuracoes ?? {};
  const inicioAtual = editando ? paraCampoDataHora(editando.horario_largada) : daquiAUmaHora();
  const { parametros, piloto, verPaddock } = useSessao();
  const verAgenda = useVerAgenda();
  const navegar = useNavigate();
  const [busca] = useSearchParams();
  // "Onde": Público ou Privado (num paddock: `onde` é o id). Não muda depois de criado.
  const [privado, setPrivado] = useState(!!busca.get('paddock'));
  const [onde, setOnde] = useState(busca.get('paddock') ?? '');
  const [paddocks, setPaddocks] = useState<OpcaoPaddock[]>([]);
  useEffect(() => {
    if (!verPaddock || editando) return;
    paddocksParaCriar(piloto?.papel === 'administrador').then(setPaddocks).catch(() => setPaddocks([]));
  }, [verPaddock, piloto?.papel, editando]);
  // Editando um lobby de paddock: o chip travado mostra o paddock dele.
  const [paddockDoLobby, setPaddockDoLobby] = useState<OpcaoPaddock | null>(null);
  useEffect(() => {
    if (!editando?.paddock_id) return;
    supabase.from('paddock').select('id, nome, sigla, escudo_caminho').eq('id', editando.paddock_id).maybeSingle()
      .then(({ data }) => setPaddockDoLobby((data as OpcaoPaddock | null) ?? null));
  }, [editando?.paddock_id]);
  // Link de um paddock em que o usuário não pode criar: fica sem paddock (Público, ou Privado esperando a escolha).
  const ondeValido = privado && paddocks.some((p) => p.id === onde) ? onde : '';
  // Com um paddock só, o Privado já vem com ele escolhido.
  useEffect(() => {
    if (privado && !onde && paddocks.length === 1) setOnde(paddocks[0].id);
  }, [privado, onde, paddocks]);
  // Lobby exclusivo (seção 60): só o líder do paddock (e o administrador) cria; não muda depois.
  const [exclusivo, setExclusivo] = useState(false);
  const podeExclusivo = !!paddocks.find((p) => p.id === ondeValido)?.lider;
  const exclusivoValido = !editando && exclusivo && podeExclusivo;
  // A escolha em três cores (seção 60.6, nota de tela de 23/10): verde público, roxo privado, dourado exclusivo.
  const modoOnde: ModoOnde = editando
    ? (editando.paddock_id ? (editando.configuracoes?.exclusivo ? 'exclusivo' : 'privado') : 'publico')
    : (!privado ? 'publico' : exclusivoValido ? 'exclusivo' : 'privado');
  const mostrarOnde = !!editando || verPaddock;
  const { enviando, erro, executar } = useAcao();
  const cotas = useMinhasCotas();
  // Sem o módulo PI só existe lobby amistoso, e a escolha do tipo some.
  // Atalhos do Início (seção 39): ?time=1 já abre em Amistosa com dupla; ?modelos=1, na lista de modelos.
  const pedeTime = !editando && busca.get('time') === '1';
  const pedeModelos = !editando && busca.get('modelos') === '1';
  const [tipo, setTipo] = useState<TipoCorrida>(editando?.tipo ?? (parametros.moduloPi && !pedeTime ? 'competitiva' : 'amistosa'));
  const [nome, setNome] = useState(editando?.nome ?? '');
  // Etapa de campeonato a completar (seção 38): a pista ainda não foi definida.
  const [pista, setPista] = useState(etapaDeCampeonato && editando?.pista === 'A definir' ? '' : editando?.pista ?? '');
  const [rapidas, setRapidas] = useState<string[]>(PISTAS_PADRAO);
  useEffect(() => { pistasMaisUsadas().then(setRapidas).catch(() => {}); }, []);
  // '' = carro livre, sem categoria: na competitiva, só o administrador (seção 43).
  const [categoria, setCategoria] = useState(editando?.tipo === 'competitiva' ? editando.categoria ?? '' : 'Gr.3');
  // Amistosa: categoria opcional ('' = livre), que libera a lista de carros (seção 36).
  const [categoriaAmistosa, setCategoriaAmistosa] = useState(editando?.tipo === 'amistosa' ? editando.categoria ?? '' : '');
  const [carro, setCarro] = useState(editando?.carro ?? '');
  const [bop, setBop] = useState(editando?.bop ?? true);
  const [soRua, setSoRua] = useState(cfg.so_carros_rua ?? false);
  // Os chips guardam a lista da Gr.3; a lista de outra categoria (digitada) fica em `modelosTexto`.
  const [permitidosCarros, setPermitidosCarros] = useState<string[]>(
    () => (carrosDaCategoria(editando?.categoria) ? cfg.carros_permitidos : null) ?? carrosDaCategoria('Gr.3') ?? []);
  // Multiclasse (seção 55.4): modelos digitados de cada classe, um por linha (em branco = qualquer um).
  const [textoClasse, setTextoClasse] = useState<Record<Classe, string>>(() => textosDasClasses(cfg));
  const [modelosTexto, setModelosTexto] = useState(
    () => (!carrosDaCategoria(editando?.categoria) ? cfg.carros_permitidos ?? [] : []).join('\n'));
  const [ppMaximo, setPpMaximo] = useState(cfg.pp_maximo != null ? String(cfg.pp_maximo) : '');
  // Competitiva com carro livre (seção 75): peso, PP, potência e período, obrigatórios.
  const [carroLivre, setCarroLivre] = useState<TextosCarroLivre>(() => textosDoCarroLivre(cfg.carro_livre));
  const [sugestoesTexto, setSugestoesTexto] = useState((cfg.carro_livre?.sugestoes ?? []).join('\n'));
  const podeCriarTime = usePodeCriarTime();
  const podeCompetitivaDupla = usePodeCompetitivaDupla();
  // Lobby estruturado (seção 61): 2 corridas em sequência; só na criação e fora de etapa de campeonato.
  // Da Corrida 2 o host escolhe pista, qualificação, duração, paradas e o intervalo; o resto é o da Corrida 1.
  const podeEstruturado = usePodeLobbyEstruturado() && !editando && !etapaDeCampeonato;
  const [estruturadoMarcado, setEstruturadoMarcado] = useState(false);
  const estruturado = podeEstruturado && estruturadoMarcado;
  const [pista2, setPista2] = useState('');
  const [qualy2, setQualy2] = useState('');
  const [duracaoTipo2, setDuracaoTipo2] = useState<'voltas' | 'minutos'>('voltas');
  const [duracao2, setDuracao2] = useState('');
  const [paradas2, setParadas2] = useState('');
  const [intervalo, setIntervalo] = useState(String(parametros.estruturadoIntervaloMin));
  const [gridInvertido2, setGridInvertido2] = useState(false);
  const [formato, setFormato] = useState<FormatoTime | ''>(editando?.formato_time ?? (pedeTime && podeCriarTime ? 'escolha' : ''));
  const [vagas, setVagas] = useState(editando?.vagas ?? 16);
  // Editando: as vagas só aumentam (a mais puxam a fila).
  const vagasMinBase = editando ? editando.vagas : 2;
  const [data, setData] = useState(() => inicioAtual.slice(0, 10));
  const [horaLobby, setHoraLobby] = useState(() => inicioAtual.slice(11, 16));
  const [horaCorrida, setHoraCorrida] = useState(() =>
    somarMinutos(inicioAtual.slice(11, 16), cfg.corrida_apos_min ?? CORRIDA_APOS_PADRAO_MIN));
  const horario = data && horaLobby ? `${data}T${horaLobby}` : '';
  // Mudar o início do lobby leva junto o da corrida, mantendo a diferença.
  const mudarHoraLobby = (nova: string) => {
    if (horaLobby && nova && horaCorrida) setHoraCorrida(somarMinutos(horaCorrida, emMinutos(nova) - emMinutos(horaLobby)));
    setHoraLobby(nova);
  };
  const [regiao, setRegiao] = useState(editando?.regiao ?? '');
  const [discord, setDiscord] = useState(cfg.discord ?? (editando ? '' : piloto?.discord_convite ?? ''));
  const [fast, setFast] = useState(!!cfg.fast_lobby);
  const [duracaoTipo, setDuracaoTipo] = useState<'voltas' | 'minutos'>(cfg.minutos != null && cfg.voltas == null ? 'minutos' : 'voltas');
  const [duracao, setDuracao] = useState(String(cfg.voltas ?? cfg.minutos ?? ''));
  const [qualy, setQualy] = useState(cfg.qualificacao_min != null ? String(cfg.qualificacao_min) : '');
  // Pneus: `pneus` = permitidos (inclui os obrigatórios); `obrigatorios` = os que cada um tem de usar.
  const [pneus, setPneus] = useState<string[]>(cfg.pneus_permitidos ?? []);
  const [obrigatorios, setObrigatorios] = useState<string[]>(cfg.pneus_obrigatorios ?? []);
  const [paradas, setParadas] = useState(cfg.paradas != null ? String(cfg.paradas) : '');
  const [paradasMax, setParadasMax] = useState(3);
  // Trocar de composto: '' não informado, 'sim' ou 'nao'.
  const [trocaComposto, setTrocaComposto] = useState(cfg.troca_composto == null ? '' : cfg.troca_composto ? 'sim' : 'nao');
  const [desgaste, setDesgaste] = useState(cfg.desgaste ?? '');
  const [combustivel, setCombustivel] = useState(cfg.combustivel ?? '');
  // Campo livre, como aparece no GT7 (02/10).
  const [reabastecimento, setReabastecimento] = useState(cfg.reabastecimento ?? '');
  const [ultrapassagem, setUltrapassagem] = useState(cfg.ultrapassagem ?? '');
  const [clima, setClima] = useState(cfg.clima ?? '');
  const [dano, setDano] = useState(cfg.dano ?? '');
  // Fantasma: '' não informado, 'sim' ou 'nao'.
  const [fantasma, setFantasma] = useState(cfg.fantasma == null ? '' : cfg.fantasma ? 'sim' : 'nao');
  // Grid invertido (seção 54): '' não informado, 'sim' ou 'nao'.
  const [gridInvertido, setGridInvertido] = useState(cfg.grid_invertido == null ? '' : cfg.grid_invertido ? 'sim' : 'nao');
  const [codigo, setCodigo] = useState('');
  // Multiclasse (seção 55): a regra dos VGT vem sempre e fica fora do campo (o banco a põe).
  const [regrasTexto, setRegrasTexto] = useState((cfg.regras_host ?? []).filter((r) => !(cfg.multiclasse && r === REGRA_VGT)).join('\n'));
  const podeMulticlasse = usePodeMulticlasse();
  const [multiclasseMarcado, setMulticlasseMarcado] = useState(!!cfg.multiclasse);
  // Classe do host ao criar (o banco começa na Gr.3; a Gr.1 é trocada logo depois de criar).
  const [classeHost, setClasseHost] = useState<Classe>('Gr.3');

  // Etapa aberta (abre "O básico" ao entrar) e o campo a focar depois de abrir.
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

  useEffect(() => {
    rpc<number>('param', { p_chave: 'paradas_max' }).then((n) => n != null && setParadasMax(Number(n))).catch(() => {});
  }, []);

  // Host da prévia: eu, ou o host do lobby (um moderador pode editar o lobby de outro).
  const [hostEditando, setHostEditando] = useState<Host | null>(null);
  useEffect(() => {
    if (!editando || editando.host_id === piloto?.id) return;
    supabase.from('piloto').select('psn_id, avatar_caminho').eq('id', editando.host_id).maybeSingle()
      .then(({ data: h }) => setHostEditando((h as Host | null) ?? null));
  }, [editando, piloto?.id]);

  const competitiva = tipo === 'competitiva';
  // Agenda (seção 59): o tempo de qualificação entra no fim estimado do lobby; na competitiva é obrigatório.
  const qualyObrigatoria = competitiva && verAgenda;
  const admin = ehAdministrador(piloto);
  // Multiclasse: na edição, travado como veio; na criação, só quem pode (e fora de etapa de campeonato).
  const mostrarMulticlasse = editando ? !!cfg.multiclasse : podeMulticlasse && !etapaDeCampeonato && !estruturado;
  const multi = mostrarMulticlasse && multiclasseMarcado;
  // Multiclasse: vagas pares (metade para cada classe), de 4 a 16; o passo é de 2.
  const vagasMin = multi ? Math.max(4, vagasMinBase + (vagasMinBase % 2)) : vagasMinBase;
  const passoVagas = multi ? 2 : 1;
  const marcarMulticlasse = (sim: boolean) => {
    setMulticlasseMarcado(sim);
    if (sim) setVagas((v) => Math.min(16, Math.max(4, v + (v % 2))));
  };
  // Carro livre na competitiva (seção 75): todos com o parâmetro; o administrador também sem limites (seção 43).
  const podeCarroLivre = admin || parametros.moduloCarroLivre >= 1;
  const comCarroLivre = competitiva && !multi && !categoria;
  const conferidoCarroLivre = conferirCarroLivre(carroLivre);
  const sugestoes = sugestoesDigitadas(sugestoesTexto);
  const erroCarroLivre = comCarroLivre && !(admin && conferidoCarroLivre.vazio) ? conferidoCarroLivre.erro
    : comCarroLivre && sugestoes.length > CARRO_LIVRE_SUGESTOES_MAX ? `No máximo ${CARRO_LIVRE_SUGESTOES_MAX} carros sugeridos.` : null;
  const categoriaFinal = multi ? CATEGORIA_MULTICLASSE : (competitiva ? categoria : categoriaAmistosa) || null;
  // Carros permitidos (seção 36): só quando o app tem a lista da categoria (hoje Gr.3).
  const listaCategoria = carrosDaCategoria(categoriaFinal);
  const permitidosValidos = listaCategoria ? permitidosCarros.filter((c) => listaCategoria.includes(c)) : [];
  const todosCarros = !!listaCategoria && permitidosValidos.length === listaCategoria.length;
  // Multiclasse: só vai para o banco a classe com modelos digitados.
  const modelosClasse = Object.fromEntries(CLASSES.map((c) => [c, multi ? modelosDigitados(textoClasse[c]) : []])) as Record<Classe, string[]>;
  const erroClasse = Object.fromEntries(CLASSES.map((c) => [c, erroDosModelos(modelosClasse[c])])) as Record<Classe, string | null>;
  const classesComLista = CLASSES.filter((c) => modelosClasse[c].length);
  const porClasse: Configuracoes['carros_por_classe'] | null = classesComLista.length
    ? Object.fromEntries(classesComLista.map((c) => [c, modelosClasse[c]])) : null;
  // Sem lista no app (Gr.1, Gr.2, Gr.4, Gr.B, Fórmula ou sem categoria): o host digita os modelos (seção 41).
  const digitaModelos = !listaCategoria && !multi;
  const modelos = digitaModelos ? modelosDigitados(modelosTexto) : [];
  const erroModelos = erroDosModelos(modelos);
  // Só a amistosa tem PP máximo (seção 41.2): na competitiva o campo some e o valor não vai.
  const ppNumero = competitiva || ppMaximo.trim() === '' ? null : Number(ppMaximo);
  const erroPp = ppNumero !== null && (!Number.isInteger(ppNumero) || ppNumero < PP_MINIMO || ppNumero > PP_MAXIMO)
    ? `PP máximo: número inteiro de ${PP_MINIMO} a ${PP_MAXIMO}.` : null;
  // Corrida em time (seção 35): na amistosa e, liberada, na competitiva (35.9); nunca no multiclasse; na edição, travada.
  const duplaAqui = !multi && !estruturado && (competitiva ? podeCompetitivaDupla : podeCriarTime);
  const formatoValido = editando ? editando.formato_time : duplaAqui ? formato || null : null;
  const mostrarFormato = editando ? !!editando.formato_time : duplaAqui;
  const gruposPneus = competitiva ? PNEUS.filter((g) => g.grupo === 'Corrida') : PNEUS;
  // Na competitiva só valem os de Corrida (o que foi marcado na amistosa fica guardado, mas não conta).
  const pneusValidos = pneus.filter((p) => !competitiva || p.startsWith('Corrida|'));
  // Obrigatórios só entre os permitidos.
  const obrigatoriosValidos = obrigatorios.filter((p) => pneusValidos.includes(p));
  // Cada toque: fora → pode usar → obrigatório → fora.
  const alternarPneu = (chave: string) => {
    if (!pneus.includes(chave)) setPneus((atual) => [...atual, chave]);
    else if (!obrigatorios.includes(chave)) setObrigatorios((atual) => [...atual, chave]);
    else {
      setPneus((atual) => atual.filter((p) => p !== chave));
      setObrigatorios((atual) => atual.filter((p) => p !== chave));
    }
  };
  const nomePneu = (chave: string) => {
    const [grupo, t] = chave.split('|');
    return competitiva ? t : `${grupo} ${t}`;
  };
  // Na ordem da lista de pneus, não na ordem em que foram marcados.
  const permitidosEmOrdem = PNEUS.flatMap(({ grupo, tipos }) => tipos.map((t) => `${grupo}|${t}`))
    .filter((p) => pneusValidos.includes(p));

  const regras = linhasDeRegras(regrasTexto);
  // No multiclasse, uma das regras é a dos VGT.
  const limiteRegras = parametros.regrasHostMax - (multi ? 1 : 0);
  const limiteCaracteres = parametros.regrasHostMaxCaracteres;
  const erroRegras = regras.length > limiteRegras
    ? `No máximo ${limiteRegras} regras (uma por linha).`
    : regras.some((r) => r.length > limiteCaracteres) ? `Cada regra pode ter no máximo ${limiteCaracteres} caracteres.` : null;

  // Minutos entre o início do lobby e o da corrida (passa da meia-noite se preciso).
  const corridaAposMin = horaCorrida && horaLobby ? (emMinutos(horaCorrida) - emMinutos(horaLobby) + 1440) % 1440 : null;
  const noPassado = !editando && !!horario && new Date(horario).getTime() <= Date.now();
  const erroCorrida = corridaAposMin !== null && corridaAposMin > CORRIDA_APOS_MAX_MIN
    ? `A corrida precisa começar depois do início do lobby (até ${CORRIDA_APOS_MAX_MIN / 60} h depois).` : null;

  // O que falta para liberar o botão (obrigatório), na ordem das etapas.
  // Link do Discord (seção 57): '' sem link, null inválido (o banco confere de novo).
  const discordFinal = normalizarDiscord(discord);
  const faltas: { nome: string; etapa: IdEtapa; campo: string }[] = [];
  if (!editando && privado && !ondeValido) faltas.push({ nome: 'paddock', etapa: 'basico', campo: 'cl-paddocks' });
  if (nome.trim().length < 3) faltas.push({ nome: 'nome', etapa: 'basico', campo: 'nome-lobby' });
  if (!pista.trim()) faltas.push({ nome: 'pista', etapa: 'basico', campo: 'pista' });
  if (!editando && (!data || !horaLobby)) faltas.push({ nome: 'horário', etapa: 'horario', campo: data ? 'hora-lobby' : 'data-lobby' });
  if (!horaCorrida) faltas.push({ nome: 'início da corrida', etapa: 'horario', campo: 'hora-corrida' });
  if (listaCategoria && !permitidosValidos.length) faltas.push({ nome: 'carros', etapa: 'carros', campo: 'carros-permitidos' });
  if (multi) {
    for (const c of CLASSES) {
      if (erroClasse[c]) faltas.push({ nome: `modelos da ${c}`, etapa: 'carros', campo: idModelosClasse(c) });
    }
  }
  if (erroModelos) faltas.push({ nome: 'modelos permitidos', etapa: 'carros', campo: 'modelos-permitidos' });
  if (erroPp) faltas.push({ nome: 'PP máximo', etapa: 'carros', campo: 'pp-maximo' });
  if (erroCarroLivre) faltas.push({ nome: 'limites do carro livre', etapa: 'carros', campo: 'carro-livre-peso_min' });
  const erroQualy = qualy !== '' && !(Number.isInteger(Number(qualy)) && Number(qualy) >= 1 && Number(qualy) <= QUALIFICACAO_MAX_MIN)
    ? `Tempo de qualificação: de 1 a ${QUALIFICACAO_MAX_MIN} minutos.` : null;
  if ((qualyObrigatoria && !qualy) || erroQualy) faltas.push({ nome: 'tempo de qualificação', etapa: 'corrida', campo: 'qualificacao' });
  if (competitiva && !pneusValidos.length) faltas.push({ nome: 'pneus', etapa: 'corrida', campo: 'pneus' });
  if (competitiva && paradas === '') faltas.push({ nome: 'paradas', etapa: 'corrida', campo: 'paradas' });
  // Corrida 2 do lobby estruturado (seção 61.2).
  const erroQualy2 = qualy2 !== '' && !(Number.isInteger(Number(qualy2)) && Number(qualy2) >= 1 && Number(qualy2) <= QUALIFICACAO_MAX_MIN)
    ? `Tempo de qualificação: de 1 a ${QUALIFICACAO_MAX_MIN} minutos.` : null;
  const erroIntervalo = !(intervalo !== '' && Number.isInteger(Number(intervalo)) && Number(intervalo) >= 0 && Number(intervalo) <= 60)
    ? 'Intervalo entre as corridas: de 0 a 60 minutos.' : null;
  if (estruturado) {
    if (!pista2.trim()) faltas.push({ nome: 'pista da Corrida 2', etapa: 'corrida2', campo: 'pista2' });
    if ((qualyObrigatoria && !qualy2) || erroQualy2) faltas.push({ nome: 'qualificação da Corrida 2', etapa: 'corrida2', campo: 'qualificacao2' });
    if (competitiva && paradas2 === '') faltas.push({ nome: 'paradas da Corrida 2', etapa: 'corrida2', campo: 'paradas2' });
    if (erroIntervalo) faltas.push({ nome: 'intervalo entre as corridas', etapa: 'corrida2', campo: 'intervalo' });
  }
  if (discordFinal === null) faltas.push({ nome: 'link do Discord', etapa: 'extras', campo: 'link-discord' });
  const faltaEm = (e: IdEtapa) => faltas.some((f) => f.etapa === e);
  // Cota do plano (seções 29.2b e 60.6): esgotada ou fora do plano trava o botão; o banco confere de novo.
  const avisoLobby = !editando && cotas ? avisoCotaLobby(cotas, competitiva ? 'competitiva' : 'amistosa', !!ondeValido) : null;
  const travaPlano = cotas?.valendo && avisoLobby?.esgotada ? avisoLobby.texto : null;

  const estados: Record<IdEtapa, EstadoEtapa> = {
    basico: faltaEm('basico') ? 'falta' : 'ok',
    carros: faltaEm('carros') ? 'falta' : 'ok',
    horario: faltaEm('horario') || noPassado || erroCorrida ? 'falta' : 'ok',
    corrida: faltaEm('corrida') ? 'falta' : competitiva || duracao || paradas !== '' || trocaComposto || pneusValidos.length ? 'ok' : 'opcional',
    corrida2: faltaEm('corrida2') ? 'falta' : 'ok',
    ajustes: desgaste || combustivel || reabastecimento.trim() || ultrapassagem.trim() || clima || dano || fantasma || gridInvertido ? 'ok' : 'opcional',
    extras: erroRegras || faltaEm('extras') ? 'falta' : regras.length || regiao || codigo.trim() || discordFinal ? 'ok' : 'opcional',
  };

  // Editando: mantém as chaves que o formulário não conhece.
  const outras = Object.fromEntries(Object.entries(cfg).filter(([k]) => !CHAVES_DO_FORMULARIO.includes(k)));
  const montarConfiguracoes = (): Configuracoes => ({
    ...outras,
    ...(qualy ? { qualificacao_min: Number(qualy) } : {}),
    ...(duracao ? { [duracaoTipo]: Number(duracao) } : {}),
    ...(pneusValidos.length ? { pneus_permitidos: permitidosEmOrdem } : {}),
    ...(obrigatoriosValidos.length ? { pneus_obrigatorios: obrigatoriosValidos } : {}),
    ...(paradas ? { paradas: Number(paradas) } : {}),
    ...(trocaComposto ? { troca_composto: trocaComposto === 'sim' } : {}),
    ...(regras.length ? { regras_host: regras } : {}),
    ...(corridaAposMin !== null ? { corrida_apos_min: corridaAposMin } : {}),
    ...(desgaste ? { desgaste } : {}),
    ...(combustivel ? { combustivel } : {}),
    ...(reabastecimento.trim() ? { reabastecimento: reabastecimento.trim() } : {}),
    ...(ultrapassagem.trim() ? { ultrapassagem: ultrapassagem.trim() } : {}),
    ...(clima ? { clima } : {}),
    ...(dano ? { dano } : {}),
    ...(fantasma ? { fantasma: fantasma === 'sim' } : {}),
    ...(gridInvertido ? { grid_invertido: gridInvertido === 'sim' } : {}),
    ...(multi ? { multiclasse: true } : {}),
    ...(tipo === 'amistosa' && soRua && !categoriaFinal ? { so_carros_rua: true } : {}),
    // Todos marcados = sem lista (vale a categoria inteira, inclusive carros novos).
    ...(listaCategoria && !todosCarros ? { carros_permitidos: permitidosValidos } : {}),
    ...(multi && porClasse ? { carros_por_classe: porClasse } : {}),
    ...(modelos.length ? { carros_permitidos: modelos } : {}),
    ...(ppNumero !== null ? { pp_maximo: ppNumero } : {}),
    ...(comCarroLivre && conferidoCarroLivre.valor
      ? { carro_livre: { ...conferidoCarroLivre.valor, ...(sugestoes.length ? { sugestoes } : {}) } } : {}),
    ...(discordFinal ? { discord: discordFinal } : {}),
    ...(exclusivoValido ? { exclusivo: true } : {}),
    ...(fast ? { fast_lobby: true } : {}),
  });
  // Corrida 2: a configuração da 1 com o que é dela (pista à parte); o início da corrida acompanha a qualificação.
  const CHAVES_DA_CORRIDA = ['qualificacao_min', 'voltas', 'minutos', 'paradas', 'grid_invertido', 'corrida_apos_min'];
  const montarConfiguracoes2 = (): Configuracoes => {
    const base = montarConfiguracoes();
    return {
      ...Object.fromEntries(Object.entries(base).filter(([k]) => !CHAVES_DA_CORRIDA.includes(k))),
      ...(qualy2 ? { qualificacao_min: Number(qualy2), corrida_apos_min: Number(qualy2) }
        : base.corrida_apos_min != null ? { corrida_apos_min: base.corrida_apos_min } : {}),
      ...(duracao2 ? { [duracaoTipo2]: Number(duracao2) } : {}),
      ...(paradas2 ? { paradas: Number(paradas2) } : {}),
    } as Configuracoes;
  };
  const copiarDaCorrida1 = () => {
    setPista2(pista);
    setQualy2(qualy);
    setDuracaoTipo2(duracaoTipo);
    setDuracao2(duracao);
    setParadas2(paradas);
  };
  const carroFinal = tipo === 'amistosa' && !categoriaFinal ? carro.trim() || null : null;
  // Competitiva: BoP sempre ligado, menos para o administrador, que pode desligar (seção 43).
  const bopFinal = multi || (tipo === 'competitiva' && !admin) ? true : bop;

  // Lobbies salvos (seção 37): "Usar modelo" no topo e "Salvar como modelo" no fim. Só na criação.
  const podeSalvar = usePodeSalvarLobby() && !editando;
  const [salvos, setSalvos] = useState<{ lista: LobbySalvo[]; limite: number | null }>({ lista: [], limite: null });
  const [salvosProntos, setSalvosProntos] = useState(false);
  // Moldes que o líder dividiu com os moderadores (seção 37.9): só usar.
  const [salvosDoPaddock, setSalvosDoPaddock] = useState<LobbySalvoDoPaddock[]>([]);
  const recarregarSalvos = () => { carregarLobbiesSalvos().then(setSalvos).catch(() => {}).finally(() => setSalvosProntos(true)); };
  useEffect(() => {
    if (!podeSalvar) return;
    recarregarSalvos();
    carregarLobbiesSalvosDoPaddock().then(setSalvosDoPaddock).catch(() => {});
  }, [podeSalvar]);
  // Preenche o formulário com o modelo; data, horário do lobby e código da sala ficam como estão.
  const usarModelo = (m: LobbySalvo) => {
    const c = m.configuracoes ?? {};
    const comp = m.tipo === 'competitiva' && (parametros.moduloPi || ehAdministrador(piloto));
    setTipo(comp ? 'competitiva' : 'amistosa');
    setNome(m.nome_lobby);
    setPista(m.pista);
    if (comp) setCategoria(m.categoria ?? (admin ? '' : 'Gr.3'));
    else setCategoriaAmistosa(m.categoria ?? '');
    setCarro(m.carro ?? '');
    setBop(m.bop);
    setSoRua(c.so_carros_rua ?? false);
    setPermitidosCarros((carrosDaCategoria(m.categoria) ? c.carros_permitidos : null) ?? carrosDaCategoria('Gr.3') ?? []);
    setModelosTexto((!carrosDaCategoria(m.categoria) ? c.carros_permitidos ?? [] : []).join('\n'));
    setTextoClasse(textosDasClasses(c));
    setPpMaximo(c.pp_maximo != null ? String(c.pp_maximo) : '');
    setCarroLivre(textosDoCarroLivre(c.carro_livre));
    setSugestoesTexto((c.carro_livre?.sugestoes ?? []).join('\n'));
    setFormato(podeCriarTime ? m.formato_time ?? '' : '');
    setVagas(m.vagas);
    setRegiao(m.regiao ?? '');
    setDiscord(c.discord ?? piloto?.discord_convite ?? '');
    setDuracaoTipo(c.minutos != null && c.voltas == null ? 'minutos' : 'voltas');
    setDuracao(String(c.voltas ?? c.minutos ?? ''));
    setQualy(c.qualificacao_min != null ? String(c.qualificacao_min) : '');
    setPneus(c.pneus_permitidos ?? []);
    setObrigatorios(c.pneus_obrigatorios ?? []);
    setParadas(c.paradas != null ? String(c.paradas) : '');
    setTrocaComposto(c.troca_composto == null ? '' : c.troca_composto ? 'sim' : 'nao');
    setDesgaste(c.desgaste ?? '');
    setCombustivel(c.combustivel ?? '');
    setReabastecimento(c.reabastecimento ?? '');
    setUltrapassagem(c.ultrapassagem ?? '');
    setClima(c.clima ?? '');
    setDano(c.dano ?? '');
    setFantasma(c.fantasma == null ? '' : c.fantasma ? 'sim' : 'nao');
    setGridInvertido(c.grid_invertido == null ? '' : c.grid_invertido ? 'sim' : 'nao');
    setFast(!!c.fast_lobby);
    setMulticlasseMarcado(!!c.multiclasse && podeMulticlasse);
    setRegrasTexto((c.regras_host ?? []).filter((r) => !(c.multiclasse && r === REGRA_VGT)).join('\n'));
    if (horaLobby) setHoraCorrida(somarMinutos(horaLobby, c.corrida_apos_min ?? CORRIDA_APOS_PADRAO_MIN));
    // Paddock em que não posso mais criar fica sem paddock (ondeValido).
    setPrivado(!!m.paddock_id);
    setOnde(m.paddock_id ?? '');
    setExclusivo(!!c.exclusivo);
    setAberta('horario');
  };
  // O que falta para salvar como modelo: o mesmo do lobby, menos o horário.
  const faltasModelo = faltas.filter((f) => f.etapa !== 'horario');
  const travaModelo = faltasModelo.length ? `Para salvar, falta: ${faltasModelo.map((f) => f.nome).join(', ')}.`
    : erroRegras ?? null;
  const salvarComoModelo = async (nomeModelo: string) => {
    const lobby: DadosDoLobby = {
      p_nome: nome.trim(),
      p_pista: pista.trim(),
      p_tipo: tipo,
      p_vagas: vagas,
      p_categoria: categoriaFinal,
      p_carro: carroFinal,
      p_bop: bopFinal,
      p_regiao: regiao || null,
      p_configuracoes: montarConfiguracoes(),
      ...(ondeValido ? { p_paddock: ondeValido } : {}),
      ...(formatoValido ? { p_formato_time: formatoValido } : {}),
    };
    await salvarLobby(nomeModelo, lobby);
    recarregarSalvos();
  };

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
        p_lobby: editando.id,
        p_nome: nome.trim(),
        p_pista: pista.trim(),
        p_vagas: vagas,
        p_categoria: categoriaFinal,
        p_carro: carroFinal,
        p_bop: bopFinal,
        p_regiao: regiao || null,
        p_configuracoes: configuracoes,
      }));
      if (ok) navegar(`/lobby/${editando.id}`, { replace: true });
      return;
    }
    let criado = '';
    if (estruturado) {
      // Lobby estruturado (seção 61): devolve a Corrida 1.
      const okBloco = await executar(async () => {
        criado = await rpc<string>('criar_lobby_estruturado', {
          p_nome: nome.trim(),
          p_tipo: tipo,
          p_vagas: vagas,
          p_horario_largada: deCampoDataHora(horario),
          p_pista1: pista.trim(),
          p_cfg1: configuracoes,
          p_pista2: pista2.trim(),
          p_cfg2: montarConfiguracoes2(),
          p_categoria: categoriaFinal,
          p_carro: carroFinal,
          p_bop: bopFinal,
          p_regiao: regiao || null,
          p_codigo_sala: codigo.trim() || null,
          ...(ondeValido ? { p_paddock: ondeValido } : {}),
          p_intervalo_min: Number(intervalo),
          p_grid_invertido: gridInvertido2,
        });
      });
      if (okBloco) navegar(`/lobby/${criado}`, { replace: true });
      return;
    }
    const ok = await executar(async () => {
      criado = await rpc<string>('criar_lobby', {
        p_nome: nome.trim(),
        p_pista: pista.trim(),
        p_tipo: tipo,
        p_vagas: vagas,
        p_horario_largada: deCampoDataHora(horario),
        p_categoria: categoriaFinal,
        p_carro: carroFinal,
        p_bop: bopFinal,
        p_regiao: regiao || null,
        p_configuracoes: configuracoes,
        p_codigo_sala: codigo.trim() || null,
        ...(ondeValido ? { p_paddock: ondeValido } : {}),
        ...(formatoValido ? { p_formato_time: formatoValido } : {}),
      });
    });
    if (!ok) return;
    // Multiclasse: o host começa na Gr.3; se escolheu a Gr.1, troca agora (o grid ainda está vazio).
    if (multi && classeHost === 'Gr.1') await executar(() => rpc('trocar_classe', { p_lobby: criado, p_classe: 'Gr.1' }));
    navegar(`/lobby/${criado}`, { replace: true });
  }

  // Prévia ao vivo: o mesmo cartão da tela Lobbies, com o que está preenchido.
  const horarioPrevia = editando ? editando.horario_largada : horario && !Number.isNaN(new Date(horario).getTime()) ? deCampoDataHora(horario) : '';
  const previa = {
    ...(editando ?? {}),
    id: editando?.id ?? 'novo',
    nome, pista: pista.trim(), tipo, vagas,
    formato_time: formatoValido,
    categoria: categoriaFinal,
    carro: !competitiva && !categoriaFinal ? carro.trim() || null : null,
    regiao: regiao || null,
    horario_largada: horarioPrevia,
    configuracoes: {
      ...(regras.length || multi ? { regras_host: multi ? [REGRA_VGT, ...regras] : regras } : {}),
      ...(!competitiva && soRua && !categoriaFinal ? { so_carros_rua: true } : {}),
      ...(multi ? { multiclasse: true } : {}),
      ...(modoOnde === 'exclusivo' ? { exclusivo: true } : {}),
    },
    inscritos: editando?.inscritos ?? 0,
    na_fila: editando?.na_fila ?? 0,
    adiado: editando?.adiado ?? false,
    status: 'aberto',
    ...(estruturado ? { estrutura_ordem: 1 } : {}),
  } as LobbyStatus;
  const paddockEscolhido = editando ? paddockDoLobby : paddocks.find((p) => p.id === ondeValido) ?? null;
  const hostPrevia: Host | undefined = editando && editando.host_id !== piloto?.id
    ? hostEditando ?? undefined
    : piloto ? { psn_id: piloto.psn_id, avatar_caminho: piloto.avatar_caminho } : undefined;

  // Resumos das etapas.
  const resumoBasico = [nome.trim(), pista.trim() && nomeCurtoDaPista(pista)].filter(Boolean).join(' · ') || 'falta preencher';
  const resumoListaCarros = (listaCategoria ? ` · ${todosCarros ? 'todos os carros' : `${permitidosValidos.length} carros`}`
    : modelos.length ? ` · ${modelos.length} ${modelos.length === 1 ? 'modelo' : 'modelos'}` : '')
    + (ppNumero !== null ? ` · PP até ${ppMaximo.trim()}` : '');
  const resumoCarros = multi ? `Multiclasse Gr.3 + Gr.1 · ${vagas / 2} + ${vagas / 2} · BoP ligado${porClasse ? ` · modelos: ${CLASSES.map((c) => `${modelosClasse[c].length || 'qualquer'} ${c}`).join(' + ')}` : ''}` : competitiva ? `${categoria || 'Carro livre'} · BoP ${bopFinal ? 'ligado' : 'desligado'}${comCarroLivre && conferidoCarroLivre.valor ? ` · ${textoCarroLivre(conferidoCarroLivre.valor)}` : ''}${resumoListaCarros}`
    : categoriaFinal ? `${categoriaFinal}${bop ? ' · BoP' : ''}${resumoListaCarros}`
      : `${carro.trim() || 'Livre'}${bop ? ' · BoP' : ''}${soRua ? ' · rua' : ''}${resumoListaCarros}`;
  const dataResumo = editando ? formatarDataHora(editando.horario_largada) : `${diaMes(data)} ${horaLobby}`;
  const resumoHorario = `${dataResumo} · ${vagas} vagas${multi ? ` (${vagas / 2} por classe)` : ''}`;
  const resumoCorrida = [
    qualy && `quali ${qualy} min`,
    duracao && `${duracao} ${duracaoTipo === 'voltas' ? 'voltas' : 'min'}`,
    paradas !== '' && (paradas === '0' ? 'sem parada' : textoParadas(Number(paradas))),
    trocaComposto && (trocaComposto === 'sim' ? 'troca de composto' : 'sem troca de composto'),
    permitidosEmOrdem.length ? permitidosEmOrdem.map((k) => nomePneu(k) + (obrigatoriosValidos.includes(k) ? '*' : '')).join(', ') : competitiva ? 'sem pneus' : '',
  ].filter(Boolean).join(' · ') || 'não informado';
  const resumoAjustes = [desgaste && `desgaste ${desgaste}`, combustivel && `comb. ${combustivel}`, clima, dano && `dano ${dano.toLowerCase()}`,
    fantasma && (fantasma === 'sim' ? 'com fantasma' : 'sem fantasma'),
    gridInvertido && (gridInvertido === 'sim' ? 'grid invertido' : 'grid normal')]
    .filter(Boolean).join(' · ') || 'não informado';
  const resumoExtras = [regras.length && `${regras.length} regra${regras.length > 1 ? 's' : ''}`, regiao, codigo.trim() && 'código ok', discordFinal && 'Discord']
    .filter(Boolean).join(' · ') || 'nada informado';
  const resumoCorrida2 = [
    pista2.trim() && nomeCurtoDaPista(pista2),
    qualy2 && `quali ${qualy2} min`,
    duracao2 && `${duracao2} ${duracaoTipo2 === 'voltas' ? 'voltas' : 'min'}`,
    paradas2 !== '' && (paradas2 === '0' ? 'sem parada' : textoParadas(Number(paradas2))),
    intervalo !== '' && `${intervalo} min depois da 1`,
  ].filter(Boolean).join(' · ') || 'falta preencher';
  const alternarEtapa = (id: IdEtapa) => setAberta((atual) => (atual === id ? null : id));

  const pronto = editando
    ? `${competitiva ? 'Competitiva' : 'Amistosa'}${formatoValido ? ' em dupla' : ''}${multi ? ' multiclasse' : ''} · ${formatarDataHora(editando.horario_largada)} · ${vagas} vagas`
    : `${estruturado ? '2 corridas · ' : ''}${competitiva ? 'Competitiva' : 'Amistosa'}${formatoValido ? ' em dupla' : ''}${multi ? ' multiclasse' : ''} · ${diaMes(data)} às ${horaLobby} · ${vagas} vagas`;
  const mostrarTipo = !!editando || parametros.moduloPi || ehAdministrador(piloto);

  return (
    <form className="cl" onSubmit={enviar} noValidate>
      <h1>{editando ? 'Editar lobby' : 'Criar lobby'}</h1>
      {topo}
      {editando && (
        <p className="fraco pequeno">
          Dá para mudar até o início do lobby. Grid e fila recebem um aviso com o que mudou; as presenças confirmadas continuam valendo.
        </p>
      )}

      {/* 1 · Onde (seção 60.6, nota de tela de 23/10): a primeira decisão, em cartões grandes e na cor da escolha. */}
      {mostrarOnde && (
        <section className="cl-onde-bloco" aria-label={editando ? 'Onde é o lobby (não muda)' : 'Onde vai ser o lobby'}>
          <span className="cl-rotulo">1 · Onde vai ser o lobby?</span>
          <div className="cl-onde-cartoes" role="group" aria-label="Público ou privado">
            <button type="button" className="cl-onde-op publico" aria-pressed={modoOnde === 'publico'}
              disabled={!!editando && modoOnde !== 'publico'}
              onClick={() => { if (editando) return; setPrivado(false); setOnde(''); setExclusivo(false); }}>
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
                <button key={p.id} type="button" className="cl-pad" aria-pressed={ondeValido === p.id}
                  onClick={() => { setOnde(p.id); if (!p.lider) setExclusivo(false); }}>
                  <Escudo caminho={p.escudo_caminho ?? null} sigla={p.sigla} tamanho={28} />
                  <span>{p.nome}</span>
                </button>
              ))}

              {/* Quem pode correr (seção 60.2): só o líder do paddock escolhe o exclusivo. Na edição, travado. */}
              {(editando || podeExclusivo) && (
                <div className="cl-quem" role="group" aria-label={editando ? 'Quem pode correr (não muda)' : 'Quem pode correr'}>
                  <span>Quem pode correr? <small>(só o líder escolhe)</small></span>
                  <div className="cl-quem-ops">
                    <button type="button" className="cl-quem-op todos" aria-pressed={modoOnde === 'privado'}
                      disabled={!!editando && modoOnde !== 'privado'} onClick={() => { if (!editando) setExclusivo(false); }}>
                      🔒 Todos os membros<small>Lobby privado do paddock</small>
                    </button>
                    <button type="button" className="cl-quem-op apoiadores" aria-pressed={modoOnde === 'exclusivo'}
                      disabled={!!editando && modoOnde !== 'exclusivo'} onClick={() => { if (!editando) setExclusivo(true); }}>
                      ★ Só apoiadores<small>Lobby exclusivo</small>
                    </button>
                  </div>
                </div>
              )}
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

      {podeSalvar && (salvos.lista.length > 0 || salvosDoPaddock.length > 0) && (
        <ListaLobbiesSalvos lista={salvos.lista} doPaddock={salvosDoPaddock} limite={salvos.limite} onUsar={usarModelo}
          onMudou={recarregarSalvos} aberta={pedeModelos} />
      )}
      {podeSalvar && pedeModelos && salvosProntos && salvos.lista.length === 0 && salvosDoPaddock.length === 0 && (
        <p className="aviso">Você ainda não tem lobby salvo. Monte o lobby abaixo e toque em “Salvar como modelo” para criar de novo com 2 toques.</p>
      )}

      {/* Sem o módulo PI, só o administrador escolhe (competitiva de teste, sem PI). Na edição, travado. */}
      {mostrarTipo && mostrarOnde && <span className="cl-rotulo">2 · Tipo</span>}
      {mostrarTipo && (
        <div className="rk-abas cl-abas" role="group" aria-label={editando ? 'Tipo (não muda)' : 'Tipo'}>
          <button type="button" aria-pressed={competitiva} disabled={!!editando && !competitiva}
            onClick={() => !editando && setTipo('competitiva')}>
            <span className="aba">Competitiva<small>Vale PI · Gr. + BoP · mín. 6</small></span>
          </button>
          <button type="button" aria-pressed={!competitiva} disabled={!!editando && competitiva}
            onClick={() => !editando && setTipo('amistosa')}>
            <span className="aba">Amistosa<small>Não mexe no PI · livre</small></span>
          </button>
        </div>
      )}
      {!editando && !parametros.moduloPi && ehAdministrador(piloto) && (
        <p className="aviso-admin">
          Visível só para você: com o módulo PI desligado, a competitiva segue as regras (print obrigatório, contestação), mas não mexe no PI de ninguém.
        </p>
      )}

      {/* Saldo da cota (seções 29.2b e 60.6): a do dia só no público; a da semana soma os dois. */}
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
          <span>{FORMATOS.find((f) => f.valor === formato)?.explicacao}{formato && (competitiva
            ? ' O PI é individual, cada um pela própria posição; a dupla soma os pontos no placar do lobby.'
            : ' Não vale PI; o resultado soma os pontos de cada dupla.')}</span>
        </div>
      )}

      {podeEstruturado && (
        <div className="cl-onde" role="group" aria-label="Corridas">
          <span>Corridas:</span>
          <button type="button" className="cl-chip" aria-pressed={!estruturado} onClick={() => setEstruturadoMarcado(false)}>1 corrida</button>
          <button type="button" className="cl-chip" aria-pressed={estruturado}
            onClick={() => { setEstruturadoMarcado(true); setAberta('corrida2'); }}>2 corridas em sequência</button>
          <span>{estruturado
            ? 'Lobby estruturado: quem entra fica nas 2 corridas; a Corrida 2 começa logo depois do fim estimado da 1. Sem dupla e sem multiclasse.'
            : 'Um lobby, uma corrida.'}</span>
        </div>
      )}

      <OpcaoFastLobby marcado={fast} onMudar={setFast} competitiva={competitiva} />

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
              placeholder="Ex.: Gr.3 de quinta" aria-invalid={nome.length > 0 && nome.trim().length < 3} />
            <small>De 3 a 60 caracteres.</small>
          </label>
          <div className="campo">
            <span className="rotulo-campo">Pista</span>
            <EscolherPista id="pista" jogo="gt7" valor={pista} onEscolher={setPista} rapidas={rapidas} />
          </div>
        </Etapa>

        <Etapa id="carros" titulo="Carros" sub={competitiva ? 'Categoria e BoP' : 'Carro, BoP e tipo'} resumo={resumoCarros}
          estado={estados.carros} aberta={aberta === 'carros'} onAlternar={alternarEtapa}>
          {mostrarMulticlasse && (
            <label className="opcao">
              <input type="checkbox" checked={multi} disabled={!!editando} onChange={(e) => marcarMulticlasse(e.target.checked)} />
              {' '}Multiclasse: Gr.3 + Gr.1 na mesma sala
            </label>
          )}
          {multi ? (
            <>
              <div className="cl-duas">
                <div className="campo">
                  <span>Classes</span>
                  <p className="cl-fixo">Gr.3 e Gr.1 · BoP sempre ligado</p>
                </div>
                {!editando && (
                  <label className="campo">
                    <span>Sua classe</span>
                    <select value={classeHost} onChange={(e) => setClasseHost(e.target.value as Classe)}>
                      <option value="Gr.3">Gr.3</option>
                      <option value="Gr.1">Gr.1</option>
                    </select>
                  </label>
                )}
              </div>
              <small className="muito-fraco">
                Metade das vagas para cada classe; quem entra escolhe a sua. Dois vencedores e duas poles, um de cada classe.
                {competitiva && ' Na competitiva, o PI é calculado dentro de cada classe.'} A regra "{REGRA_VGT}" vem sempre.
              </small>
              {CLASSES.map((c) => (
                <label key={c} className="campo">
                  <span>Modelos {c} <small>(opcional)</small></span>
                  <textarea id={idModelosClasse(c)} value={textoClasse[c]} rows={3} aria-invalid={!!erroClasse[c]}
                    onChange={(e) => setTextoClasse((atual) => ({ ...atual, [c]: e.target.value }))}
                    placeholder={c === 'Gr.3' ? "Um modelo por linha. Ex.:\nPorsche 911 RSR (991) '17\nBMW M6 GT3 Endurance Model '16" : "Um modelo por linha. Ex.:\nPorsche 919 Hybrid '16\nToyota TS050 - Hybrid '16"} />
                  {erroClasse[c]
                    ? <small className="erro-campo">{erroClasse[c]}</small>
                    : <small>Em branco, vale qualquer carro {c}{c === 'Gr.1' ? ' (menos os VGT)' : ''}.</small>}
                </label>
              ))}
            </>
          ) : competitiva ? (
            <div className="cl-duas">
              <label className="campo">
                <span>Categoria</span>
                <select value={categoria} onChange={(e) => setCategoria(e.target.value)}>
                  {(podeCarroLivre || !categoria) && <option value="">Livre (sem categoria)</option>}
                  {CATEGORIAS.map((c) => <option key={c}>{c}</option>)}
                </select>
                {admin && <small>BoP desligado e carro livre sem limites: só o administrador.</small>}
              </label>
              <div className="campo">
                <span>BoP</span>
                {admin ? (
                  <label className="opcao">
                    <input type="checkbox" checked={bop} onChange={(e) => setBop(e.target.checked)} /> BoP ligado
                  </label>
                ) : <p className="cl-fixo">Sempre ligado</p>}
              </div>
            </div>
          ) : (
            <>
              <label className="campo">
                <span>Categoria</span>
                <select value={categoriaAmistosa} disabled={etapaDeCampeonato} onChange={(e) => setCategoriaAmistosa(e.target.value)}>
                  <option value="">Livre (sem categoria)</option>
                  {CATEGORIAS.map((c) => <option key={c}>{c}</option>)}
                </select>
                {etapaDeCampeonato && <small>Etapa de campeonato: a categoria é a do campeonato.</small>}
              </label>
              {!categoriaAmistosa && (
              <label className="campo">
                <span>Carro ou marca única</span>
                <input value={carro} onChange={(e) => setCarro(e.target.value)} list="marcas" maxLength={60}
                  placeholder="Livre, ou digite a marca" />
                <datalist id="marcas">{MARCAS.map((m) => <option key={m} value={`${m} (marca única)`} />)}</datalist>
              </label>
              )}
              <label className="opcao">
                <input type="checkbox" checked={bop} disabled={etapaDeCampeonato} onChange={(e) => setBop(e.target.checked)} /> BoP ligado
              </label>
              {!categoriaAmistosa && (
                <label className="opcao">
                  <input type="checkbox" checked={soRua} onChange={(e) => setSoRua(e.target.checked)} /> Só carros de rua
                </label>
              )}
            </>
          )}
          {comCarroLivre && (
            <LimitesCarroLivre textos={carroLivre} onMudar={setCarroLivre} erro={erroCarroLivre} opcional={admin}
              sugestoes={sugestoesTexto} onSugestoes={setSugestoesTexto} />
          )}
          {listaCategoria && !multi && (
            <CarrosPermitidos lista={listaCategoria} marcados={permitidosValidos} onMudar={setPermitidosCarros} />
          )}
          {digitaModelos && (
            <label className="campo">
              <span>Modelos permitidos</span>
              <textarea id="modelos-permitidos" value={modelosTexto} onChange={(e) => setModelosTexto(e.target.value)} rows={3}
                aria-invalid={!!erroModelos} placeholder={"Um modelo por linha. Ex.:\nPorsche Cayman GT4 Clubsport '16\nMcLaren 650S Gr.4"} />
              {erroModelos
                ? <small className="erro-campo">{erroModelos}</small>
                : <small>Opcional. Em branco, vale qualquer carro{categoriaFinal ? ' da categoria' : ''}. Na corrida em dupla, cada dupla escolhe entre estes.</small>}
            </label>
          )}
          {!competitiva && (
            <label className="campo">
              <span>PP máximo</span>
              <input id="pp-maximo" type="number" inputMode="numeric" min={PP_MINIMO} max={PP_MAXIMO} step={1} value={ppMaximo}
                onChange={(e) => setPpMaximo(e.target.value)} aria-invalid={!!erroPp} placeholder="Sem limite" />
              {erroPp
                ? <small className="erro-campo">{erroPp}</small>
                : <small>Opcional. Quem correr com o carro acima do limite é desclassificado (DSQ) no resultado.</small>}
            </label>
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
                <input id="hora-corrida" type="time" value={horaCorrida} onChange={(e) => setHoraCorrida(e.target.value)}
                  aria-invalid={!!erroCorrida} />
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
                  <input id="hora-lobby" type="time" value={horaLobby} onChange={(e) => mudarHoraLobby(e.target.value)}
                    aria-invalid={noPassado} />
                </label>
                <label className="campo">
                  <span>Início da corrida</span>
                  <input id="hora-corrida" type="time" value={horaCorrida} onChange={(e) => setHoraCorrida(e.target.value)}
                    aria-invalid={!!erroCorrida} />
                </label>
              </div>
            </>
          )}
          {noPassado ? <small className="erro-campo">O início do lobby precisa ser no futuro.</small>
            : erroCorrida ? <small className="erro-campo">{erroCorrida}</small>
            : editando ? <small className="muito-fraco">Para mudar o início do lobby, use "Adiar" em Gerenciar lobby.</small>
            : <small className="muito-fraco">O início do lobby é a hora de entrar na sala: os prazos (confirmação, código) contam dele. O início da corrida é só informativo.</small>}
          <div className="campo">
            <span id="rotulo-vagas">Vagas</span>
            <div className="cl-passo" role="group" aria-labelledby="rotulo-vagas">
              <button type="button" aria-label="Menos uma vaga" disabled={vagas <= vagasMin} onClick={() => setVagas((v) => Math.max(vagasMin, v - passoVagas))}>−</button>
              <output aria-live="polite">{vagas}</output>
              <button type="button" aria-label="Mais uma vaga" disabled={vagas + passoVagas > 16} onClick={() => setVagas((v) => Math.min(16, v + passoVagas))}>+</button>
            </div>
            {multi && <small>Multiclasse: {vagas / 2} vagas na Gr.3 e {vagas / 2} na Gr.1, cada classe com a sua fila.</small>}
            {editando && <small>Só dá para aumentar: hoje são {editando.vagas}. As vagas a mais puxam a fila na hora.</small>}
          </div>
        </Etapa>

        <Etapa id="corrida" titulo="Corrida" sub={competitiva ? 'Qualificação, duração, paradas e pneus' : 'Qualificação, duração, paradas e pneus (opcional)'}
          resumo={resumoCorrida} estado={estados.corrida} aberta={aberta === 'corrida'} onAlternar={alternarEtapa}>
          <div className="campo">
            <label htmlFor="qualificacao"><span>Tempo de qualificação{!qualyObrigatoria && <small> (opcional)</small>}</span></label>
            <div className="cl-duas">
              <input id="qualificacao" type="number" min={1} max={QUALIFICACAO_MAX_MIN} value={qualy} onChange={(e) => setQualy(e.target.value)}
                placeholder="Ex.: 10" aria-invalid={!!erroQualy} />
              <span className="cl-unidade">minutos</span>
            </div>
            {erroQualy ? <small className="erro-campo">{erroQualy}</small>
              : qualyObrigatoria && <small className={!qualy ? 'cl-falta' : undefined}>Obrigatório na competitiva: com ele, o site estima até que horas o lobby vai e não deixa o piloto entrar em dois lobbies no mesmo horário.</small>}
          </div>
          <div className="campo">
            <label htmlFor="duracao"><span>Duração <small>(opcional)</small></span></label>
            <div className="cl-duas">
              <input id="duracao" type="number" min={1} max={999} value={duracao} onChange={(e) => setDuracao(e.target.value)} placeholder="Ex.: 12" />
              <div className="segmentos cl-seg" role="group" aria-label="Duração em">
                <button type="button" aria-pressed={duracaoTipo === 'voltas'} onClick={() => setDuracaoTipo('voltas')}>Voltas</button>
                <button type="button" aria-pressed={duracaoTipo === 'minutos'} onClick={() => setDuracaoTipo('minutos')}>Minutos</button>
              </div>
            </div>
          </div>
          <div className="campo">
            <span id="rotulo-paradas">Parada obrigatória nos boxes{!competitiva && <small> (opcional)</small>}</span>
            <div className="cl-chips" role="group" aria-labelledby="rotulo-paradas" id="paradas" tabIndex={-1}>
              {Array.from({ length: paradasMax + 1 }, (_, n) => (
                <button key={n} type="button" className="cl-chip" aria-pressed={paradas === String(n)}
                  onClick={() => setParadas((atual) => (atual === String(n) ? '' : String(n)))}>
                  {n === 0 ? 'Sem parada' : textoParadas(n)}
                </button>
              ))}
            </div>
            {competitiva && <small className={paradas === '' ? 'cl-falta' : undefined}>Obrigatório escolher na competitiva.</small>}
          </div>
          <div className="campo">
            <span id="rotulo-pneus">Pneus</span>
            <div className="cl-pneus" role="group" aria-labelledby="rotulo-pneus" id="pneus" tabIndex={-1}>
              {gruposPneus.map(({ grupo, tipos }) => (
                <div key={grupo} className="cl-pneus-linha">
                  <span>{grupo}</span>
                  {tipos.map((t) => {
                    const chave = `${grupo}|${t}`;
                    const estado = !pneus.includes(chave) ? 'fora' : obrigatorios.includes(chave) ? 'obrigatório' : 'pode';
                    return (
                      <button key={chave} type="button" className={`cl-pneu ${estado === 'pode' ? 'perm' : estado === 'obrigatório' ? 'obrig' : ''}`}
                        aria-label={`${grupo} ${t}: ${estado === 'pode' ? 'pode usar' : estado === 'obrigatório' ? 'obrigatório usar' : 'fora'}`}
                        onClick={() => alternarPneu(chave)}>
                        {t}<small aria-hidden>{estado === 'obrigatório' ? 'obrig.' : estado}</small>
                      </button>
                    );
                  })}
                </div>
              ))}
            </div>
            <div className="cl-legenda" aria-hidden>
              <span><i />fora</span><span><i className="perm" />pode usar</span><span><i className="obrig" />obrigatório usar</span>
            </div>
            <small className={competitiva && !pneusValidos.length ? 'cl-falta' : undefined}>
              Toque para alternar. {competitiva ? 'Na competitiva, só pneus de Corrida e pelo menos um.' : 'Opcional na amistosa.'}{' '}
              Intermediário e chuva forte estão sempre liberados.
            </small>
          </div>
          <div className="campo">
            <span id="rotulo-troca-composto">Trocar de composto <small>(opcional)</small></span>
            <div className="cl-chips" role="group" aria-labelledby="rotulo-troca-composto">
              {([['sim', 'Sim'], ['nao', 'Não']] as const).map(([valor, texto]) => (
                <button key={valor} type="button" className="cl-chip" aria-pressed={trocaComposto === valor}
                  onClick={() => setTrocaComposto((atual) => (atual === valor ? '' : valor))}>
                  {texto}
                </button>
              ))}
            </div>
            <small>Sim: cada piloto tem de usar pelo menos dois compostos na corrida. Toque de novo para não informar.</small>
          </div>
        </Etapa>

        {estruturado && (
          <Etapa id="corrida2" titulo="Corrida 2" sub="Pista, qualificação, duração, paradas e intervalo" resumo={resumoCorrida2}
            estado={estados.corrida2} aberta={aberta === 'corrida2'} onAlternar={alternarEtapa}>
            <p className="fraco pequeno">
              Carros, pneus, especificações da pista, regras, vagas e código da sala são os mesmos da Corrida 1.{' '}
              <button type="button" className="link-botao" onClick={copiarDaCorrida1}>Copiar da Corrida 1</button>
            </p>
            <div className="campo">
              <span className="rotulo-campo">Pista da Corrida 2</span>
              <EscolherPista id="pista2" jogo="gt7" valor={pista2} onEscolher={setPista2}
                rapidas={[...new Set([pista.trim(), ...rapidas].filter(Boolean))].slice(0, PISTAS_RAPIDAS + 1)} />
            </div>
            <div className="campo">
              <label htmlFor="qualificacao2"><span>Tempo de qualificação{!qualyObrigatoria && <small> (opcional)</small>}</span></label>
              <div className="cl-duas">
                <input id="qualificacao2" type="number" min={1} max={QUALIFICACAO_MAX_MIN} value={qualy2} onChange={(e) => setQualy2(e.target.value)}
                  placeholder="Ex.: 10" aria-invalid={!!erroQualy2} />
                <span className="cl-unidade">minutos</span>
              </div>
              {erroQualy2 && <small className="erro-campo">{erroQualy2}</small>}
            </div>
            <div className="campo">
              <label htmlFor="duracao2"><span>Duração <small>(opcional)</small></span></label>
              <div className="cl-duas">
                <input id="duracao2" type="number" min={1} max={999} value={duracao2} onChange={(e) => setDuracao2(e.target.value)} placeholder="Ex.: 12" />
                <div className="segmentos cl-seg" role="group" aria-label="Duração da Corrida 2 em">
                  <button type="button" aria-pressed={duracaoTipo2 === 'voltas'} onClick={() => setDuracaoTipo2('voltas')}>Voltas</button>
                  <button type="button" aria-pressed={duracaoTipo2 === 'minutos'} onClick={() => setDuracaoTipo2('minutos')}>Minutos</button>
                </div>
              </div>
            </div>
            <div className="campo">
              <span id="rotulo-paradas2">Parada obrigatória nos boxes{!competitiva && <small> (opcional)</small>}</span>
              <div className="cl-chips" role="group" aria-labelledby="rotulo-paradas2" id="paradas2" tabIndex={-1}>
                {Array.from({ length: paradasMax + 1 }, (_, n) => (
                  <button key={n} type="button" className="cl-chip" aria-pressed={paradas2 === String(n)}
                    onClick={() => setParadas2((atual) => (atual === String(n) ? '' : String(n)))}>
                    {n === 0 ? 'Sem parada' : textoParadas(n)}
                  </button>
                ))}
              </div>
              {competitiva && <small className={paradas2 === '' ? 'cl-falta' : undefined}>Obrigatório escolher na competitiva.</small>}
            </div>
            <div className="campo">
              <label htmlFor="intervalo"><span>Intervalo entre as corridas</span></label>
              <div className="cl-duas">
                <input id="intervalo" type="number" min={0} max={60} value={intervalo} onChange={(e) => setIntervalo(e.target.value)}
                  aria-invalid={!!erroIntervalo} />
                <span className="cl-unidade">minutos</span>
              </div>
              {erroIntervalo ? <small className="erro-campo">{erroIntervalo}</small>
                : <small>A Corrida 2 começa no fim estimado da Corrida 1 mais o intervalo; o horário certo aparece depois de criar.</small>}
            </div>
            <label className="opcao">
              <input type="checkbox" checked={gridInvertido2} onChange={(e) => setGridInvertido2(e.target.checked)} /> Corrida 2 com o grid invertido da Corrida 1
            </label>
          </Etapa>
        )}

        <Etapa id="ajustes" titulo="Especificações da pista" sub="Opcional · desgaste, combustível, clima, dano, fantasma e grid" resumo={resumoAjustes}
          estado={estados.ajustes} aberta={aberta === 'ajustes'} onAlternar={alternarEtapa}>
          <div className="cl-duas">
            <label className="campo">
              <span>Desgaste de pneus</span>
              <select value={desgaste} onChange={(e) => setDesgaste(e.target.value)}>
                <option value="">Não informar</option>
                {MULTIPLICADORES.map((m) => <option key={m}>{m}</option>)}
              </select>
            </label>
            <label className="campo">
              <span>Consumo de combustível</span>
              <select value={combustivel} onChange={(e) => setCombustivel(e.target.value)}>
                <option value="">Não informar</option>
                {MULTIPLICADORES.map((m) => <option key={m}>{m}</option>)}
              </select>
            </label>
            <label className="campo">
              <span>Reabastecimento</span>
              <input value={reabastecimento} onChange={(e) => setReabastecimento(e.target.value)} maxLength={20} placeholder="Ex.: 1 L/s" />
            </label>
            <label className="campo">
              <span>Ultrapassagem</span>
              <input value={ultrapassagem} onChange={(e) => setUltrapassagem(e.target.value)} maxLength={20} placeholder="Ex.: Fraco" />
            </label>
          </div>
          <small className="muito-fraco cl-junto">
            Reabastecimento é a velocidade de reabastecer; ultrapassagem é o multiplicador do Sistema de Ultrapassagem. Escreva como aparece no GT7.
          </small>
          <div className="cl-duas">
            <label className="campo">
              <span>Clima</span>
              <select value={clima} onChange={(e) => setClima(e.target.value)}>
                <option value="">Não informar</option>
                {CLIMA.map((c) => <option key={c}>{c}</option>)}
              </select>
            </label>
            <label className="campo">
              <span>Dano</span>
              <select value={dano} onChange={(e) => setDano(e.target.value)}>
                <option value="">Não informar</option>
                {DANO.map((c) => <option key={c}>{c}</option>)}
              </select>
            </label>
            <label className="campo">
              <span>Fantasma</span>
              <select value={fantasma} onChange={(e) => setFantasma(e.target.value)}>
                <option value="">Não informar</option>
                <option value="sim">Com fantasma</option>
                <option value="nao">Sem fantasma</option>
              </select>
            </label>
            <label className="campo">
              <span>Grid invertido</span>
              <select value={gridInvertido} onChange={(e) => setGridInvertido(e.target.value)}>
                <option value="">Não informar</option>
                <option value="sim">Grid invertido</option>
                <option value="nao">Grid normal</option>
              </select>
            </label>
          </div>
          <small className="muito-fraco cl-junto">
            Com fantasma, os carros atravessam uns aos outros (sem colisão entre pilotos). Com o grid invertido, o mais rápido da classificação larga em último.
          </small>
        </Etapa>

        <Etapa id="extras" titulo="Regras, região, código e Discord" sub="Opcional" resumo={resumoExtras} estado={estados.extras}
          aberta={aberta === 'extras'} onAlternar={alternarEtapa}>
          {multi && <p className="cl-fixo">⚠ {REGRA_VGT} <small className="muito-fraco">(sempre, no multiclasse)</small></p>}
          <label className="campo">
            <span>{multi ? 'Outras regras do host' : 'Regras do host'}</span>
            <textarea id="regras-host" value={regrasTexto} onChange={(e) => setRegrasTexto(e.target.value)} rows={3}
              className="regras-host-campo" aria-invalid={!!erroRegras}
              placeholder={'Uma regra por linha. Ex.:\nProibido o Porsche 911 RSR\nSem cortar a chicane da reta'} />
            {erroRegras
              ? <small className="erro-campo">{erroRegras}</small>
              : <small>Uma por linha, até {limiteRegras} regras de {limiteCaracteres} caracteres. Aparecem em destaque no lobby; quebrar uma pode dar DSQ.</small>}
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
              <span>Código da sala</span>
              <input value={codigo} onChange={(e) => setCodigo(e.target.value)} maxLength={6} placeholder="Pode informar depois" />
              <small>Obrigatório até {parametros.confirmacaoMinAntes} min antes do início do lobby. Só o grid vê.</small>
            </label>
          )}
        </Etapa>
      </div>

      {podeSalvar && (
        <SalvarModelo rotulo="Salvar como modelo" sugestao={nome} travado={travaModelo} onSalvar={salvarComoModelo} />
      )}
      {erro && <Erro>{erro}</Erro>}
      {editando && <Link to={`/lobby/${editando.id}`} className="link-botao cl-voltar">Voltar sem salvar</Link>}
      <div className="barra-acao cl-barra">
        {mostrarOnde && (
          <span className={`cl-chip-onde ${modoOnde}`}>
            {rotuloOnde(modoOnde, paddockEscolhido?.sigla)} · {competitiva ? 'COMPETITIVA' : 'AMISTOSA'}
          </span>
        )}
        <button className={`botao largo${faltas.length || travaPlano ? ' cl-travado' : ''}`} disabled={enviando}
          aria-disabled={faltas.length > 0 || !!travaPlano} aria-describedby="cl-barra-texto">
          {editando ? (enviando ? 'Salvando…' : 'Salvar alterações') : (enviando ? 'Criando…' : mostrarOnde ? botaoOnde(modoOnde) : 'Criar lobby')}
        </button>
        <small id="cl-barra-texto">
          {travaPlano ? <b>{travaPlano}</b> : faltas.length ? <>Falta: <b>{faltas.map((f) => f.nome).join(', ')}</b></> : pronto}
        </small>
      </div>
    </form>
  );
}

/** Modelos digitados (seção 41): no máximo 100, cada um com até 80 caracteres. */
function erroDosModelos(modelos: string[]): string | null {
  return modelos.length > CARROS_PERMITIDOS_MAX ? `No máximo ${CARROS_PERMITIDOS_MAX} modelos (um por linha).`
    : modelos.some((m) => m.length > CARRO_MAX_CARACTERES) ? `Cada modelo pode ter no máximo ${CARRO_MAX_CARACTERES} caracteres.` : null;
}

/** Multiclasse (seção 55.4): texto de cada classe (um modelo por linha). */
function textosDasClasses(c: Configuracoes): Record<Classe, string> {
  return Object.fromEntries(CLASSES.map((k) => [k, (c.carros_por_classe?.[k] ?? []).join('\n')])) as Record<Classe, string>;
}

const idModelosClasse = (c: Classe) => (c === 'Gr.3' ? 'modelos-gr3' : 'modelos-gr1');

/**
 * Carros permitidos (seção 36): chips por marca, todos marcados por padrão. Recolhido para
 * não ocupar a tela; o resumo diz quantos valem.
 */
function CarrosPermitidos({ lista, marcados, onMudar }: {
  lista: string[];
  marcados: string[];
  onMudar: (carros: string[]) => void;
}) {
  const marcas = [...new Set(lista.map(marcaDoCarro))];
  const alternar = (c: string) => onMudar(marcados.includes(c)
    ? marcados.filter((x) => x !== c)
    : lista.filter((x) => x === c || marcados.includes(x)));
  return (
    <details className="cl-carros" id="carros-permitidos">
      <summary>
        Carros permitidos: <b>{marcados.length === lista.length ? `todos (${lista.length})` : `${marcados.length} de ${lista.length}`}</b>
      </summary>
      <div className="linha-acoes">
        <button type="button" className="link-botao" onClick={() => onMudar(lista)}>Marcar todos</button>
        <button type="button" className="link-botao" onClick={() => onMudar([])}>Desmarcar todos</button>
      </div>
      {marcas.map((m) => (
        <div key={m} className="cl-carros-marca">
          <span>{m}</span>
          <div className="cl-chips">
            {lista.filter((c) => marcaDoCarro(c) === m).map((c) => (
              <button key={c} type="button" className="cl-chip pequeno" aria-pressed={marcados.includes(c)}
                aria-label={c} onClick={() => alternar(c)}>
                {c.startsWith(m) ? c.slice(m.length).replace(/^[- ]+/, '') || c : c}
              </button>
            ))}
          </div>
        </div>
      ))}
      <small className="muito-fraco">
        Toque para tirar ou pôr. Com todos marcados, vale qualquer carro da categoria. Na corrida em dupla, cada dupla escolhe entre estes.
      </small>
    </details>
  );
}

/** Os quatro limites da competitiva com carro livre (seção 75): o host cobra na sala; fora deles, DSQ. */
function LimitesCarroLivre({ textos, onMudar, erro, opcional, sugestoes, onSugestoes }: {
  textos: TextosCarroLivre; onMudar: (t: TextosCarroLivre) => void; erro: string | null; opcional: boolean;
  sugestoes: string; onSugestoes: (t: string) => void;
}) {
  const campo = (k: ChaveLimite, rotulo: string, dica: string) => (
    <label className="campo">
      <span>{rotulo}</span>
      <input id={`carro-livre-${k}`} type="number" inputMode="numeric" step={1}
        min={CARRO_LIVRE_LIMITES[k][0]} max={CARRO_LIVRE_LIMITES[k][1]} value={textos[k]}
        onChange={(e) => onMudar({ ...textos, [k]: e.target.value })} placeholder={dica} />
    </label>
  );
  return (
    <div className="campo">
      <span>Limites do carro livre</span>
      <div className="cl-duas">
        {campo('peso_min', 'Peso mínimo (kg)', 'Ex.: 1100')}
        {campo('pp_max', 'PP máximo', 'Ex.: 600')}
      </div>
      <div className="cl-duas">
        {campo('potencia_max', 'Potência máxima (cv)', 'Ex.: 400')}
        <div />
      </div>
      <div className="cl-duas">
        {campo('ano_de', 'Carros do ano', 'Ex.: 1990')}
        {campo('ano_ate', 'até o ano', 'Ex.: 2005')}
      </div>
      <label className="campo">
        <span>Sugestões (opcional)</span>
        <textarea id="carro-livre-sugestoes" value={sugestoes} onChange={(e) => onSugestoes(e.target.value)} rows={2}
          placeholder={`Até ${CARRO_LIVRE_SUGESTOES_MAX} carros, um por linha`} />
      </label>
      {erro
        ? <small className="erro-campo">{erro}</small>
        : <small>{opcional ? 'Em branco: sem limites (administrador). ' : ''}Fora dos limites: DSQ.</small>}
    </div>
  );
}
