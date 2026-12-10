import { useEffect, useState, type ReactNode } from 'react';
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import { dados, supabase } from '../lib/supabase';
import { ehAdministrador, usePodeCriarCampeonato, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { deCampoDataHora, formatarDataHora, paraCampoDataHora } from '../lib/formato';
import { nomeCurtoDaPista } from '../lib/pistas';
import { carregarLobbiesSalvos, type LobbySalvo } from '../lib/lobbiesSalvos';
import {
  ACESSOS, MODOS_DUPLA, NOME_MODO_DUPLA, CATEGORIAS_CAMPEONATO, DIVISOES_FILTRO, PLANOS_FILTRO, ETAPAS_MAX, ETAPAS_MIN, INSCRICAO_MIN_ANTES, NOME_ACESSO, PILOTOS_MIN,
  PONTOS_PADRAO, POR_LOBBY, REGRAS_MAX, REGRA_MAX_CARACTERES, campeonatosDoPaddock, chaveInicio, criarCampeonato,
  erroDaTabela, listaDivisoes, lobbiesPorEtapa, nomeDoLobby, tetoDePilotos, textoDivisoes, textoPlanos,
  type Acesso, type ModoDupla, type Campeonato, type DivisaoFiltro, type EtapaDoCalendario, type PlanoFiltro, type Separacao,
} from '../lib/campeonato';
import { Carregando, Erro, Vazio } from '../componentes/comuns';
import { PISTAS } from './CriarLobby';

type Passo = 'nome' | 'categoria' | 'etapas' | 'pilotos' | 'separacao' | 'formato' | 'pontuacao' | 'tabela' | 'regras' | 'calendario' | 'inscricao' | 'participantes' | 'revisao';

/** As 9 perguntas numeradas; "separacao", "formato" e "tabela" são telas extras das perguntas 4 e 5. */
const PERGUNTAS: Passo[] = ['nome', 'categoria', 'etapas', 'pilotos', 'pontuacao', 'regras', 'calendario', 'inscricao', 'participantes'];
const TOTAL = PERGUNTAS.length;
const TODAS_DIVISOES = DIVISOES_FILTRO.map((d) => d.id);
const TODOS_PLANOS = PLANOS_FILTRO.map((p) => p.id);

/** Um horário por lobby da etapa (até 4, seção 38.12). */
interface EtapaCal { data: string; hora: string; hora2: string; hora3: string; hora4: string; molde: string; pista: string }
const ETAPA_VAZIA: EtapaCal = { data: '', hora: '21:00', hora2: '22:00', hora3: '21:00', hora4: '22:00', molde: '', pista: '' };
const CAMPO_HORA = ['hora', 'hora2', 'hora3', 'hora4'] as const;

const EXEMPLOS_REGRA = ['Ex.: Pneus obrigatórios: médio e duro', 'Ex.: Combustível 3x, dano pesado', 'Ex.: Proibido cortar a chicane da reta oposta'];

/** "2026-10-18" → "18/10" */
const diaMes = (data: string) => (data ? `${data.slice(8, 10)}/${data.slice(5, 7)}` : 'sem data');

/** Calendário guardado no rascunho → os campos da tela (data e hora locais de cada lobby). */
function calendarioDoRascunho(c: Campeonato): EtapaCal[] {
  return (c.calendario ?? []).map((e) => {
    const local = (iso?: string) => (iso ? paraCampoDataHora(iso) : '');
    const ini = local(e.inicio);
    return {
      data: ini.slice(0, 10),
      hora: ini.slice(11, 16) || ETAPA_VAZIA.hora,
      hora2: local(e.inicio2).slice(11, 16) || ETAPA_VAZIA.hora2,
      hora3: local(e.inicio3).slice(11, 16) || ETAPA_VAZIA.hora3,
      hora4: local(e.inicio4).slice(11, 16) || ETAPA_VAZIA.hora4,
      molde: e.lobby_salvo ?? '',
      pista: e.pista ?? '',
    };
  });
}

async function carregar(paddockId: string) {
  const [paddock, campeonatos, salvos, teto] = await Promise.all([
    supabase.from('paddock').select('id, nome, sigla, lider_id, estado').eq('id', paddockId).maybeSingle(),
    campeonatosDoPaddock(paddockId),
    // Com o lobby salvo fechado para o piloto, a lista vem vazia e toda etapa fica "A completar".
    carregarLobbiesSalvos().catch(() => ({ lista: [] as LobbySalvo[], limite: null })),
    tetoDePilotos(paddockId),
  ]);
  return {
    paddock: dados(paddock) as { id: string; nome: string; sigla: string; lider_id: string; estado: string } | null,
    atual: campeonatos.find((c) => !c.encerrado_em) ?? null,
    moldes: salvos.lista.filter((m) => m.pode_usar),
    teto,
  };
}

/**
 * Criar campeonato do paddock (seções 27.1a e 38): uma pergunta por tela, revisão no fim.
 * Só o líder (e o administrador). O banco confere tudo de novo em criar_campeonato.
 */
export function CampeonatoCriar() {
  const { id = '' } = useParams();
  const [busca] = useSearchParams();
  const { piloto } = useSessao();
  const liberado = usePodeCriarCampeonato();
  const { dados: d, erro, carregando } = useDados(() => carregar(id), [id]);

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  const voltar = <Link to={`/paddock/${id}?aba=campeonato`} className="botao">Voltar ao paddock</Link>;
  if (!d?.paddock) return <Vazio acao={<Link to="/paddocks" className="botao">Ver paddocks</Link>}>Paddock não encontrado.</Vazio>;
  if (!liberado) return <Vazio acao={voltar}>O campeonato do paddock ainda não está liberado.</Vazio>;
  if (d.paddock.estado !== 'ativo') return <Vazio acao={voltar}>Este paddock não está ativo.</Vazio>;
  if (d.paddock.lider_id !== piloto?.id && !ehAdministrador(piloto)) return <Vazio acao={voltar}>Só o líder do paddock cria campeonato.</Vazio>;
  // Editar o rascunho (seção 38.13): /paddock/:id/campeonato/novo?rascunho=<id>
  const rascunho = d.atual && !d.atual.publicado_em && busca.get('rascunho') === d.atual.id ? d.atual : null;
  if (d.atual && !rascunho) {
    return (
      <Vazio acao={<Link to={`/campeonato/${d.atual.id}`} className="botao">{d.atual.publicado_em ? 'Ver o campeonato' : 'Ver o rascunho'}</Link>}>
        {d.atual.publicado_em
          ? <>Este paddock já tem um campeonato em andamento: “{d.atual.nome}”. Termine ou encerre o atual antes de criar outro.</>
          : <>Este paddock já tem um campeonato em rascunho: “{d.atual.nome}”. Publique ou exclua o rascunho antes de criar outro.</>}
      </Vazio>
    );
  }
  return <Perguntas paddock={d.paddock} moldes={d.moldes} teto={d.teto} rascunho={rascunho} />;
}

function Perguntas({ paddock, moldes, teto, rascunho }: {
  paddock: { id: string; nome: string; sigla: string }; moldes: LobbySalvo[]; teto: number; rascunho: Campeonato | null;
}) {
  const navegar = useNavigate();
  const acao = useAcao();
  const r = rascunho;
  // Rascunho aberto para alterar: começa na revisão, com tudo preenchido.
  const [passo, setPasso] = useState<Passo>(r ? 'revisao' : 'nome');
  // Vindo da revisão ("Alterar"), o botão volta direto para ela.
  const [daRevisao, setDaRevisao] = useState(false);
  const [nome, setNome] = useState(r?.nome ?? '');
  const [categoria, setCategoria] = useState(r?.categoria ?? 'Gr.3');
  const [etapas, setEtapas] = useState(r?.etapas ?? 6);
  const [pilotos, setPilotos] = useState(r?.pilotos ?? POR_LOBBY);
  const [separacao, setSeparacao] = useState<Separacao>(r?.separacao ?? 'pi');
  const [modo, setModo] = useState<'padrao' | 'posicao'>(r?.pontuacao ?? 'padrao');
  const [tabelaEditada, setTabelaEditada] = useState<(number | '')[] | null>(r?.pontuacao === 'posicao' ? r.pontos : null);
  const [regras, setRegras] = useState<string[]>(r?.regras.length ? r.regras : ['']);
  const [cal, setCal] = useState<EtapaCal[]>(r ? calendarioDoRascunho(r) : []);
  const [moldeTodas, setMoldeTodas] = useState('');
  const [ate, setAte] = useState(r?.inscricoes_ate ? paraCampoDataHora(r.inscricoes_ate) : '');
  const [avisar, setAvisar] = useState(r?.avisar ?? true);
  const [acesso, setAcesso] = useState<Acesso>(r?.acesso ?? 'membros');
  const [dupla, setDupla] = useState<ModoDupla | null>(r?.dupla ?? null);
  const [divisoes, setDivisoes] = useState<DivisaoFiltro[]>(r?.divisoes ?? TODAS_DIVISOES);
  const [planos, setPlanos] = useState<PlanoFiltro[]>(r?.planos ?? TODOS_PLANOS);
  const [criado, setCriado] = useState<{ id: string; rascunho: boolean } | null>(null);

  useEffect(() => { window.scrollTo(0, 0); }, [passo, criado]);

  const nLobbies = lobbiesPorEtapa(pilotos);
  const dois = nLobbies > 1;
  const ordem: Passo[] = ['nome', 'categoria', 'etapas', 'pilotos', ...(dois ? ['separacao' as const] : []), 'formato',
    'pontuacao', ...(modo === 'posicao' ? ['tabela' as const] : []), 'regras', 'calendario', 'inscricao', 'participantes', 'revisao'];

  // Tabela por posição: uma linha por vaga do lobby (até 16); o que passa do padrão começa em 0.
  const linhasTabela = dois ? POR_LOBBY : pilotos;
  const tabela: (number | '')[] = Array.from({ length: linhasTabela }, (_, i) => tabelaEditada?.[i] ?? PONTOS_PADRAO[i] ?? 0);
  const erroTabela = erroDaTabela(tabela);

  const calendario: EtapaCal[] = Array.from({ length: etapas }, (_, i) => cal[i] ?? ETAPA_VAZIA);
  const mudarEtapa = (i: number, mudanca: Partial<EtapaCal>) =>
    setCal(calendario.map((e, n) => (n === i ? { ...e, ...mudanca } : e)));
  const moldeDe = (e: EtapaCal) => moldes.find((m) => m.id === e.molde) ?? null;
  const pistaDe = (e: EtapaCal) => e.pista || moldeDe(e)?.pista || '';
  const inicioDe = (e: EtapaCal, hora: string) => (e.data && hora ? new Date(`${e.data}T${hora}`).getTime() : NaN);
  const horasDe = (e: EtapaCal) => CAMPO_HORA.slice(0, nLobbies).map((c) => e[c]);
  /** O lobby que começa primeiro na etapa (com mais de um lobby, o mais cedo deles). */
  const primeiroDe = (e: EtapaCal) => Math.min(...horasDe(e).map((h) => inicioDe(e, h)));

  // Mesmas conferências do banco: tudo preenchido, no futuro e em ordem; a 1ª com folga para as inscrições.
  const folga = INSCRICAO_MIN_ANTES * 60000;
  let erroCalendario: string | null = null;
  let anterior = 0;
  calendario.some((e, i) => {
    const inicio = primeiroDe(e);
    if (Number.isNaN(inicio)) erroCalendario = `Falta a data ou a hora da etapa ${i + 1}.`;
    else if (i === 0 && inicio <= Date.now() + folga) erroCalendario = `A 1ª etapa precisa começar daqui a mais de ${INSCRICAO_MIN_ANTES} min, para dar tempo de inscrever.`;
    else if (inicio <= Date.now()) erroCalendario = `A etapa ${i + 1} precisa ser no futuro.`;
    else if (inicio <= anterior) erroCalendario = `As etapas precisam estar em ordem de data (etapa ${i + 1}).`;
    anterior = inicio;
    return !!erroCalendario;
  });
  const limiteInscricao = erroCalendario ? null : primeiroDe(calendario[0]) - folga;
  const ateMs = ate ? new Date(ate).getTime() : NaN;
  const erroInscricao = ate && limiteInscricao != null && (Number.isNaN(ateMs) || ateMs <= Date.now() || ateMs > limiteInscricao)
    ? `As inscrições precisam fechar no futuro e pelo menos ${INSCRICAO_MIN_ANTES} min antes da 1ª etapa.` : null;

  const regrasPreenchidas = regras.map((r) => r.replace(/\s+/g, ' ').trim()).filter(Boolean);
  const aCompletar = calendario.filter((e) => !pistaDe(e)).length;

  const erroDivisoes = divisoes.length === 0 ? 'Marque pelo menos uma divisão.' : planos.length === 0 ? 'Marque pelo menos um plano.' : null;
  const travas: Partial<Record<Passo, string | null>> = {
    nome: nome.trim().length < 3 ? 'O nome precisa ter de 3 a 40 caracteres.' : null,
    tabela: erroTabela,
    calendario: erroCalendario,
    inscricao: erroInscricao,
    participantes: erroDivisoes,
    revisao: (nome.trim().length < 3 ? 'Falta o nome.' : null) ?? (modo === 'posicao' ? erroTabela : null) ?? erroCalendario ?? erroInscricao ?? erroDivisoes,
  };
  const trava = travas[passo] ?? null;

  const ir = (p: Passo, alterar = false) => { acao.setErro(null); setDaRevisao(alterar); setPasso(p); };
  const avancar = () => {
    if (trava) return;
    if (daRevisao) { ir('revisao'); return; }
    ir(ordem[ordem.indexOf(passo) + 1]);
  };
  const recuar = () => {
    const i = ordem.indexOf(passo);
    if (i > 0) ir(ordem[i - 1]);
    else navegar(`/paddock/${paddock.id}?aba=campeonato`);
  };

  const criar = async (comoRascunho: boolean) => {
    if (trava) return;
    const etapasDoCalendario: EtapaDoCalendario[] = calendario.map((e) => ({
      inicio: deCampoDataHora(`${e.data}T${e.hora}`),
      ...Object.fromEntries(horasDe(e).slice(1).map((h, k) => [chaveInicio(k + 2), deCampoDataHora(`${e.data}T${h}`)])),
      ...(e.molde ? { lobby_salvo: e.molde } : {}),
      ...(e.pista ? { pista: e.pista } : {}),
    }));
    let novo = '';
    const ok = await acao.executar(async () => {
      novo = await criarCampeonato({
        paddock: paddock.id,
        nome: nome.trim(),
        categoria,
        etapas,
        pilotos,
        separacao: dois ? separacao : null,
        pontos: modo === 'padrao' ? null : (tabela as number[]),
        regras: regrasPreenchidas,
        calendario: etapasDoCalendario,
        inscricoesAte: ate ? deCampoDataHora(ate) : null,
        avisar,
        rascunho: comoRascunho,
        acesso,
        divisoes: divisoes.length === TODAS_DIVISOES.length ? null : divisoes,
        planos: planos.length === TODOS_PLANOS.length ? null : planos,
        idRascunho: rascunho?.id ?? null,
        dupla,
      });
    });
    if (ok) setCriado({ id: novo, rascunho: comoRascunho });
  };

  if (criado?.rascunho) {
    return (
      <div className="cp-pronto">
        <span className="cp-trofeu" aria-hidden>📝</span>
        <h1>Rascunho salvo</h1>
        <p className="fraco">
          Os pilotos ainda não veem. Confira a prévia e publique.
        </p>
        <Link to={`/campeonato/${criado.id}`} replace className="botao largo">Ver a prévia</Link>
      </div>
    );
  }

  if (criado) {
    return (
      <div className="cp-pronto">
        <span className="cp-trofeu" aria-hidden>🏆</span>
        <h1>Campeonato publicado</h1>
        <p className="fraco">
          Inscrições abertas{avisar ? ' e membros avisados' : ''}.
        </p>
        {aCompletar > 0 && (
          <p className="aviso atencao">
            {aCompletar === 1 ? 'Ficou 1 etapa a completar' : `Ficaram ${aCompletar} etapas a completar`}: defina a pista em Editar lobby antes de a confirmação de presença abrir.
          </p>
        )}
        <Link to={`/campeonato/${criado.id}`} replace className="botao largo">Ver o campeonato</Link>
      </div>
    );
  }

  const n = PERGUNTAS.indexOf(passo) + 1;
  const [rotulo, progresso] = passo === 'separacao' ? [`Pergunta 4 de ${TOTAL} · separar os lobbies`, 4.5]
    : passo === 'formato' ? [`Pergunta 4 de ${TOTAL} · individual ou em dupla`, 4.7]
    : passo === 'tabela' ? [`Pergunta 5 de ${TOTAL} · tabela de pontos`, 5.5]
      : passo === 'revisao' ? ['Revisão', TOTAL] : [`Pergunta ${n} de ${TOTAL}`, n];
  const textoQuem = `${NOME_ACESSO[acesso]}${textoDivisoes(divisoes) ? ` · só ${textoDivisoes(divisoes)}` : ' · todas as divisões'}`
    + (textoPlanos(planos) ? ` · só o plano ${textoPlanos(planos)}` : ' · todos os planos');
  const rotuloHora = (k: number) => (dois ? `Hora do ${nomeDoLobby(separacao, k)}` : 'Hora');
  const hoje = paraCampoDataHora(new Date().toISOString()).slice(0, 10);

  let pergunta: ReactNode;
  if (passo === 'nome') {
    pergunta = (
      <>
        <h1>Como vai se chamar o campeonato?</h1>
        <label className="campo">
          <span>Nome</span>
          <input value={nome} onChange={(e) => setNome(e.target.value)} maxLength={40} autoFocus placeholder="Ex.: Copa Gr.3 · Temporada 1"
            onKeyDown={(e) => { if (e.key === 'Enter') avancar(); }} />
          <small>{nome.trim().length}/40</small>
        </label>
      </>
    );
  } else if (passo === 'categoria') {
    pergunta = (
      <>
        <h1>Qual categoria vai correr?</h1>
        <p className="fraco">Todas as etapas, com BoP.</p>
        <div className="cp-grade-3" role="group" aria-label="Categoria">
          {CATEGORIAS_CAMPEONATO.map((c) => (
            <button key={c} type="button" className="cl-chip cp-chip" aria-pressed={categoria === c} onClick={() => setCategoria(c)}>{c}</button>
          ))}
        </div>
      </>
    );
  } else if (passo === 'etapas') {
    pergunta = (
      <>
        <h1>Quantas etapas?</h1>
        <p className="fraco">Cada etapa vira um lobby do paddock.</p>
        <Contador valor={etapas} min={ETAPAS_MIN} max={ETAPAS_MAX} unidade="etapas" singular="etapa" onMudar={setEtapas} />
        <small className="muito-fraco cp-centro">De {ETAPAS_MIN} a {ETAPAS_MAX} etapas.</small>
      </>
    );
  } else if (passo === 'pilotos') {
    pergunta = (
      <>
        <h1>Quantos pilotos no campeonato?</h1>
        <p className="fraco">Até {POR_LOBBY} por lobby.</p>
        <Contador valor={pilotos} min={PILOTOS_MIN} max={teto} unidade="pilotos" singular="piloto" onMudar={setPilotos} />
        <small className="muito-fraco cp-centro">De {PILOTOS_MIN} a {teto}.</small>
        <p className="cp-centro fraco pequeno">{dois ? `${nLobbies} lobbies por etapa` : '1 lobby por etapa'} · o excedente fica na reserva</p>
      </>
    );
  } else if (passo === 'separacao') {
    pergunta = (
      <>
        <h1>Como separar os {nLobbies} lobbies?</h1>
        <Cartao marcado={separacao === 'pi'} titulo="Automático por PI" onEscolher={() => setSeparacao('pi')}>
          {listaDivisoes(nLobbies)}, do maior PI para o menor. Classificação e campeão por lobby.
        </Cartao>
        <Cartao marcado={separacao === 'inscricao'} titulo="Automático por ordem de inscrição" onEscolher={() => setSeparacao('inscricao')}>
          Na ordem de inscrição, por igual. Uma classificação só.
        </Cartao>
      </>
    );
  } else if (passo === 'formato') {
    pergunta = (
      <>
        <h1>Individual ou em dupla?</h1>
        <p className="fraco">A dupla soma os pontos dos dois, o campeonato inteiro.</p>
        <Cartao marcado={dupla === null} titulo="Individual" onEscolher={() => setDupla(null)}>
          Cada piloto por si, como sempre.
        </Cartao>
        {MODOS_DUPLA.map((m) => (
          <Cartao key={m.id} marcado={dupla === m.id} titulo={m.titulo} onEscolher={() => setDupla(m.id)}>{m.texto}</Cartao>
        ))}
        {dupla && (
          <small className="muito-fraco">
            Duas classificações: a das duplas e a dos pilotos. Número ímpar ou piloto sem par quando abre a confirmação da 1ª etapa: vai para a reserva.
            {dois ? ' Com mais de um lobby, cada um leva até 7 duplas.' : ''} Não muda depois de publicado.
          </small>
        )}
      </>
    );
  } else if (passo === 'pontuacao') {
    pergunta = (
      <>
        <h1>Como contar os pontos?</h1>
        <p className="fraco">Só do campeonato, sem PI.</p>
        <Cartao marcado={modo === 'padrao'} titulo="Pontuação padrão" onEscolher={() => setModo('padrao')}>
          Do 1º ao 10º: {PONTOS_PADRAO.join(', ')}. Do 11º em diante, 0.
        </Cartao>
        <Cartao marcado={modo === 'posicao'} titulo="Pontuação por posição" onEscolher={() => setModo('posicao')}>
          Você define quantos pontos vale cada posição. Abre a tabela na próxima tela.
        </Cartao>
        <small className="muito-fraco">DNF, DSQ e falta: 0.</small>
      </>
    );
  } else if (passo === 'tabela') {
    pergunta = (
      <>
        <h1>Quantos pontos vale cada posição?</h1>
        <p className="fraco">De 0 a 100, nunca mais que a posição de cima.</p>
        <div className="linha-acoes">
          <button type="button" className="cl-chip" onClick={() => setTabelaEditada(null)}>Começar do padrão</button>
          <button type="button" className="cl-chip" onClick={() => setTabelaEditada(Array.from({ length: POR_LOBBY }, () => 0))}>Zerar</button>
        </div>
        <div className="cp-tabela-pontos">
          {tabela.map((v, i) => {
            const ruim = v === '' || v < 0 || v > 100 || (i > 0 && v > (tabela[i - 1] === '' ? 100 : (tabela[i - 1] as number)));
            return (
              <label key={i}>
                <span>{i + 1}º lugar</span>
                <input type="number" inputMode="numeric" min={0} max={100} value={v} aria-invalid={ruim}
                  onChange={(e) => {
                    const nova: (number | '')[] = Array.from({ length: POR_LOBBY }, (_, k) => tabelaEditada?.[k] ?? PONTOS_PADRAO[k] ?? 0);
                    nova[i] = e.target.value === '' ? '' : Number(e.target.value);
                    setTabelaEditada(nova);
                  }} />
                <small>pts</small>
              </label>
            );
          })}
        </div>
      </>
    );
  } else if (passo === 'regras') {
    pergunta = (
      <>
        <h1>Tem regras específicas?</h1>
        <p className="fraco">Opcional. Uma por campo.</p>
        <div className="cp-regras">
          {regras.map((r, i) => (
            <div key={i} className="cp-regra">
              <b aria-hidden>{i + 1}.</b>
              <label className="campo">
                <textarea rows={2} value={r} maxLength={REGRA_MAX_CARACTERES} aria-label={`Regra ${i + 1}`}
                  placeholder={EXEMPLOS_REGRA[i] ?? 'Escreva a regra'}
                  onChange={(e) => setRegras(regras.map((x, k) => (k === i ? e.target.value : x)))} />
                <small>{r.length}/{REGRA_MAX_CARACTERES}</small>
              </label>
              <button type="button" className="link-botao" aria-label={`Remover regra ${i + 1}`}
                onClick={() => setRegras(regras.length > 1 ? regras.filter((_, k) => k !== i) : [''])}>✕</button>
            </div>
          ))}
        </div>
        {regras.length < REGRAS_MAX && (
          <button type="button" className="cp-mais" onClick={() => setRegras([...regras, ''])}>+ Adicionar regra</button>
        )}
      </>
    );
  } else if (passo === 'calendario') {
    pergunta = (
      <>
        <h1>Quando é cada etapa?</h1>
        <p className="fraco">Sem pista, você completa depois.</p>
        {moldes.length > 0 && (
          <div className="cp-todas">
            <label className="campo">
              <span>Usar o mesmo lobby salvo em todas</span>
              <select value={moldeTodas} onChange={(e) => setMoldeTodas(e.target.value)}>
                <option value="">Escolha um lobby salvo</option>
                {moldes.map((m) => <option key={m.id} value={m.id}>{m.nome}</option>)}
              </select>
            </label>
            <button type="button" className="botao secundario" disabled={!moldeTodas}
              onClick={() => setCal(calendario.map((e) => ({ ...e, molde: moldeTodas, pista: '' })))}>Aplicar</button>
          </div>
        )}
        {calendario.map((e, i) => {
          const m = moldeDe(e);
          const regrasDoMolde = m?.configuracoes?.regras_host?.length ?? 0;
          // A pista do molde entra na lista mesmo que tenha sido digitada à mão.
          const pistas = m && !PISTAS.includes(m.pista) ? [m.pista, ...PISTAS] : PISTAS;
          return (
            <fieldset key={i} className="cp-etapa-cal">
              <legend>Etapa {i + 1}</legend>
              <div className="cl-duas">
                <label className="campo">
                  <span>Data</span>
                  <input type="date" value={e.data} min={hoje} onChange={(ev) => mudarEtapa(i, { data: ev.target.value })} />
                </label>
                <label className="campo">
                  <span>{rotuloHora(1)}</span>
                  <input type="time" value={e.hora} onChange={(ev) => mudarEtapa(i, { hora: ev.target.value })} />
                </label>
              </div>
              {CAMPO_HORA.slice(1, nLobbies).map((campo, k) => (
                <div key={campo} className="cl-duas">
                  <small className="muito-fraco">Mesmo dia, outro horário</small>
                  <label className="campo">
                    <span>{rotuloHora(k + 2)}</span>
                    <input type="time" value={e[campo]} onChange={(ev) => mudarEtapa(i, { [campo]: ev.target.value })} />
                  </label>
                </div>
              ))}
              {moldes.length > 0 && (
                <label className="campo">
                  <span>Lobby salvo <small>(opcional)</small></span>
                  <select value={e.molde} onChange={(ev) => mudarEtapa(i, { molde: ev.target.value, pista: '' })}>
                    <option value="">Sem lobby salvo</option>
                    {moldes.map((x) => <option key={x.id} value={x.id}>{x.nome}</option>)}
                  </select>
                  {m && (
                    <small>
                      Do molde: {nomeCurtoDaPista(m.pista)} · {regrasDoMolde ? `${regrasDoMolde} regra${regrasDoMolde > 1 ? 's' : ''} do host` : 'sem regras do host'} e as configurações da corrida.
                    </small>
                  )}
                </label>
              )}
              {m && m.categoria !== categoria && (
                <p className="aviso atencao pequeno">
                  Este molde é de {m.categoria ?? 'carro livre'}. Na etapa vale a categoria do campeonato: {categoria}.
                </p>
              )}
              <label className="campo">
                <span>Pista{!m && <small> (opcional)</small>}</span>
                <select value={m ? pistaDe(e) : e.pista}
                  onChange={(ev) => mudarEtapa(i, { pista: m && ev.target.value === m.pista ? '' : ev.target.value })}>
                  {!m && <option value="">A definir</option>}
                  {pistas.map((p) => <option key={p} value={p}>{p}</option>)}
                </select>
                {m && e.pista && <small className="cl-falta">Pista trocada nesta etapa. O resto vem do molde.</small>}
                {!pistaDe(e) && (
                  <small>
                    Fica marcada “A completar”: você define a pista depois, em Editar lobby. Sem pista, a confirmação de presença não abre.
                  </small>
                )}
              </label>
            </fieldset>
          );
        })}
      </>
    );
  } else if (passo === 'inscricao') {
    pergunta = (
      <>
        <h1>Até quando aceita inscrição?</h1>
        <label className="campo">
          <span>Inscrições abertas até</span>
          <input type="datetime-local" value={ate} onChange={(e) => setAte(e.target.value)} aria-invalid={!!erroInscricao}
            min={paraCampoDataHora(new Date().toISOString())}
            max={limiteInscricao != null ? paraCampoDataHora(new Date(limiteInscricao).toISOString()) : undefined} />
          <small>
            Em branco: até {INSCRICAO_MIN_ANTES} min antes da 1ª etapa
            {limiteInscricao != null && ` (${formatarDataHora(new Date(limiteInscricao).toISOString()).toLowerCase()})`}. Você também pode fechar antes, na página do campeonato.
          </small>
        </label>
        <label className="opcao">
          <input type="checkbox" checked={avisar} onChange={(e) => setAvisar(e.target.checked)} /> Avisar todos os membros do paddock quando publicar
        </label>
      </>
    );
  } else if (passo === 'participantes') {
    const marcar = (dv: DivisaoFiltro) =>
      setDivisoes(divisoes.includes(dv) ? divisoes.filter((x) => x !== dv) : TODAS_DIVISOES.filter((x) => x === dv || divisoes.includes(x)));
    const marcarPlano = (pl: PlanoFiltro) =>
      setPlanos(planos.includes(pl) ? planos.filter((x) => x !== pl) : TODOS_PLANOS.filter((x) => x === pl || planos.includes(x)));
    pergunta = (
      <>
        <h1>Quem pode participar?</h1>
        <p className="fraco">Não muda depois de publicado.</p>
        {ACESSOS.map((a) => (
          <Cartao key={a.id} marcado={acesso === a.id} titulo={a.titulo} onEscolher={() => setAcesso(a.id)}>{a.texto}</Cartao>
        ))}
        <span className="rotulo-campo">Divisões do ranking</span>
        <div className="cp-grade-3" role="group" aria-label="Divisões que podem se inscrever">
          {DIVISOES_FILTRO.map((dv) => (
            <button key={dv.id} type="button" className="cl-chip cp-chip" aria-pressed={divisoes.includes(dv.id)} onClick={() => marcar(dv.id)}>
              {dv.nome}
            </button>
          ))}
        </div>
        <small className="muito-fraco">
          {divisoes.length === TODAS_DIVISOES.length ? 'Todas marcadas: qualquer divisão se inscreve.' : textoDivisoes(divisoes) ? `Só ${textoDivisoes(divisoes)}.` : ''}
        </small>
        <span className="rotulo-campo">Planos</span>
        <div className="cp-grade-3" role="group" aria-label="Planos que podem se inscrever">
          {PLANOS_FILTRO.map((pl) => (
            <button key={pl.id} type="button" className="cl-chip cp-chip" aria-pressed={planos.includes(pl.id)} onClick={() => marcarPlano(pl.id)}>
              {pl.nome}
            </button>
          ))}
        </div>
        <small className="muito-fraco">
          {planos.length === TODOS_PLANOS.length ? 'Todos marcados: qualquer plano se inscreve.' : textoPlanos(planos) ? `Só o plano ${textoPlanos(planos)}.` : ''}
        </small>
      </>
    );
  } else {
    const resumo: { rotulo: string; valor: string; passo: Passo }[] = [
      { rotulo: 'Nome', valor: nome.trim() || 'Sem nome', passo: 'nome' },
      { rotulo: 'Categoria', valor: `${categoria} · BoP ligado`, passo: 'categoria' },
      { rotulo: 'Etapas', valor: `${etapas} etapas`, passo: 'etapas' },
      { rotulo: 'Pilotos', valor: `Até ${pilotos} no campeonato · ${dois ? `${nLobbies} lobbies de até ${POR_LOBBY} por etapa` : '1 lobby por etapa'}`, passo: 'pilotos' },
      ...(dois ? [{
        rotulo: 'Separação dos lobbies',
        valor: separacao === 'pi' ? `Automático por PI · ${listaDivisoes(nLobbies)}, ${nLobbies} campeões` : 'Automático por ordem de inscrição · classificação única',
        passo: 'separacao' as const,
      }] : []),
      { rotulo: 'Formato', valor: dupla ? NOME_MODO_DUPLA[dupla] : 'Individual', passo: 'formato' },
      {
        rotulo: 'Pontos',
        valor: modo === 'padrao' ? `Padrão (${PONTOS_PADRAO.join(', ')})` : `Por posição (${tabela.slice(0, 6).join(', ')}${tabela.length > 6 ? '…' : ''})`,
        passo: modo === 'posicao' ? 'tabela' : 'pontuacao',
      },
      {
        rotulo: 'Regras específicas',
        valor: regrasPreenchidas.length ? `${regrasPreenchidas.length} regra${regrasPreenchidas.length > 1 ? 's' : ''}: ${regrasPreenchidas[0]}${regrasPreenchidas.length > 1 ? '…' : ''}` : 'Nenhuma',
        passo: 'regras',
      },
      {
        rotulo: 'Calendário',
        valor: calendario.map((e, i) => `${i + 1}ª ${diaMes(e.data)} ${e.hora}${dois ? `/${horasDe(e).slice(1).join('/')}` : ''} ${pistaDe(e) ? nomeCurtoDaPista(pistaDe(e)) : 'a completar'}`).join(' · '),
        passo: 'calendario',
      },
      {
        rotulo: 'Inscrições',
        valor: `${ate ? `Até ${formatarDataHora(deCampoDataHora(ate)).toLowerCase()}` : `Até ${INSCRICAO_MIN_ANTES} min antes da 1ª etapa`}${avisar ? ' · avisar membros' : ''}`,
        passo: 'inscricao',
      },
      { rotulo: 'Quem participa', valor: textoQuem, passo: 'participantes' },
    ];
    pergunta = (
      <>
        <h1>{rascunho ? 'Rascunho do campeonato' : 'Confere antes de criar'}</h1>
        <ul className="cp-resumo">
          {resumo.map((r) => (
            <li key={r.rotulo}>
              <span><small>{r.rotulo}</small><b>{r.valor}</b></span>
              <button type="button" className="link-botao" onClick={() => ir(r.passo, true)} aria-label={`Alterar ${r.rotulo.toLowerCase()}`}>Alterar</button>
            </li>
          ))}
        </ul>
        <small className="muito-fraco">Publicado, nome, pontos, etapas e quem participa não mudam.</small>
      </>
    );
  }

  return (
    <div className="cp-criar">
      <header className="cp-cab">
        <button type="button" className="cp-voltar" aria-label="Voltar" onClick={recuar}>‹</button>
        <span className="cp-cab-texto">
          <b>{rascunho ? 'Rascunho do campeonato' : 'Novo campeonato'}</b>
          <small>{paddock.sigla} · {rotulo}</small>
        </span>
        <span className="pd-chip lider">Líder</span>
        <span className="cp-barra" aria-hidden><i style={{ width: `${(progresso / TOTAL) * 100}%` }} /></span>
      </header>

      <div className="cp-pergunta">{pergunta}</div>

      {acao.erro && <Erro>{acao.erro}</Erro>}
      <div className="barra-acao cl-barra">
        {passo === 'revisao' ? (
          <>
            <button type="button" className={`botao largo${trava ? ' cl-travado' : ''}`} disabled={acao.enviando} aria-disabled={!!trava}
              onClick={() => criar(true)}>
              {acao.enviando ? 'Salvando…' : 'Salvar rascunho e ver a prévia'}
            </button>
            <button type="button" className={`botao secundario largo${trava ? ' cl-travado' : ''}`} disabled={acao.enviando} aria-disabled={!!trava}
              onClick={() => criar(false)}>
              Publicar agora
            </button>
          </>
        ) : (
          <button type="button" className={`botao largo${trava ? ' cl-travado' : ''}`} aria-disabled={!!trava} onClick={avancar}>
            {daRevisao ? 'Voltar à revisão' : 'Continuar'}
          </button>
        )}
        {trava && <small role="alert"><b>{trava}</b></small>}
      </div>
    </div>
  );
}

function Contador({ valor, min, max, unidade, singular, onMudar }: {
  valor: number; min: number; max: number; unidade: string; singular: string; onMudar: (v: number) => void;
}) {
  return (
    <div className="cp-contador" role="group" aria-label={unidade}>
      <button type="button" aria-label={`Menos ${singular === 'etapa' ? 'uma' : 'um'} ${singular}`} disabled={valor <= min} onClick={() => onMudar(Math.max(min, valor - 1))}>−</button>
      <output aria-live="polite"><b>{valor}</b><small>{unidade}</small></output>
      <button type="button" aria-label={`Mais ${singular === 'etapa' ? 'uma' : 'um'} ${singular}`} disabled={valor >= max} onClick={() => onMudar(Math.min(max, valor + 1))}>+</button>
    </div>
  );
}

function Cartao({ marcado, titulo, onEscolher, children }: { marcado: boolean; titulo: string; onEscolher: () => void; children: ReactNode }) {
  return (
    <button type="button" className="cp-cartao" aria-pressed={marcado} onClick={onEscolher}>
      <span><b>{titulo}</b><i aria-hidden /></span>
      <small>{children}</small>
    </button>
  );
}
