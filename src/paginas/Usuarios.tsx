import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent, type TouchEvent } from 'react';
import { Link } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDataHora, formatarDia, formatarPI, tempoRelativo } from '../lib/formato';
import type { Papel, StatusPi } from '../lib/tipos';
import { ehPlanoLider, NOME_PLANO, PLANOS, type Plano } from '../lib/planos';
import { BotaoConfirmar, Carregando, Erro, Vazio } from '../componentes/comuns';
import { Avatar } from '../componentes/Avatar';
import { cumpre } from '../componentes/Senha';
import { normalizarNomeGt7, NOME_GT7_MAX, requisitosNomeGt7 } from '../lib/nomeGt7';

interface Usuario {
  id: string;
  psn_id: string;
  email: string;
  papel: Papel;
  pi: number;
  status_pi: StatusPi;
  corridas_competitivas: number;
  criado_em: string;
  email_confirmado: boolean;
  ultimo_acesso: string | null;
  lider_paddock: boolean;
  plano: Plano;
  plano_ate: string | null;
}

interface Resumo {
  todos: number;
  email_pendente: number;
  comissarios: number;
  administradores: number;
  lideres: number;
  planos: number;
  nunca_entraram: number;
  novos: number;
}

type Filtro = keyof Resumo;
type Ordem = 'recentes' | 'acesso' | 'az';

/** Filtros da tela (a ordem é a do seletor). Nada é carregado até escolher um filtro ou buscar. */
const FILTROS: { chave: Filtro; nome: string }[] = [
  { chave: 'todos', nome: 'Todos' },
  { chave: 'email_pendente', nome: 'E-mail não confirmado' },
  { chave: 'nunca_entraram', nome: 'Nunca entraram' },
  { chave: 'novos', nome: 'Novos (7 dias)' },
  { chave: 'comissarios', nome: 'Comissários' },
  { chave: 'lideres', nome: 'Líderes do paddock' },
  { chave: 'planos', nome: 'Com plano' },
  { chave: 'administradores', nome: 'Administradores' },
];

/** Quantos usuários vêm por vez; "Carregar mais" pede mais um lote, até o máximo que o banco aceita. */
const LIMITE = 50;
const LIMITE_MAXIMO = 200;

/** Celular e tablet: a folha fica por cima da lista (a lista de trás não rola). */
const TELA_PEQUENA = '(max-width: 999px)';

/** Texto da busca só vale depois de uma pausa na digitação. */
function useDepoisDaPausa(valor: string, ms = 350): string {
  const [atrasado, setAtrasado] = useState(valor);
  useEffect(() => {
    const t = setTimeout(() => setAtrasado(valor), ms);
    return () => clearTimeout(t);
  }, [valor, ms]);
  return atrasado;
}

const NOME_PAPEL: Record<Papel, string> = { piloto: 'Piloto', supervisor: 'Comissário', administrador: 'Admin' };

/** "Hoje" → "hoje" no meio da frase. */
const minusculo = (texto: string) => texto.replace(/^(Hoje|Ontem|Amanhã)/, (d) => d.toLowerCase());

/** Chama a Edge Function admin-usuarios; erros de regra vêm em { erro }. */
/** Conta excluída com histórico: o login fica com este e-mail, bloqueado (Edge Function admin-usuarios). */
const removida = (u: { email: string }) => u.email.endsWith('@removido.invalid');

async function adminUsuarios(corpo: Record<string, unknown>): Promise<void> {
  const { data, error } = await supabase.functions.invoke('admin-usuarios', { body: corpo });
  if (error) throw error;
  if (data?.erro) throw new Error(data.erro);
}

/** Busca o filtro/texto e junta a foto de cada conta (a consulta do administrador não traz a foto). */
async function buscar(filtro: Filtro | null, busca: string, limite: number) {
  const lista = dados(await supabase.rpc('admin_buscar_usuarios',
    { p_filtro: filtro ?? 'todos', p_busca: busca || null, p_limite: limite })) as Usuario[];
  const ids = lista.map((u) => u.id);
  const fotos = ids.length
    ? (dados(await supabase.from('piloto').select('id, avatar_caminho').in('id', ids)) as { id: string; avatar_caminho: string | null }[])
    : [];
  const foto = Object.fromEntries(fotos.map((f) => [f.id, f.avatar_caminho]));
  return lista.map((u) => ({ ...u, avatar_caminho: foto[u.id] ?? null }));
}

type UsuarioComFoto = Awaited<ReturnType<typeof buscar>>[number];

/**
 * Administrador: lista compacta (uma linha por conta, sem botões) e, ao tocar numa
 * linha, a folha "Gerenciar usuário" com todas as ações daquela conta.
 */
export function Usuarios() {
  const { piloto: eu, parametros } = useSessao();
  const [filtro, setFiltro] = useState<Filtro | null>(null);
  const [busca, setBusca] = useState('');
  const [ordem, setOrdem] = useState<Ordem>('recentes');
  const [limite, setLimite] = useState(LIMITE);
  const buscaFeita = useDepoisDaPausa(busca.trim());
  const ativo = filtro !== null || buscaFeita !== '';

  // Filtro ou busca novos começam do primeiro lote.
  useEffect(() => { setLimite(LIMITE); }, [filtro, buscaFeita]);

  const resumo = useDados(async () => (dados(await supabase.rpc('admin_resumo_usuarios')) as Resumo[])[0] ?? null, []);
  const { dados: usuarios, erro, carregando, recarregar } = useDados(
    async () => (filtro === null && !buscaFeita ? null : buscar(filtro, buscaFeita, limite)),
    [filtro, buscaFeita, limite],
  );
  const [incluindo, setIncluindo] = useState(false);
  const [avisoTopo, setAvisoTopo] = useState<string | null>(null);
  const incluir = useAcao();

  // Folha "Gerenciar usuário": guarda o último estado conhecido, para não sumir se a conta sair do filtro.
  const [selecionado, setSelecionado] = useState<UsuarioComFoto | null>(null);
  const fechar = useCallback(() => setSelecionado(null), []);
  useEffect(() => {
    if (!selecionado || !usuarios) return;
    const atual = usuarios.find((u) => u.id === selecionado.id);
    if (atual && atual !== selecionado) setSelecionado(atual);
  }, [usuarios, selecionado]);
  useEffect(() => {
    if (!selecionado || !window.matchMedia(TELA_PEQUENA).matches) return;
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, [selecionado]);

  const ordenados = useMemo(() => {
    const lista = [...(usuarios ?? [])];
    if (ordem === 'az') lista.sort((a, b) => a.psn_id.localeCompare(b.psn_id, 'pt-BR', { sensitivity: 'base' }));
    if (ordem === 'acesso') lista.sort((a, b) => (b.ultimo_acesso ?? '').localeCompare(a.ultimo_acesso ?? ''));
    return lista;  // 'recentes' já vem nessa ordem do banco
  }, [usuarios, ordem]);

  if (eu?.papel !== 'administrador') return <Erro>Esta página é só para administradores.</Erro>;
  if (resumo.carregando && !resumo.dados) return <Carregando />;
  if (resumo.erro) return <Erro>{resumo.erro}</Erro>;
  const totais = resumo.dados;
  const plural = (n: number, um: string, varios: string) => `${n} ${n === 1 ? um : varios}`;

  const recarregarTudo = async () => { await Promise.all([recarregar(true), resumo.recarregar(true)]); };
  const podeCarregarMais = !!usuarios && usuarios.length === limite && limite < LIMITE_MAXIMO;

  return (
    <>
      {/* 1. Topo */}
      <div className="cabeca">
        <div>
          <div className="linha-acoes">
            <h1>Usuários</h1>
            {!incluindo && (
              <button type="button" className="botao secundario pequeno" onClick={() => { setIncluindo(true); setAvisoTopo(null); }}>
                + Incluir
              </button>
            )}
          </div>
          {totais && (
            <p className="pequeno fraco" style={{ marginTop: '.3rem' }}>
              {plural(totais.todos, 'conta', 'contas')} · {plural(totais.administradores, 'admin', 'admins')}
              {' · '}{plural(totais.comissarios, 'comissário', 'comissários')} · {plural(totais.lideres, 'líder', 'líderes')}
            </p>
          )}
        </div>
      </div>

      {incluindo && (
        <FormIncluir
          onCancelar={() => setIncluindo(false)}
          onIncluir={async (novo) => {
            setAvisoTopo(null);
            if (await incluir.executar(() => adminUsuarios({ acao: 'criar', ...novo }))) {
              setAvisoTopo(`Conta de ${novo.psn_id} criada. Passe o e-mail e a senha inicial para o piloto e peça que troque a senha pelo "Esqueci a senha".`);
              setIncluindo(false);
              await recarregarTudo();
            }
          }}
          enviando={incluir.enviando}
        />
      )}
      {avisoTopo && <p className="aviso ok" role="status" style={{ marginBottom: '1rem' }}>{avisoTopo}</p>}
      {incluir.erro && <div style={{ marginBottom: '1rem' }}><Erro>{incluir.erro}</Erro></div>}

      {/* 2. Busca, filtro e ordem numa linha */}
      <div className="barra-usuarios">
        <input type="search" placeholder="Buscar por ID da PSN ou e-mail" value={busca} onChange={(e) => setBusca(e.target.value)}
          aria-label="Buscar usuários" />
        <select value={filtro ?? ''} onChange={(e) => setFiltro((e.target.value || null) as Filtro | null)} aria-label="Filtro">
          <option value="">Filtro…</option>
          {FILTROS.map((f) => (
            <option key={f.chave} value={f.chave}>Filtro: {f.nome} ({totais?.[f.chave] ?? 0})</option>
          ))}
        </select>
        <select value={ordem} onChange={(e) => setOrdem(e.target.value as Ordem)} aria-label="Ordem">
          <option value="recentes">Mais recentes</option>
          <option value="acesso">Último acesso</option>
          <option value="az">A–Z</option>
        </select>
      </div>

      {/* 3. Lista compacta + 4. folha "Gerenciar usuário" */}
      <div className="lobbies-layout">
        <div>
          {!ativo ? (
            <p className="fraco pequeno" style={{ marginTop: '1rem' }}>
              Escolha um filtro ou busque um piloto para ver a lista.
              {!!totais?.email_pendente && <> Há <b className="laranja">{plural(totais.email_pendente, 'e-mail pendente', 'e-mails pendentes')}</b>.</>}
            </p>
          ) : carregando && !usuarios ? <Carregando /> : erro ? <Erro>{erro}</Erro> : ordenados.length === 0 ? <Vazio>Nenhum usuário encontrado.</Vazio> : (
            <ul className="lista-usuarios">
              {ordenados.map((u) => (
                <li key={u.id} className={selecionado?.id === u.id ? 'selecionado' : undefined}>
                  <button type="button" onClick={() => setSelecionado(u)} aria-haspopup="dialog">
                    <Avatar caminho={u.avatar_caminho} nome={u.psn_id} tamanho={40} />
                    <span className="texto">
                      <span className="linha-acoes">
                        <b>{u.psn_id}</b>
                        {u.papel !== 'piloto' && <span className="selo">{NOME_PAPEL[u.papel]}</span>}
                        {u.plano !== 'piloto' && <span className="selo">{u.plano === 'lider' ? 'Líder' : u.plano === 'lider_plus' ? 'Líder Plus' : NOME_PLANO[u.plano].replace('Piloto ', '')}</span>}
                        {u.id === eu.id && <span className="selo">Você</span>}
                        {removida(u) && <span className="selo">Excluída</span>}
                      </span>
                      <small className="email">{u.email}</small>
                      <small className="detalhe">
                        <span>Criada {minusculo(formatarDia(u.criado_em))}</span>
                        {u.ultimo_acesso && <span>acesso {tempoRelativo(u.ultimo_acesso)}</span>}
                        {parametros.moduloPi && (
                          <span>{formatarPI(u.pi)} PI · {u.corridas_competitivas} competitiva{u.corridas_competitivas === 1 ? '' : 's'}</span>
                        )}
                        {!u.email_confirmado && <span className="alerta-ponto laranja">e-mail pendente</span>}
                        {!u.ultimo_acesso && <span className="alerta-ponto cinza">nunca entrou</span>}
                      </small>
                    </span>
                    <span className="seta" aria-hidden>›</span>
                  </button>
                </li>
              ))}
            </ul>
          )}

          {/* 5. Final da lista */}
          {ativo && podeCarregarMais && (
            <div style={{ marginTop: '1rem' }}>
              <button type="button" className="botao secundario" disabled={carregando}
                onClick={() => setLimite((l) => Math.min(l + LIMITE, LIMITE_MAXIMO))}>
                {carregando ? 'Carregando…' : 'Carregar mais'}
              </button>
            </div>
          )}
          {ativo && usuarios && usuarios.length >= LIMITE_MAXIMO && (
            <p className="pequeno muito-fraco" style={{ marginTop: '.75rem' }}>
              Mostrando os {LIMITE_MAXIMO} primeiros. Refine a busca para achar outros.
            </p>
          )}
        </div>

        {selecionado ? (
          <GerenciarUsuario key={selecionado.id} usuario={selecionado} souEu={selecionado.id === eu.id}
            verPi={parametros.moduloPi} onFechar={fechar} onMudou={recarregarTudo}
            onExcluido={async () => { fechar(); await recarregarTudo(); }} />
        ) : (
          <aside className="previa vazia" aria-hidden>Toque num usuário para gerenciar a conta aqui.</aside>
        )}
      </div>
    </>
  );
}

/**
 * Folha "Gerenciar usuário" (mesmo padrão da prévia do lobby): sobe de baixo no
 * celular e fica como painel ao lado no computador. Fecha no X, tocando fora e no Esc.
 */
function GerenciarUsuario({ usuario: u, souEu, verPi, onFechar, onMudou, onExcluido }: {
  usuario: UsuarioComFoto;
  souEu: boolean;
  verPi: boolean;
  onFechar: () => void;
  onMudou: () => Promise<void>;
  onExcluido: () => Promise<void>;
}) {
  const acao = useAcao();
  const [aviso, setAviso] = useState<string | null>(null);
  const [acessoAberto, setAcessoAberto] = useState(false);
  const folha = useRef<HTMLElement>(null);
  const arrasto = useRef<number | null>(null);
  const admin = u.papel === 'administrador';
  const excluida = removida(u);

  useEffect(() => {
    const tecla = (e: KeyboardEvent) => { if (e.key === 'Escape') onFechar(); };
    window.addEventListener('keydown', tecla);
    folha.current?.focus();
    return () => window.removeEventListener('keydown', tecla);
  }, [onFechar]);

  // Arrastar a alça para baixo fecha a folha (celular).
  const inicio = (e: TouchEvent) => { arrasto.current = e.touches[0].clientY; };
  const move = (e: TouchEvent) => {
    if (arrasto.current === null || !folha.current) return;
    folha.current.style.transform = `translateY(${Math.max(0, e.touches[0].clientY - arrasto.current)}px)`;
  };
  const fim = (e: TouchEvent) => {
    if (arrasto.current === null || !folha.current) return;
    const dy = e.changedTouches[0].clientY - arrasto.current;
    arrasto.current = null;
    folha.current.style.transform = '';
    if (dy > 90) onFechar();
  };

  const executar = async (fazer: () => Promise<unknown>, sucesso: string): Promise<boolean> => {
    setAviso(null);
    const ok = await acao.executar(fazer);
    if (ok) {
      setAviso(sucesso);
      await onMudou();
    }
    return ok;
  };

  return (
    <>
      <div className="previa-fundo" onClick={onFechar} aria-hidden />
      <aside className="previa gerenciar-usuario" ref={folha} tabIndex={-1} role="dialog" aria-label={`Gerenciar ${u.psn_id}`}>
        <div className="alca" onTouchStart={inicio} onTouchMove={move} onTouchEnd={fim} aria-hidden><i /></div>
        <button type="button" className="fechar" onClick={onFechar} aria-label="Fechar">✕</button>

        <span className="rotulo">Gerenciar usuário</span>
        <div className="gerenciar-quem">
          <Avatar caminho={u.avatar_caminho} nome={u.psn_id} tamanho={56} />
          <div className="pilha" style={{ gap: '.15rem', minWidth: 0 }}>
            <h2>{u.psn_id}</h2>
            <span className="fraco pequeno" style={{ overflowWrap: 'anywhere' }}>{u.email}</span>
            <span className="muito-fraco pequeno">
              Criada {minusculo(formatarDataHora(u.criado_em))} · {u.ultimo_acesso ? `acesso ${tempoRelativo(u.ultimo_acesso)}` : 'nunca entrou'}
            </span>
            {verPi && (
              <span className="muito-fraco pequeno">
                {formatarPI(u.pi)} PI · {u.corridas_competitivas} competitiva{u.corridas_competitivas === 1 ? '' : 's'}
              </span>
            )}
          </div>
        </div>

        {aviso && <p className="aviso ok" role="status">{aviso}</p>}
        {acao.erro && <Erro>{acao.erro}</Erro>}

        {excluida && (
          <p className="fraco pequeno">
            Conta excluída a pedido do piloto: dados pessoais apagados e login bloqueado. Os resultados continuam, com o nome {u.psn_id}.
          </p>
        )}

        {!excluida && !u.email_confirmado && (
          <div className="gerenciar-item">
            <span><b>E-mail não confirmado</b><small>Para quem não consegue abrir o link de confirmação.</small></span>
            <BotaoConfirmar classe="botao secundario pequeno" desabilitado={acao.enviando} confirmar="Confirmar mesmo"
              onConfirmar={() => executar(() => adminUsuarios({ acao: 'confirmar_email', id: u.id }),
                `E-mail de ${u.psn_id} confirmado. Ele já pode entrar com o e-mail e a senha dele.`)}>
              Confirmar e-mail
            </BotaoConfirmar>
          </div>
        )}

        {!excluida && !admin && !souEu && (
          <label className="gerenciar-item">
            <span><b>Papel</b><small>Comissário cuida de resultados pendentes e correções.</small></span>
            <select value={u.papel} disabled={acao.enviando} style={{ width: 'auto' }}
              onChange={(e) => {
                const comissario = e.target.value === 'supervisor';
                executar(() => rpc('definir_supervisor', { p_piloto: u.id, p_supervisor: comissario }),
                  `${u.psn_id} agora é ${comissario ? 'comissário' : 'piloto'}.`);
              }}>
              <option value="piloto">Piloto</option>
              <option value="supervisor">Comissário</option>
            </select>
          </label>
        )}

        {!excluida && !admin && (
          <label className="gerenciar-item">
            <span><b>Plano</b><small>Líder do Paddock pode criar um paddock; sair desse plano suspende o paddock dele.</small></span>
            <select value={u.plano} disabled={acao.enviando} style={{ width: 'auto' }}
              onChange={(e) => {
                const plano = e.target.value as Plano;
                const suspende = ehPlanoLider(u.plano) && !ehPlanoLider(plano);
                executar(() => rpc('definir_plano', { p_piloto: u.id, p_plano: plano }),
                  `${u.psn_id} agora está no plano ${NOME_PLANO[plano]}${suspende ? ' (o paddock dele foi suspenso)' : ''}.`);
              }}>
              {PLANOS.map((p) => <option key={p} value={p}>{NOME_PLANO[p]}</option>)}
            </select>
          </label>
        )}

        {!excluida && !admin && (
          <div className="pilha" style={{ gap: '.5rem' }}>
            <div className="gerenciar-item">
              <span><b>Senha e e-mail</b><small>Senha nova ou e-mail de login digitado errado.</small></span>
              <button type="button" className="botao secundario pequeno" aria-expanded={acessoAberto}
                onClick={() => setAcessoAberto(!acessoAberto)}>
                {acessoAberto ? 'Fechar' : 'Trocar senha e e-mail'}
              </button>
            </div>
            {acessoAberto && (
              <FormAcesso usuario={u} enviando={acao.enviando} onFechar={() => setAcessoAberto(false)}
                onSenha={(senha) => executar(() => adminUsuarios({ acao: 'definir_senha', id: u.id, senha }),
                  `Senha de ${u.psn_id} definida: ${senha} (passe para ele e peça que troque em Perfil → Trocar senha).`)}
                onEmail={(email) => executar(() => adminUsuarios({ acao: 'trocar_email', id: u.id, email }),
                  `E-mail de ${u.psn_id} trocado para ${email} (já confirmado). A senha continua a mesma.`)} />
            )}
          </div>
        )}

        <div><Link to={`/piloto/${u.id}`} className="botao secundario">Ver perfil</Link></div>

        {!excluida && !admin && !souEu && (
          <div className="zona-perigo">
            <span className="rotulo">Zona de perigo</span>
            <small className="fraco">
              Para pedidos de exclusão (LGPD). Conta sem histórico é apagada inteira. Com histórico, apaga e-mail, foto,
              banner, frase e avisos, bloqueia o login e mantém os resultados com o nome "Removido-…" (o PI dos outros não muda).
              Lobbies futuros em que ele é host são cancelados. Não dá para desfazer.
            </small>
            <div>
              <BotaoConfirmar classe="botao perigo pequeno" desabilitado={acao.enviando} confirmar={`Excluir ${u.psn_id}`}
                onConfirmar={async () => {
                  setAviso(null);
                  if (await acao.executar(() => adminUsuarios({ acao: 'excluir', id: u.id }))) await onExcluido();
                }}>
                Excluir conta
              </BotaoConfirmar>
            </div>
          </div>
        )}
      </aside>
    </>
  );
}

const FORMATO_PSN = /^[A-Za-z][A-Za-z0-9_-]{2,15}$/;
const FORMATO_EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

function FormIncluir({ onIncluir, onCancelar, enviando }: {
  onIncluir: (novo: { psn_id: string; nome_gt7: string; email: string; senha: string }) => void;
  onCancelar: () => void;
  enviando: boolean;
}) {
  const [psn, setPsn] = useState('');
  const [nomeGt7, setNomeGt7] = useState('');
  const [email, setEmail] = useState('');
  const [senha, setSenha] = useState('');
  const psnOk = FORMATO_PSN.test(psn.trim());
  const nomeGt7Ok = cumpre(requisitosNomeGt7(nomeGt7));
  const emailOk = FORMATO_EMAIL.test(email.trim());
  const senhaOk = senha.length >= 8 && /[A-Za-z]/.test(senha) && /\d/.test(senha);

  const enviar = (e: FormEvent) => {
    e.preventDefault();
    if (psnOk && nomeGt7Ok && emailOk && senhaOk) onIncluir({ psn_id: psn.trim(), nome_gt7: normalizarNomeGt7(nomeGt7), email: email.trim(), senha });
  };

  return (
    <form className="caixa pilha" onSubmit={enviar} style={{ marginBottom: '1.25rem' }}>
      <strong>Nova conta</strong>
      <div className="grade-2">
        <label className="campo">
          <span>ID da PSN</span>
          <input value={psn} onChange={(e) => setPsn(e.target.value)} maxLength={16} autoCapitalize="off" spellCheck={false} required />
          <small className={psn && !psnOk ? 'invalido' : undefined}>Exatamente o ID da conta da PlayStation.</small>
        </label>
        <label className="campo">
          <span>Nome no GT7</span>
          <input value={nomeGt7} onChange={(e) => setNomeGt7(e.target.value)} maxLength={NOME_GT7_MAX + 10} autoCapitalize="off" spellCheck={false} required />
          <small className={nomeGt7 && !nomeGt7Ok ? 'invalido' : undefined}>Como aparece no resultado do GT7. Até {NOME_GT7_MAX} caracteres, sem ; nem vírgula.</small>
        </label>
        <label className="campo">
          <span>E-mail</span>
          <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoCapitalize="off" required />
          <small className={email && !emailOk ? 'invalido' : undefined}>Qualquer e-mail válido do piloto.</small>
        </label>
      </div>
      <label className="campo">
        <span>Senha inicial</span>
        <input value={senha} onChange={(e) => setSenha(e.target.value)} autoComplete="new-password" required />
        <small className={senha && !senhaOk ? 'invalido' : undefined}>
          Pelo menos 8 caracteres, com uma letra e um número. O e-mail já fica confirmado; peça ao piloto para trocar a senha depois.
        </small>
      </label>
      <div className="linha-acoes">
        <button className="botao" disabled={enviando || !psnOk || !nomeGt7Ok || !emailOk || !senhaOk}>{enviando ? 'Criando…' : 'Criar conta'}</button>
        <button type="button" className="botao secundario" onClick={onCancelar}>Cancelar</button>
      </div>
    </form>
  );
}

/** Palavras para gerar senhas fáceis de passar por mensagem (palavra + 3 números). */
const PALAVRAS = ['Largada', 'Curva', 'Pista', 'Boxe', 'Volta', 'Motor', 'Turbo', 'Pneu', 'Grid', 'Chicane', 'Podio', 'Reta'];

function senhaFacil(): string {
  const palavra = PALAVRAS[Math.floor(Math.random() * PALAVRAS.length)];
  const numero = String(Math.floor(Math.random() * 900) + 100);
  return (palavra + numero).padEnd(8, '0');
}

/** Administrador define uma senha nova ou troca o e-mail de login de uma conta. */
function FormAcesso({ usuario, enviando, onSenha, onEmail, onFechar }: {
  usuario: Usuario;
  enviando: boolean;
  onSenha: (senha: string) => Promise<boolean>;
  onEmail: (email: string) => Promise<boolean>;
  onFechar: () => void;
}) {
  const [senha, setSenha] = useState(senhaFacil);
  const [email, setEmail] = useState(usuario.email);
  const senhaOk = senha.length >= 8 && /[A-Za-z]/.test(senha) && /\d/.test(senha);
  const emailLimpo = email.trim().toLowerCase();
  const emailOk = FORMATO_EMAIL.test(emailLimpo) && emailLimpo !== usuario.email.toLowerCase();

  return (
    <div className="caixa pilha">
      <form className="pilha" style={{ gap: '.4rem' }}
        onSubmit={async (e) => { e.preventDefault(); if (senhaOk && await onSenha(senha)) onFechar(); }}>
        <label className="campo">
          <span>Nova senha de {usuario.psn_id}</span>
          <span className="linha-acoes">
            <input value={senha} onChange={(e) => setSenha(e.target.value)} autoComplete="off" spellCheck={false}
              style={{ flex: 1, minWidth: '10rem' }} />
            <button type="button" className="link-botao" onClick={() => setSenha(senhaFacil())}>Gerar outra</button>
          </span>
          <small className={senha && !senhaOk ? 'invalido' : undefined}>
            Pelo menos 8 caracteres, com uma letra e um número. A senha antiga para de valer.
          </small>
        </label>
        <div><button className="botao secundario pequeno" disabled={enviando || !senhaOk}>Definir senha</button></div>
      </form>

      <form className="pilha" style={{ gap: '.4rem' }}
        onSubmit={async (e) => { e.preventDefault(); if (emailOk && await onEmail(emailLimpo)) onFechar(); }}>
        <label className="campo">
          <span>E-mail de login</span>
          <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoCapitalize="off" spellCheck={false} />
          <small>O novo e-mail já fica confirmado; o piloto entra com ele e a mesma senha.</small>
        </label>
        <div className="linha-acoes">
          <button className="botao secundario pequeno" disabled={enviando || !emailOk}>Trocar e-mail</button>
          <button type="button" className="link-botao" onClick={onFechar}>Fechar</button>
        </div>
      </form>
    </div>
  );
}
