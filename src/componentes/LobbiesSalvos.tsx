import { useState, type KeyboardEvent } from 'react';
import { useAcao } from '../lib/usarDados';
import { NOME_MODELO_MAX, excluirLobbySalvo, renomearLobbySalvo, resumoLobbySalvo, type LobbySalvo, type LobbySalvoDoPaddock } from '../lib/lobbiesSalvos';
import { nomeCurtoDaPista } from '../lib/pistas';
import { BotaoConfirmar, Erro } from './comuns';
import { useSessao } from '../lib/sessao';

/** Enter no campo salva (sem enviar o formulário em volta). */
const aoEnter = (fazer: () => void) => (e: KeyboardEvent<HTMLInputElement>) => {
  if (e.key === 'Enter') { e.preventDefault(); fazer(); }
};

/**
 * "Usar modelo" (seção 37): os lobbies salvos do piloto, recolhidos no topo do Criar lobby.
 * Usar preenche o formulário; renomear e excluir ficam em cada linha. Embaixo, os moldes que o
 * líder dividiu com o moderador (seção 37.9), só com "Usar".
 */
export function ListaLobbiesSalvos({ lista, doPaddock = [], limite, onUsar, onMudou, aberta }: {
  lista: LobbySalvo[];
  /** Moldes do líder para o paddock em que sou moderador. */
  doPaddock?: LobbySalvoDoPaddock[];
  /** null = sem limite (administrador). */
  limite: number | null;
  onUsar: (modelo: LobbySalvo) => void;
  onMudou: () => void;
  /** Começa aberta (atalho "Lobbies salvos" do Início). */
  aberta?: boolean;
}) {
  const { piloto } = useSessao();
  const { enviando, erro, executar } = useAcao();
  const [renomeando, setRenomeando] = useState<string | null>(null);
  const [novoNome, setNovoNome] = useState('');
  const [usado, setUsado] = useState<string | null>(null);

  const renomear = async (id: string) => {
    if (await executar(() => renomearLobbySalvo(id, novoNome.trim()))) { setRenomeando(null); onMudou(); }
  };
  const excluir = async (id: string) => {
    if (await executar(() => excluirLobbySalvo(id))) onMudou();
  };

  return (
    <details className="cl-carros cl-modelos" open={aberta || undefined}>
      <summary>
        Usar modelo: <b>{lista.length > 0 || doPaddock.length === 0
          ? <>{lista.length} {lista.length === 1 ? 'lobby salvo' : 'lobbies salvos'}{limite !== null && ` de ${limite}`}</> : null}
          {lista.length > 0 && doPaddock.length > 0 && ' · '}
          {doPaddock.length > 0 && `${doPaddock.length} do paddock`}</b>
      </summary>
      {lista.map((m) => (
        <div key={m.id} className={`cl-modelo${m.pode_usar ? '' : ' travado'}`}>
          {renomeando === m.id ? (
            <div className="cl-modelo-nome">
              <input value={novoNome} onChange={(e) => setNovoNome(e.target.value)} maxLength={NOME_MODELO_MAX}
                aria-label="Nome do modelo" autoFocus onKeyDown={aoEnter(() => renomear(m.id))} />
              <div className="linha-acoes">
                <button type="button" className="botao pequeno" disabled={enviando || novoNome.trim().length < 3}
                  onClick={() => renomear(m.id)}>Salvar</button>
                <button type="button" className="link-botao" onClick={() => setRenomeando(null)}>Voltar</button>
              </div>
            </div>
          ) : (
            <>
              <div className="cl-modelo-nome">
                <b>{m.nome}</b>
                <small>{resumoLobbySalvo(m, nomeCurtoDaPista)}</small>
                {!m.pode_usar && <small className="cl-falta">Guardado, mas fora do limite do seu plano.</small>}
              </div>
              <div className="linha-acoes">
                <button type="button" className="botao pequeno" disabled={!m.pode_usar}
                  onClick={() => { onUsar(m); setUsado(m.id); }}>
                  {usado === m.id ? 'Usado ✓' : 'Usar'}
                </button>
                <button type="button" className="link-botao" onClick={() => { setRenomeando(m.id); setNovoNome(m.nome); }}>Renomear</button>
                <BotaoConfirmar classe="link-botao perigo" confirmar="Excluir mesmo" desabilitado={enviando} onConfirmar={() => excluir(m.id)}>
                  Excluir
                </BotaoConfirmar>
              </div>
            </>
          )}
        </div>
      ))}
      {gruposDoPaddock(doPaddock).map(([sigla, grupo]) => (
        <div key={sigla} className="cl-modelos-paddock">
          <span className="rotulo-linha">🔒 {sigla} · do líder {grupo[0].lider_psn}</span>
          {grupo.map((m) => (
            <div key={m.id} className={`cl-modelo${m.pode_usar ? '' : ' travado'}`}>
              <div className="cl-modelo-nome">
                <b>{m.nome}</b>
                <small>{resumoLobbySalvo(m, nomeCurtoDaPista)}</small>
                {!m.pode_usar && <small className="cl-falta">Guardado, mas fora do limite do plano do líder.</small>}
              </div>
              <div className="linha-acoes">
                <button type="button" className="botao pequeno" disabled={!m.pode_usar}
                  onClick={() => { onUsar(m); setUsado(m.id); }}>
                  {usado === m.id ? 'Usado ✓' : 'Usar'}
                </button>
              </div>
            </div>
          ))}
        </div>
      ))}
      {erro && <Erro>{erro}</Erro>}
      <small className="muito-fraco">
        Usar preenche o formulário com o que foi salvo. Data, horário e código da sala você informa de novo.
        {piloto?.lider_paddock && lista.some((m) => m.paddock_id) && ' Os modelos salvos para o seu paddock também ficam com os moderadores que criam lobby.'}
      </small>
    </details>
  );
}

/** Moldes do paddock agrupados pela sigla, na ordem em que vieram. */
function gruposDoPaddock(lista: LobbySalvoDoPaddock[]): [string, LobbySalvoDoPaddock[]][] {
  const grupos = new Map<string, LobbySalvoDoPaddock[]>();
  for (const m of lista) grupos.set(m.paddock_sigla, [...(grupos.get(m.paddock_sigla) ?? []), m]);
  return [...grupos];
}

/**
 * "Salvar como modelo" / "Salvar este lobby" (seção 37): pede só o nome do modelo.
 * `travado` explica o que falta para poder salvar.
 */
export function SalvarModelo({ rotulo, sugestao, travado, onSalvar }: {
  rotulo: string;
  sugestao: string;
  travado?: string | null;
  onSalvar: (nome: string) => Promise<unknown>;
}) {
  const { enviando, erro, setErro, executar } = useAcao();
  const [aberto, setAberto] = useState(false);
  const [nome, setNome] = useState('');
  const [salvo, setSalvo] = useState<string | null>(null);

  const salvar = async () => {
    const limpo = nome.trim();
    if (limpo.length < 3 || enviando) return;
    if (await executar(() => onSalvar(limpo))) { setSalvo(limpo); setAberto(false); }
  };

  if (!aberto) {
    return (
      <div className="cl-salvar-modelo">
        <button type="button" className="link-botao" disabled={!!travado}
          onClick={() => { setNome(sugestao.trim().slice(0, NOME_MODELO_MAX)); setSalvo(null); setErro(null); setAberto(true); }}>
          {rotulo}
        </button>
        {travado ? <small className="muito-fraco">{travado}</small>
          : salvo && <small className="cl-salvo" role="status">Modelo "{salvo}" salvo.</small>}
      </div>
    );
  }
  return (
    <div className="cl-salvar-modelo aberto">
      <label className="campo">
        <span>Nome do modelo</span>
        <input value={nome} onChange={(e) => setNome(e.target.value)} maxLength={NOME_MODELO_MAX} autoFocus
          placeholder="Ex.: Gr.3 de quinta" onKeyDown={aoEnter(salvar)} />
        <small>De 3 a {NOME_MODELO_MAX} caracteres. Guarda tudo, menos data, horário e código da sala.</small>
      </label>
      {erro && <Erro>{erro}</Erro>}
      <div className="linha-acoes">
        <button type="button" className="botao pequeno" disabled={enviando || nome.trim().length < 3} onClick={salvar}>
          {enviando ? 'Salvando…' : 'Salvar modelo'}
        </button>
        <button type="button" className="link-botao" onClick={() => setAberto(false)}>Voltar</button>
      </div>
    </div>
  );
}
