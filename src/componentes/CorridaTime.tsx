import { useState } from 'react';
import { rpc } from '../lib/supabase';
import { formatarPontosTime, pontuarTimes } from '../lib/times';
import { carrosPermitidos, marcaDoCarro } from '../lib/carros';
import { jogoDo } from '../lib/f1';
import { formatarHora } from '../lib/formato';
import type { DuplaConvite, Inscricao, LobbyStatus, ResultadoCorrida } from '../lib/tipos';
import { BotaoConfirmar, LinkPiloto } from './comuns';

/**
 * Corrida em time (seção 35 da especificação): o selo do lobby, o painel "Sua dupla"
 * (modo escolha, até o início), os times formados e a tabela de pontos dos times.
 */

export function textoFormato(f: LobbyStatus['formato_time']): string {
  return f === 'escolha' ? 'Em dupla · escolha' : 'Em dupla · sorteio';
}

/** Membros de cada time, na ordem do número do time. */
function porTime(inscricoes: Inscricao[]): [number, Inscricao[]][] {
  const mapa = new Map<number, Inscricao[]>();
  for (const i of inscricoes) {
    if (i.time_numero) mapa.set(i.time_numero, [...(mapa.get(i.time_numero) ?? []), i]);
  }
  return [...mapa.entries()].sort((a, b) => a[0] - b[0]);
}

/** Selo curto do time ou da dupla combinada, para as linhas do grid, da fila e do resultado. */
export function SeloTime({ numero }: { numero: number }) {
  return <span className="chip-time" title={`Time ${numero}`}>T{numero}</span>;
}

/** Explicação embaixo do título do grid, antes dos times se formarem. */
export function ExplicacaoTime({ lobby }: { lobby: LobbyStatus }) {
  return (
    <p className="pequeno fraco explicacao-time">
      {lobby.formato_time === 'escolha'
        ? 'Corrida em dupla: cada piloto convida o parceiro. Quem ficar sem par é sorteado no início do lobby. A dupla só vale se os dois confirmarem presença.'
        : 'Corrida em dupla: as duplas são sorteadas no início do lobby entre quem confirmou presença.'}
      {' '}No ímpar, quem sobra entra na dupla com a menor média de PI. Não vale PI.
    </p>
  );
}

/** Botão do host no modo escolha: sorteia duplas entre os pilotos do grid sem par (com a confirmação aberta, só os confirmados). */
export function SortearDuplas({ lobbyId, inscricoes, confirmacaoAberta, ocupado, executar }: {
  lobbyId: string;
  inscricoes: Inscricao[];
  confirmacaoAberta: boolean;
  ocupado: boolean;
  executar: (fn: () => Promise<unknown>) => void;
}) {
  const soltos = inscricoes.filter((i) => i.situacao === 'grid' && !i.parceiro_id
    && (!confirmacaoAberta || i.presenca_confirmada_em));
  return (
    <div className="painel-dupla">
      <h3>Sortear duplas</h3>
      <p className="pequeno fraco">
        {soltos.length >= 2
          ? `${soltos.length} piloto${soltos.length > 1 ? 's' : ''} do grid sem dupla${confirmacaoAberta ? ' (com presença confirmada)' : ''}. O sorteio forma duplas entre eles${soltos.length % 2 ? '; quem sobrar entra no sorteio do início do lobby' : ''}. As duplas já combinadas ficam como estão.`
          : `Ninguém para sortear: precisa de pelo menos 2 pilotos do grid sem dupla${confirmacaoAberta ? ' e com presença confirmada' : ''}.`}
      </p>
      <div>
        <BotaoConfirmar classe="botao secundario" desabilitado={ocupado || soltos.length < 2} confirmar="Sortear mesmo"
          onConfirmar={() => executar(() => rpc('sortear_duplas', { p_lobby: lobbyId }))}>
          Sortear quem está sem dupla
        </BotaoConfirmar>
      </div>
    </div>
  );
}

/** Painel "Sua dupla" do modo escolha: convidar, aceitar, recusar, cancelar e desfazer. Só quem está no grid combina dupla. */
export function PainelDupla({ lobbyId, minha, inscricoes, convites, ocupado, executar }: {
  lobbyId: string;
  minha: Inscricao;
  inscricoes: Inscricao[];
  convites: DuplaConvite[];
  ocupado: boolean;
  executar: (fn: () => Promise<unknown>) => void;
}) {
  const [escolhido, setEscolhido] = useState('');
  const nome = (id: string | null) => inscricoes.find((i) => i.piloto_id === id)?.piloto.psn_id ?? '—';
  const ativos = inscricoes.filter((i) => i.situacao === 'grid');
  const enviado = convites.find((c) => c.de_piloto === minha.piloto_id);
  const recebidos = convites.filter((c) => c.para_piloto === minha.piloto_id && ativos.some((i) => i.piloto_id === c.de_piloto));
  // Fora da lista: quem já tem dupla e quem já recebeu um convite pendente (de qualquer piloto).
  const convidados = new Set(convites.map((c) => c.para_piloto));
  const livres = ativos.filter((i) => i.piloto_id !== minha.piloto_id && !i.parceiro_id && !convidados.has(i.piloto_id))
    .sort((a, b) => a.piloto.psn_id.localeCompare(b.piloto.psn_id));

  // Quem já tinha dupla antes da trava (08/10) continua vendo a dupla, mesmo na fila.
  if (minha.situacao !== 'grid' && !minha.parceiro_id) {
    return (
      <div className="painel-dupla">
        <h3>Sua dupla</h3>
        <p className="pequeno fraco">Na fila você ainda não combina dupla. Se subir para o grid, pode convidar um parceiro.</p>
      </div>
    );
  }

  return (
    <div className="painel-dupla">
      <h3>Sua dupla</h3>
      {minha.parceiro_id ? (
        <div className="linha-dupla">
          <span>Você faz dupla com <b><LinkPiloto id={minha.parceiro_id} psn={nome(minha.parceiro_id)} /></b>.</span>
          <BotaoConfirmar classe="link-botao perigo" desabilitado={ocupado} confirmar="Desfazer mesmo"
            onConfirmar={() => executar(() => rpc('desfazer_dupla', { p_lobby: lobbyId }))}>
            Desfazer dupla
          </BotaoConfirmar>
        </div>
      ) : (
        <>
          {recebidos.map((c) => (
            <div key={c.de_piloto} className="linha-dupla">
              <span><b>{nome(c.de_piloto)}</b> convidou você.</span>
              <span className="linha-acoes">
                <button type="button" className="botao pequeno" disabled={ocupado}
                  onClick={() => executar(() => rpc('responder_convite_dupla', { p_lobby: lobbyId, p_de: c.de_piloto, p_aceitar: true }))}>
                  Aceitar
                </button>
                <button type="button" className="botao secundario pequeno" disabled={ocupado}
                  onClick={() => executar(() => rpc('responder_convite_dupla', { p_lobby: lobbyId, p_de: c.de_piloto, p_aceitar: false }))}>
                  Recusar
                </button>
              </span>
            </div>
          ))}
          {enviado && (
            <div className="linha-dupla">
              <span className="fraco">Convite enviado para <b>{nome(enviado.para_piloto)}</b>. Aguardando a resposta.</span>
              <button type="button" className="link-botao perigo" disabled={ocupado}
                onClick={() => executar(() => rpc('desfazer_dupla', { p_lobby: lobbyId }))}>
                Cancelar convite
              </button>
            </div>
          )}
          {livres.length > 0 ? (
            <form className="linha-acoes" onSubmit={(e) => {
              e.preventDefault();
              if (escolhido) executar(() => rpc('convidar_parceiro', { p_lobby: lobbyId, p_piloto: escolhido }));
              setEscolhido('');
            }}>
              <select value={escolhido} onChange={(e) => setEscolhido(e.target.value)} aria-label="Piloto para convidar"
                style={{ flex: 1, minWidth: '10rem' }}>
                <option value="">{enviado ? 'Convidar outro piloto' : 'Escolha o parceiro'}</option>
                {livres.map((i) => (
                  <option key={i.piloto_id} value={i.piloto_id}>
                    {i.piloto.psn_id}
                  </option>
                ))}
              </select>
              <button className="botao secundario" disabled={!escolhido || ocupado}>Convidar</button>
            </form>
          ) : !recebidos.length && !enviado && (
            <p className="pequeno fraco">Ninguém disponível por enquanto: os outros já têm dupla ou um convite esperando resposta.</p>
          )}
          <p className="pequeno muito-fraco">Sem par, você entra no sorteio no início do lobby.</p>
        </>
      )}
    </div>
  );
}

/** Times formados no início do lobby, antes do resultado. */
export function TimesFormados({ inscricoes, meuId }: { inscricoes: Inscricao[]; meuId?: string }) {
  const times = porTime(inscricoes);
  if (!times.length) {
    return <p className="fraco">Sem times: menos de 2 pilotos confirmaram presença.</p>;
  }
  return (
    <ol className="torre">
      {times.map(([n, membros]) => (
        <li key={n} className={membros.some((m) => m.piloto_id === meuId) ? 'eu' : undefined}>
          <span className="pos time">T{n}</span>
          <span className="quem">
            <strong>{membros.length > 2 ? 'Trio' : 'Dupla'}</strong>
            <span className="detalhe">
              {membros.map((m, k) => (
                <span key={m.piloto_id}>{k > 0 && '+ '}<LinkPiloto id={m.piloto_id} psn={m.piloto.psn_id} /></span>
              ))}
            </span>
            {membros[0].carro_dupla && <span className="carro-time">{membros[0].carro_dupla}</span>}
          </span>
          <span className="valor" />
        </li>
      ))}
    </ol>
  );
}

/** Tabela dos times pelo resultado publicado (pontos de 25 a 0; dupla soma, trio média × 2). */
export function TabelaTimes({ inscricoes, resultado, meuId }: {
  inscricoes: Inscricao[];
  resultado: ResultadoCorrida[];
  meuId?: string;
}) {
  const membros = inscricoes.filter((i) => i.time_numero)
    .map((i) => ({ pilotoId: i.piloto_id, time: i.time_numero! }));
  if (!membros.length) return null;
  const nome = (id: string) => inscricoes.find((i) => i.piloto_id === id)?.piloto.psn_id ?? '—';
  const carroDo = (time: number) => inscricoes.find((i) => i.time_numero === time && i.carro_dupla)?.carro_dupla;
  const times = pontuarTimes(
    resultado.map((r) => ({ pilotoId: r.piloto_id, posicao: r.posicao, status: r.status })),
    membros,
  );
  return (
    <div className="tabela-times">
      <ol className="torre">
        {times.map((t, k) => (
          <li key={t.time} className={t.pilotos.some((p) => p.pilotoId === meuId) ? 'eu' : undefined}>
            <span className="pos">{k + 1}</span>
            <span className="quem">
              <strong>Time {t.time}{t.pilotos.length > 2 ? ' (trio)' : ''}</strong>
              <span className="detalhe">
                {t.pilotos.map((p, j) => (
                  <span key={p.pilotoId}>
                    {j > 0 && '+ '}<LinkPiloto id={p.pilotoId} psn={nome(p.pilotoId)} />
                    {' '}<small>{p.posicao ? `${p.posicao}º` : '0'}</small>
                  </span>
                ))}
              </span>
              {carroDo(t.time) && <span className="carro-time">{carroDo(t.time)}</span>}
            </span>
            <span className="valor"><b>{formatarPontosTime(t.pontos)}</b><small className="muito-fraco">pts</small></span>
          </li>
        ))}
      </ol>
      <p className="pequeno muito-fraco">
        Cada piloto leva de 25 (1º) a 0 (último) entre os que terminaram; DNF, DSQ e quem não aparece no resultado valem 0.
        Dupla: soma dos dois. Trio: média dos três × 2. Empate: o time do melhor piloto.
      </p>
    </div>
  );
}

/**
 * Carro da dupla (seção 36): o mesmo para os dois (ou três), escolhido por qualquer um,
 * até o início da corrida. Opcional; sem escolha, vale qualquer carro permitido.
 */
export function PainelCarroDupla({ lobby, minha, inscricoes, prazo, ocupado, executar }: {
  lobby: LobbyStatus;
  minha: Inscricao;
  inscricoes: Inscricao[];
  /** Início da corrida (ISO): até lá dá para escolher. */
  prazo: string;
  ocupado: boolean;
  executar: (fn: () => Promise<unknown>) => void;
}) {
  const opcoes = carrosPermitidos(lobby.categoria, lobby.configuracoes?.carros_permitidos);
  // Na F1 (seção 62), a dupla escolhe a equipe.
  const f1 = jogoDo(lobby) === 'f1';
  const [escolhido, setEscolhido] = useState('');
  const parceiros = lobby.times_formados_em
    ? inscricoes.filter((i) => minha.time_numero && i.time_numero === minha.time_numero && i.piloto_id !== minha.piloto_id)
    : inscricoes.filter((i) => i.piloto_id === minha.parceiro_id);
  const atual = minha.carro_dupla;
  const escolher = (carro: string | null) => {
    executar(() => rpc('escolher_carro_dupla', { p_lobby: lobby.id, p_carro: carro }));
    setEscolhido('');
  };
  const marcas = opcoes && !f1 ? [...new Set(opcoes.map(marcaDoCarro))] : [];

  return (
    <div className="painel-dupla">
      <h3>{f1 ? (parceiros.length > 1 ? 'Equipe do trio' : 'Equipe da dupla') : parceiros.length > 1 ? 'Carro do trio' : 'Carro da dupla'}</h3>
      {atual ? (
        <div className="linha-dupla">
          <span>Vocês correm {f1 ? 'pela' : 'de'} <b>{atual}</b>.</span>
          <button type="button" className="link-botao perigo" disabled={ocupado} onClick={() => escolher(null)}>Tirar</button>
        </div>
      ) : (
        <p className="pequeno fraco">
          {f1 ? 'A mesma equipe' : 'O mesmo carro'} para {parceiros.length > 1 ? 'os três' : 'os dois'}. Opcional: sem escolha, cada um corre com qualquer {f1 ? 'equipe permitida' : opcoes ? 'carro permitido' : 'carro da regra do lobby'}.
        </p>
      )}
      <form className="linha-acoes" onSubmit={(e) => { e.preventDefault(); if (escolhido.trim()) escolher(escolhido.trim()); }}>
        {opcoes ? (
          <select value={escolhido} onChange={(e) => setEscolhido(e.target.value)} aria-label={f1 ? 'Equipe da dupla' : 'Carro da dupla'}
            style={{ flex: 1, minWidth: '10rem' }}>
            <option value="">{f1 ? (atual ? 'Trocar a equipe' : 'Escolha a equipe') : atual ? 'Trocar o carro' : 'Escolha o carro'}</option>
            {f1 && opcoes.map((c) => <option key={c} value={c}>{c}</option>)}
            {marcas.map((m) => (
              <optgroup key={m} label={m}>
                {opcoes.filter((c) => marcaDoCarro(c) === m).map((c) => <option key={c} value={c}>{c}</option>)}
              </optgroup>
            ))}
          </select>
        ) : (
          <input value={escolhido} onChange={(e) => setEscolhido(e.target.value)} maxLength={80}
            placeholder={f1 ? (atual ? 'Trocar a equipe' : 'Digite a equipe') : atual ? 'Trocar o carro' : 'Digite o carro'} aria-label={f1 ? 'Equipe da dupla' : 'Carro da dupla'} style={{ flex: 1, minWidth: '10rem' }} />
        )}
        <button className="botao secundario" disabled={!escolhido.trim() || escolhido.trim() === atual || ocupado}>Escolher</button>
      </form>
      <p className="pequeno muito-fraco">
        {parceiros.length ? `${parceiros.map((p) => p.piloto.psn_id).join(' e ')} recebe${parceiros.length > 1 ? 'm' : ''} um aviso. ` : ''}
        Dá para trocar até o início da corrida ({formatarHora(prazo)}).
      </p>
    </div>
  );
}
