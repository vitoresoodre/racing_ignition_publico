import { useMemo, useState, type FormEvent } from 'react';
import { Link } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDia, formatarDataHora } from '../lib/formato';
import { MOTIVOS_SUSPENSAO } from '../lib/paddock';
import type { EstadoPaddock } from '../lib/tipos';
import { Carregando, Erro, LinkPiloto, Vazio } from '../componentes/comuns';
import { Escudo } from '../componentes/Escudo';

interface LinhaAdmin {
  id: string;
  nome: string;
  sigla: string;
  escudo_caminho: string | null;
  estado: EstadoPaddock;
  lider_id: string;
  lider_psn: string;
  membros: number;
  criado_em: string;
  motivo_suspensao: string | null;
  suspenso_em: string | null;
  arquivado_em: string | null;
  restauravel_ate: string | null;
}

const NOME_ESTADO: Record<EstadoPaddock, string> = { ativo: 'Ativo', suspenso: 'Suspenso', arquivado: 'Arquivado' };

/** Tela Paddocks (só administrador): todos os paddocks; suspender, reativar e restaurar. */
export function AdminPaddocks() {
  const { piloto, parametros } = useSessao();
  const { dados: lista, erro, carregando, recarregar } = useDados(
    async () => (dados(await supabase.rpc('admin_listar_paddocks')) ?? []) as LinhaAdmin[],
    [],
  );
  const [filtro, setFiltro] = useState<EstadoPaddock | 'todos'>('todos');
  const [suspendendo, setSuspendendo] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const acao = useAcao();

  const filtrados = useMemo(() => (lista ?? []).filter((p) => filtro === 'todos' || p.estado === filtro), [lista, filtro]);

  if (piloto?.papel !== 'administrador') return <Erro>Esta página é só para o administrador.</Erro>;
  if (carregando && !lista) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;

  const executar = async (fn: () => Promise<unknown>, sucesso: string) => {
    setAviso(null);
    if (await acao.executar(fn)) {
      setAviso(sucesso);
      setSuspendendo(null);
      await recarregar(true);
    }
  };

  const liberacao = ['só o administrador vê', 'teste fechado: administrador, líderes e membros', 'liberado para todos'][parametros.moduloPaddock] ?? '';

  return (
    <>
      <div className="cabeca">
        <div>
          <h1>Paddocks</h1>
          <p className="pequeno fraco">{lista?.length ?? 0} paddock{lista?.length === 1 ? '' : 's'} · Paddock {liberacao}</p>
        </div>
        <Link to="/paddocks" className="botao secundario">Menu Paddock</Link>
      </div>

      <div className="segmentos" role="group" aria-label="Estado" style={{ marginBottom: '1rem' }}>
        {(['todos', 'ativo', 'suspenso', 'arquivado'] as const).map((e) => (
          <button key={e} type="button" aria-pressed={filtro === e} onClick={() => setFiltro(e)}>
            {e === 'todos' ? 'Todos' : NOME_ESTADO[e]}
          </button>
        ))}
      </div>

      {aviso && <p className="aviso ok" role="status" style={{ marginBottom: '1rem' }}>{aviso}</p>}
      {acao.erro && <div style={{ marginBottom: '1rem' }}><Erro>{acao.erro}</Erro></div>}

      {filtrados.length === 0 ? <Vazio>Nenhum paddock.</Vazio> : (
        <ul className="usuarios">
          {filtrados.map((p) => {
            const restauravel = p.estado === 'arquivado' && p.restauravel_ate && new Date(p.restauravel_ate).getTime() > Date.now();
            return (
              <li key={p.id}>
                <div className="quem com-escudo">
                  <Escudo caminho={p.escudo_caminho} sigla={p.sigla} tamanho={40} />
                  <span className="pilha" style={{ gap: '.15rem' }}>
                    <span className="linha-acoes">
                      <Link to={`/paddock/${p.id}`} className="nome">{p.nome}</Link>
                      <span className="selo">{p.sigla}</span>
                      <span className={`selo estado-${p.estado}`}>{NOME_ESTADO[p.estado]}</span>
                    </span>
                    <span className="detalhe">
                      <span>Líder <LinkPiloto id={p.lider_id} psn={p.lider_psn} /></span>
                      <span>{p.membros} membro{p.membros === 1 ? '' : 's'}</span>
                      <span>Criado {formatarDia(p.criado_em).replace(/^(Hoje|Ontem|Amanhã)/, (x) => x.toLowerCase())}</span>
                    </span>
                    {p.estado === 'suspenso' && <span className="alerta pequeno">Motivo: {p.motivo_suspensao}</span>}
                    {p.estado === 'arquivado' && (
                      <span className="alerta pequeno">
                        {restauravel ? `Pode ser restaurado até ${formatarDataHora(p.restauravel_ate!)}` : 'Prazo para restaurar encerrado'}
                      </span>
                    )}
                  </span>
                </div>
                <div className="acoes linha-acoes">
                  {p.estado === 'ativo' && suspendendo !== p.id && (
                    <button type="button" className="botao perigo pequeno" onClick={() => setSuspendendo(p.id)}>Suspender</button>
                  )}
                  {p.estado === 'suspenso' && (
                    <button type="button" className="botao secundario pequeno" disabled={acao.enviando}
                      onClick={() => executar(() => rpc('reativar_paddock', { p_paddock: p.id }), `${p.nome} reativado.`)}>
                      Reativar
                    </button>
                  )}
                  {restauravel && (
                    <button type="button" className="botao secundario pequeno" disabled={acao.enviando}
                      onClick={() => executar(() => rpc('restaurar_paddock', { p_paddock: p.id }), `${p.nome} restaurado.`)}>
                      Restaurar
                    </button>
                  )}
                </div>
                {suspendendo === p.id && (
                  <FormSuspender enviando={acao.enviando} onCancelar={() => setSuspendendo(null)}
                    onSuspender={(motivo) => executar(() => rpc('suspender_paddock', { p_paddock: p.id, p_motivo: motivo }),
                      `${p.nome} suspenso. Os lobbies marcados foram cancelados.`)} />
                )}
              </li>
            );
          })}
        </ul>
      )}
    </>
  );
}

function FormSuspender({ enviando, onSuspender, onCancelar }: {
  enviando: boolean; onSuspender: (motivo: string) => void; onCancelar: () => void;
}) {
  const [escolha, setEscolha] = useState(MOTIVOS_SUSPENSAO[0]);
  const [outro, setOutro] = useState('');
  const motivo = escolha === 'Outro' ? outro.trim() : escolha;
  const enviar = (e: FormEvent) => { e.preventDefault(); if (motivo) onSuspender(motivo); };
  return (
    <form className="caixa pilha" onSubmit={enviar} style={{ gridColumn: '1 / -1' }}>
      <label className="campo">
        <span>Motivo da suspensão</span>
        <select value={escolha} onChange={(e) => setEscolha(e.target.value)}>
          {[...MOTIVOS_SUSPENSAO, 'Outro'].map((m) => <option key={m}>{m}</option>)}
        </select>
      </label>
      {escolha === 'Outro' && (
        <label className="campo">
          <span>Qual?</span>
          <input value={outro} onChange={(e) => setOutro(e.target.value)} maxLength={200} autoFocus />
        </label>
      )}
      <small className="muito-fraco">
        Os lobbies que ainda não começaram são cancelados, com aviso. Os membros não abrem o paddock; líder e moderadores veem o motivo.
      </small>
      <div className="linha-acoes">
        <button className="botao perigo" disabled={enviando || !motivo}>Suspender</button>
        <button type="button" className="botao secundario" onClick={onCancelar}>Cancelar</button>
      </div>
    </form>
  );
}
