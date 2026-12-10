import { useState, type FormEvent } from 'react';
import { Link, useParams } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDataHora, formatarDelta } from '../lib/formato';
import {
  MULTIPLICADORES, carregarEvento, carregarEventos, carregarSeries, lobbiesDaSerie, lobbiesParaEvento, rodadaAtual,
  textoMultiplicador, type Evento, type EventoSerie,
} from '../lib/eventos';
import type { LobbyStatus } from '../lib/tipos';
import { BotaoConfirmar, Carregando, Erro, LinkPiloto, Status, Vazio } from '../componentes/comuns';
import { Avatar } from '../componentes/Avatar';

/** Tela Eventos (só administrador; seção 42): lista, criar e alterar. */
export function AdminEventos() {
  const { piloto } = useSessao();
  const { dados: d, erro, carregando, recarregar } = useDados(async () => {
    const [avulsos, series] = await Promise.all([carregarEventos(), carregarSeries()]);
    return { avulsos, series };
  }, []);
  const lista = d?.avulsos;
  // null = fechado; 'novo' ou o evento em edição.
  const [editando, setEditando] = useState<Evento | 'novo' | null>(null);
  const [editandoSerie, setEditandoSerie] = useState<EventoSerie | 'nova' | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);

  if (!ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;
  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;

  const salvo = async (texto: string) => {
    setEditando(null);
    setEditandoSerie(null);
    setAviso(texto);
    await recarregar(true);
  };

  return (
    <>
      <div className="cabeca">
        <div>
          <h1>Eventos</h1>
          <p className="pequeno fraco">Série de competitivas em que os pontos da posição valem mais. Quem soma mais pontos ganha a insígnia do evento.</p>
        </div>
      </div>

      {aviso && <p className="aviso ok" role="status" style={{ marginBottom: '1rem' }}>{aviso}</p>}

      {editandoSerie && (
        <FormSerie key={editandoSerie === 'nova' ? 'nova' : editandoSerie.id} serie={editandoSerie === 'nova' ? null : editandoSerie}
          onCancelar={() => setEditandoSerie(null)} onSalvo={salvo} />
      )}

      {!editando && !editandoSerie && (
        <section style={{ marginBottom: '1.5rem' }}>
          <div className="cabeca">
            <div>
              <h2 style={{ margin: 0 }}>Eventos fixos</h2>
              <p className="pequeno fraco">Ficam salvos (Coruja, Endurance, Fórmula 1…). Cada turno é uma rodada: inclua as corridas ao longo do turno. A rodada fecha sozinha com o turno, e o campeão ganha a insígnia e a faixa na carta até o fim do turno seguinte.</p>
            </div>
            <button type="button" className="botao" onClick={() => { setAviso(null); setEditandoSerie('nova'); }}>Novo evento fixo</button>
          </div>
          {d?.series.length ? (
            <ul className="usuarios">
              {d.series.map((s) => {
                const atual = rodadaAtual(s);
                return (
                  <li key={s.id}>
                    <div className="quem">
                      <span className="linha-acoes">
                        <span className="nome">{s.nome}</span>
                        <span className="selo evento">{textoMultiplicador(s.multiplicador)}</span>
                      </span>
                      <span className="detalhe">
                        {atual
                          ? <span>Rodada do Turno {atual.turno_numero}: {atual.lobbies} {atual.lobbies === 1 ? 'corrida' : 'corridas'}</span>
                          : <span>Nenhuma rodada aberta</span>}
                      </span>
                      {s.rodadas.length > 0 && (
                        <span className="detalhe">
                          {s.rodadas.map((r) => (
                            <Link key={r.id} to={`/evento/${r.id}`}>Turno {r.turno_numero}{r.encerrado_em ? ' · encerrada' : ''}</Link>
                          ))}
                        </span>
                      )}
                    </div>
                    <div className="acoes linha-acoes">
                      {atual && <Link to={`/evento/${atual.id}`} className="botao secundario pequeno">Abrir</Link>}
                      <button type="button" className="botao secundario pequeno" onClick={() => { setAviso(null); setEditandoSerie(s); }}>Corridas e ajustes</button>
                    </div>
                  </li>
                );
              })}
            </ul>
          ) : <Vazio>Nenhum evento fixo ainda.</Vazio>}
        </section>
      )}

      {!editandoSerie && (
        <div className="cabeca">
          <div>
            <h2 style={{ margin: 0 }}>Eventos avulsos</h2>
            <p className="pequeno fraco">Um evento só, encerrado por você depois da última corrida.</p>
          </div>
          {!editando && <button type="button" className="botao secundario" onClick={() => { setAviso(null); setEditando('novo'); }}>Novo evento avulso</button>}
        </div>
      )}

      {editando && (
        <FormEvento key={editando === 'novo' ? 'novo' : editando.id} evento={editando === 'novo' ? null : editando}
          onCancelar={() => setEditando(null)} onSalvo={salvo} />
      )}

      {!editando && !editandoSerie && (lista?.length ? (
        <ul className="usuarios">
          {lista.map((e) => (
            <li key={e.id}>
              <div className="quem">
                <span className="linha-acoes">
                  <Link to={`/evento/${e.id}`} className="nome">{e.nome}</Link>
                  <span className="selo evento">{textoMultiplicador(e.multiplicador)}</span>
                  {e.encerrado_em && <span className="selo">Encerrado</span>}
                </span>
                <span className="detalhe">
                  <span>{e.lobbies} {e.lobbies === 1 ? 'corrida' : 'corridas'}</span>
                  <span>Criado em {formatarDataHora(e.criado_em)}</span>
                </span>
              </div>
              <div className="acoes linha-acoes">
                <Link to={`/evento/${e.id}`} className="botao secundario pequeno">Abrir</Link>
                <button type="button" className="botao secundario pequeno" onClick={() => { setAviso(null); setEditando(e); }}>Alterar</button>
              </div>
            </li>
          ))}
        </ul>
      ) : <Vazio>Nenhum evento avulso ainda.</Vazio>)}
    </>
  );
}

function FormEvento({ evento, onSalvo, onCancelar }: {
  evento: Evento | null; onSalvo: (aviso: string) => void; onCancelar: () => void;
}) {
  const id = evento?.id ?? null;
  const { dados: d, erro, carregando } = useDados(async () => {
    const [disponiveis, atual] = await Promise.all([lobbiesParaEvento(id), id ? carregarEvento(id) : null]);
    return { disponiveis, doEvento: atual?.lobbies ?? [] };
  }, [id]);
  const [nome, setNome] = useState(evento?.nome ?? '');
  const [multiplicador, setMultiplicador] = useState(evento ? Number(evento.multiplicador) : 2);
  // null = ainda não mexeu: valem os que já estão no evento.
  const [marcados, setMarcados] = useState<string[] | null>(null);
  const acao = useAcao();
  const pontosMaximo = useSessao().parametros.pi.pontosMaximo;

  if (carregando && !d) return <Carregando />;
  if (erro || !d) return <Erro>{erro ?? 'Não foi possível carregar os lobbies.'}</Erro>;

  const encerrado = !!evento?.encerrado_em;
  const noEvento = new Set(d.doEvento.map((l) => l.id));
  // Os que já começaram ficam no evento, sem caixa de marcar.
  const travados = d.doEvento.filter((l) => !d.disponiveis.some((x) => x.id === l.id));
  const escolhidos = marcados ?? d.disponiveis.filter((l) => noEvento.has(l.id)).map((l) => l.id);
  const alternar = (lobbyId: string) => setMarcados(escolhidos.includes(lobbyId)
    ? escolhidos.filter((x) => x !== lobbyId) : [...escolhidos, lobbyId]);
  const opcoes = MULTIPLICADORES.includes(multiplicador) ? MULTIPLICADORES : [...MULTIPLICADORES, multiplicador].sort((a, b) => a - b);
  const multiplicadorTravado = encerrado || travados.some((l) => l.estado !== 'cancelado');

  const enviar = async (e: FormEvent) => {
    e.preventDefault();
    const ok = await acao.executar(() => rpc('salvar_evento', {
      p_evento: id, p_nome: nome.trim(), p_multiplicador: multiplicador, p_lobbies: encerrado ? [] : escolhidos,
    }));
    if (ok) onSalvo(evento ? `${nome.trim()} alterado.` : `${nome.trim()} criado. Os pilotos dos lobbies foram avisados.`);
  };
  const excluir = async () => {
    if (await acao.executar(() => rpc('excluir_evento', { p_evento: id }))) onSalvo(`${evento!.nome} excluído.`);
  };

  const linha = (l: LobbyStatus) => (
    <span className="ev-lobby">
      <b>{l.nome}</b>
      <small className="muito-fraco">{l.pista} · {formatarDataHora(l.horario_largada)} · {l.categoria ?? 'Carro livre'} · {l.inscritos}/{l.vagas}</small>
    </span>
  );

  return (
    <form className="caixa pilha" onSubmit={enviar} style={{ marginBottom: '1rem' }}>
      <h2 style={{ margin: 0 }}>{evento ? 'Alterar evento' : 'Novo evento'}</h2>
      <label className="campo">
        <span>Nome do evento</span>
        <input value={nome} onChange={(e) => setNome(e.target.value)} minLength={3} maxLength={60} required autoFocus={!evento}
          placeholder="Ex.: Ignition 500" />
        <small>É o nome da insígnia que o vencedor ganha no perfil.</small>
      </label>

      <div className="campo">
        <span>Pontos da posição valem</span>
        <div className="segmentos" role="group" aria-label="Multiplicador">
          {opcoes.map((m) => (
            <button key={m} type="button" aria-pressed={multiplicador === m} disabled={multiplicadorTravado && multiplicador !== m}
              onClick={() => setMultiplicador(m)}>
              {textoMultiplicador(m)}
            </button>
          ))}
        </div>
        <small>
          {multiplicadorTravado ? 'Não muda mais: uma corrida do evento já começou. '
            : `Com ${textoMultiplicador(multiplicador)}, o 1º leva ${formatarDelta(pontosMaximo * multiplicador)} em vez de ${formatarDelta(pontosMaximo)}. `}
          DNF, DSQ e DNS continuam iguais.
        </small>
      </div>

      {!encerrado && (
        <fieldset className="ev-lobbies">
          <legend>Corridas do evento</legend>
          {d.disponiveis.length === 0 && travados.length === 0 && (
            <p className="fraco">Nenhuma competitiva agendada. Crie os lobbies primeiro e volte para marcar.</p>
          )}
          {travados.map((l) => (
            <div key={l.id} className="opcao ev-travado">{linha(l)}<span className="selo">{l.estado === 'cancelado' ? 'Cancelado' : 'Já começou'}</span></div>
          ))}
          {d.disponiveis.map((l) => (
            <label key={l.id} className="opcao">
              <input type="checkbox" checked={escolhidos.includes(l.id)} onChange={() => alternar(l.id)} />
              {linha(l)}
            </label>
          ))}
          <small className="muito-fraco">
            Só competitiva que ainda não começou e que não está em outro evento. Quem está no grid ou na fila é avisado ao entrar ou sair do evento.
          </small>
        </fieldset>
      )}
      {encerrado && <p className="pequeno fraco">Evento encerrado: só o nome pode mudar.</p>}

      {acao.erro && <Erro>{acao.erro}</Erro>}
      <div className="linha-acoes">
        <button className="botao" disabled={acao.enviando || nome.trim().length < 3}>{evento ? 'Salvar' : 'Criar evento'}</button>
        <button type="button" className="botao secundario" onClick={onCancelar}>Cancelar</button>
        {evento && !multiplicadorTravado && (
          <BotaoConfirmar confirmar="Excluir mesmo" desabilitado={acao.enviando} onConfirmar={excluir}>Excluir evento</BotaoConfirmar>
        )}
      </div>
    </form>
  );
}

/** Evento fixo (seção 42.7): nome, multiplicador e as corridas das rodadas abertas. */
function FormSerie({ serie, onSalvo, onCancelar }: {
  serie: EventoSerie | null; onSalvo: (aviso: string) => void; onCancelar: () => void;
}) {
  const id = serie?.id ?? null;
  const { dados: d, erro, carregando } = useDados(async () => {
    const abertas = (serie?.rodadas ?? []).filter((r) => !r.encerrado_em).map((r) => r.id);
    const [disponiveis, daSerie] = await Promise.all([
      lobbiesParaEvento(abertas), serie ? lobbiesDaSerie(serie) : Promise.resolve([]),
    ]);
    return { disponiveis, daSerie };
  }, [id]);
  const [nome, setNome] = useState(serie?.nome ?? '');
  const [multiplicador, setMultiplicador] = useState(serie ? Number(serie.multiplicador) : 2);
  // null = ainda não mexeu: valem as que já estão nas rodadas abertas.
  const [marcados, setMarcados] = useState<string[] | null>(null);
  const acao = useAcao();
  const pontosMaximo = useSessao().parametros.pi.pontosMaximo;

  if (carregando && !d) return <Carregando />;
  if (erro || !d) return <Erro>{erro ?? 'Não foi possível carregar os lobbies.'}</Erro>;

  const turnoDe: Record<string, number> = Object.fromEntries(d.daSerie.map((l) => [l.id, l.turno]));
  // As que já começaram ficam, sem caixa de marcar.
  const travados = d.daSerie.filter((l) => !d.disponiveis.some((x) => x.id === l.id));
  const escolhidos = marcados ?? d.disponiveis.filter((l) => l.id in turnoDe).map((l) => l.id);
  const alternar = (lobbyId: string) => setMarcados(escolhidos.includes(lobbyId)
    ? escolhidos.filter((x) => x !== lobbyId) : [...escolhidos, lobbyId]);
  const opcoes = MULTIPLICADORES.includes(multiplicador) ? MULTIPLICADORES : [...MULTIPLICADORES, multiplicador].sort((a, b) => a - b);
  const emAndamento = travados.some((l) => l.estado !== 'cancelado');
  const podeExcluir = !!serie && !emAndamento && !serie.rodadas.some((r) => r.encerrado_em);

  const enviar = async (e: FormEvent) => {
    e.preventDefault();
    const ok = await acao.executar(() => rpc('salvar_evento_serie', {
      p_serie: id, p_nome: nome.trim(), p_multiplicador: multiplicador, p_lobbies: escolhidos,
    }));
    if (ok) onSalvo(serie ? `${nome.trim()} salvo. Os pilotos dos lobbies foram avisados.` : `${nome.trim()} criado.`);
  };
  const excluir = async () => {
    if (await acao.executar(() => rpc('excluir_evento_serie', { p_serie: id }))) onSalvo(`${serie!.nome} excluído.`);
  };

  const linha = (l: LobbyStatus) => (
    <span className="ev-lobby">
      <b>{l.nome}</b>
      <small className="muito-fraco">
        {turnoDe[l.id] !== undefined && <>Turno {turnoDe[l.id]} · </>}
        {l.pista} · {formatarDataHora(l.horario_largada)} · {l.categoria ?? 'Carro livre'} · {l.inscritos}/{l.vagas}
      </small>
    </span>
  );

  return (
    <form className="caixa pilha" onSubmit={enviar} style={{ marginBottom: '1rem' }}>
      <h2 style={{ margin: 0 }}>{serie ? serie.nome : 'Novo evento fixo'}</h2>
      <label className="campo">
        <span>Nome do evento</span>
        <input value={nome} onChange={(e) => setNome(e.target.value)} minLength={3} maxLength={48} required autoFocus={!serie}
          placeholder="Ex.: Coruja, Endurance" />
        <small>Cada rodada leva o nome com o turno (ex.: "{nome.trim() || 'Coruja'} · Turno 2"), que é o nome da insígnia do campeão.</small>
      </label>

      <div className="campo">
        <span>Pontos da posição valem</span>
        <div className="segmentos" role="group" aria-label="Multiplicador">
          {opcoes.map((m) => (
            <button key={m} type="button" aria-pressed={multiplicador === m} onClick={() => setMultiplicador(m)}>
              {textoMultiplicador(m)}
            </button>
          ))}
        </div>
        <small>
          {`Com ${textoMultiplicador(multiplicador)}, o 1º leva ${formatarDelta(pontosMaximo * multiplicador)} em vez de ${formatarDelta(pontosMaximo)}. `}
          {emAndamento && 'A rodada que já teve corrida fica com o multiplicador de antes; a mudança vale para as próximas. '}
          DNF, DSQ e DNS continuam iguais.
        </small>
      </div>

      <fieldset className="ev-lobbies">
        <legend>Corridas</legend>
        {d.disponiveis.length === 0 && travados.length === 0 && (
          <p className="fraco">Nenhuma competitiva agendada. Crie os lobbies primeiro e volte para marcar.</p>
        )}
        {travados.map((l) => (
          <div key={l.id} className="opcao ev-travado">{linha(l)}<span className="selo">{l.estado === 'cancelado' ? 'Cancelado' : 'Já começou'}</span></div>
        ))}
        {d.disponiveis.map((l) => (
          <label key={l.id} className="opcao">
            <input type="checkbox" checked={escolhidos.includes(l.id)} onChange={() => alternar(l.id)} />
            {linha(l)}
          </label>
        ))}
        <small className="muito-fraco">
          Cada corrida entra na rodada do turno da largada (o de agora ou o próximo). Adiada para outro turno, muda de rodada sozinha. Quem está no grid ou na fila é avisado.
        </small>
      </fieldset>

      {acao.erro && <Erro>{acao.erro}</Erro>}
      <div className="linha-acoes">
        <button className="botao" disabled={acao.enviando || nome.trim().length < 3}>{serie ? 'Salvar' : 'Criar evento fixo'}</button>
        <button type="button" className="botao secundario" onClick={onCancelar}>Cancelar</button>
        {podeExcluir && (
          <BotaoConfirmar confirmar="Excluir mesmo" desabilitado={acao.enviando} onConfirmar={excluir}>Excluir evento</BotaoConfirmar>
        )}
      </div>
    </form>
  );
}

/** Página do evento (todos os logados): corridas, pontos de cada piloto e o vencedor. */
export function EventoPagina() {
  const { id = '' } = useParams();
  const { piloto, parametros } = useSessao();
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregarEvento(id), [id]);
  const acao = useAcao();
  const [aviso, setAviso] = useState<string | null>(null);

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d) return <Vazio acao={<Link to="/lobbies" className="botao">Ver lobbies</Link>}>Evento não encontrado.</Vazio>;

  const { evento, classificacao, vencedores } = d;
  const lobbies = d.lobbies.filter((l) => l.estado !== 'cancelado');
  const admin = ehAdministrador(piloto);
  const mult = textoMultiplicador(evento.multiplicador);
  const rodada = evento.serie_id ? evento.turno_numero : null;
  const encerrar = async () => {
    setAviso(null);
    if (await acao.executar(() => rpc('encerrar_evento', { p_evento: id }))) {
      setAviso(evento.encerrado_em ? 'Conta refeita.' : 'Evento encerrado: a insígnia foi entregue.');
      await recarregar(true);
    }
  };

  return (
    <div className="pilha ev-pagina">
      <div className="cabeca">
        <div>
          <p className="linha-acoes" style={{ margin: 0 }}>
            <span className="selo evento">Evento · pontos {mult}</span>
            {evento.encerrado_em && <span className="selo">Encerrado</span>}
          </p>
          <h1>{evento.nome}</h1>
          <p className="pequeno fraco">
            Nas corridas deste evento os pontos da posição valem {mult} no PI: o 1º leva {formatarDelta(parametros.pi.pontosMaximo * Number(evento.multiplicador))} em vez de {formatarDelta(parametros.pi.pontosMaximo)}.
            DNF, DSQ e DNS continuam iguais. Quem somar mais pontos nas corridas do evento ganha a insígnia <b>{evento.nome}</b> no perfil, para sempre.
            {rodada !== null && <> Esta é a rodada do Turno {rodada}: fecha sozinha depois do fechamento do turno, e o campeão fica com a faixa na carta até o fim do Turno {rodada + 1}.</>}
          </p>
        </div>
        {admin && <Link to="/admin/eventos" className="botao secundario">Gerenciar eventos</Link>}
      </div>

      {aviso && <p className="aviso ok" role="status">{aviso}</p>}
      {acao.erro && <Erro>{acao.erro}</Erro>}

      <section>
        <h2>Corridas</h2>
        {lobbies.length === 0 ? <p className="fraco">Nenhuma corrida no evento ainda.</p> : (
          <ul className="usuarios">
            {lobbies.map((l) => (
              <li key={l.id}>
                <div className="quem">
                  <Link to={`/lobby/${l.id}`} className="nome">{l.nome}</Link>
                  <span className="detalhe">
                    <span>{l.pista}</span>
                    <span>{formatarDataHora(l.horario_largada)}</span>
                    <span>{l.categoria ?? 'Carro livre'}</span>
                    <span>{l.inscritos}/{l.vagas}</span>
                  </span>
                </div>
                <Status status={l.status} />
              </li>
            ))}
          </ul>
        )}
      </section>

      <section>
        <h2>Pontos no evento</h2>
        {classificacao.length === 0 ? <p className="fraco">Aparece depois do primeiro resultado publicado.</p> : (
          <ol className="ev-classificacao">
            {classificacao.map((c, i) => (
              <li key={c.piloto_id} className={vencedores.has(c.piloto_id) ? 'vencedor' : undefined}>
                <span className="ev-pos">{i + 1}º</span>
                <Avatar caminho={c.avatar_caminho} nome={c.psn_id} tamanho={28} />
                <span className="ev-quem">
                  <LinkPiloto id={c.piloto_id} psn={c.psn_id} />
                  {vencedores.has(c.piloto_id) && <span className="selo evento">🏆 Vencedor</span>}
                </span>
                <small className="muito-fraco">{c.corridas} {c.corridas === 1 ? 'corrida' : 'corridas'}</small>
                <b>{formatarDelta(c.pontos)}</b>
              </li>
            ))}
          </ol>
        )}
        <small className="muito-fraco">Soma do que cada piloto ganhou ou perdeu de PI nas corridas do evento.</small>
      </section>

      {admin && lobbies.length > 0 && rodada !== null && !evento.encerrado_em && (
        <section className="caixa pilha">
          <p className="aviso-admin" style={{ margin: 0 }}>Só o administrador vê</p>
          <p className="pequeno" style={{ margin: 0 }}>
            A rodada fecha sozinha depois do fechamento do Turno {rodada}, quando todas as corridas tiverem o PI processado: quem somou mais ganha a insígnia (empate: todos).
          </p>
        </section>
      )}

      {admin && lobbies.length > 0 && (rodada === null || evento.encerrado_em) && (
        <section className="caixa pilha">
          <p className="aviso-admin" style={{ margin: 0 }}>Só o administrador vê</p>
          <p className="pequeno" style={{ margin: 0 }}>
            {evento.encerrado_em
              ? 'Evento encerrado. Se um resultado foi corrigido depois, refaça a conta: a insígnia vai para quem ficou em primeiro.'
              : 'Depois da última corrida (e do prazo de contestação), encerre o evento: quem somou mais pontos ganha a insígnia. Empate: todos os empatados ganham.'}
          </p>
          <div className="linha-acoes">
            <BotaoConfirmar classe="botao" confirmar={evento.encerrado_em ? 'Refazer' : 'Encerrar e dar a insígnia'} desabilitado={acao.enviando}
              onConfirmar={encerrar}>
              {evento.encerrado_em ? 'Refazer a conta da insígnia' : 'Encerrar evento'}
            </BotaoConfirmar>
          </div>
        </section>
      )}
    </div>
  );
}
