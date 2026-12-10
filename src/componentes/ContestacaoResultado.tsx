import { useState } from 'react';
import { rpc } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { formatarDataHora, NOME_ESTADO_CONTESTACAO, NOME_TIPO_CONTESTACAO } from '../lib/formato';
import type { Contestacao, Corrida, ResultadoCorrida, TipoContestacao } from '../lib/tipos';
import { Erro } from './comuns';
import { AvisoCota, useMinhasCotas } from './AvisoCota';
import { avisoCotaContestacao } from '../lib/cotas';

/**
 * Contestação do resultado (seção 20.3), embaixo do resultado na tela do lobby.
 * Piloto do resultado (menos o host): contesta até o prazo e acompanha a decisão.
 * Host: vê as contestações da corrida. Só competitiva.
 * Com o incidente liberado (seção 26.8), o botão e o formulário vão para o "Relatar um problema"
 * (`soLista`); aqui fica só a lista.
 */
export function ContestacaoResultado({ corrida, resultado, contestacoes, hostId, agora, onMudou, soLista = false }: {
  corrida: Corrida;
  resultado: ResultadoCorrida[];
  contestacoes: Contestacao[];
  hostId: string;
  agora: number;
  onMudou: () => void;
  soLista?: boolean;
}) {
  const { piloto, parametros } = useSessao();
  const [abrindo, setAbrindo] = useState(false);
  const cotas = useMinhasCotas();

  if (!piloto) return null;
  const souHost = piloto.id === hostId;
  const noResultado = resultado.some((r) => r.piloto_id === piloto.id);
  const prazo = new Date(corrida.publicado_em).getTime() + parametros.contestacaoPrazoHoras * 3600_000;
  const minhas = contestacoes.filter((c) => c.piloto_id === piloto.id);
  const temAberta = minhas.some((c) => c.estado === 'aberta');
  const podeContestar = !soLista && noResultado && !souHost && agora < prazo && !temAberta;
  // Saldo da cota da semana (seção 29.2b); sem saldo, o botão some (o banco barra de qualquer jeito).
  const avisoCota = cotas ? avisoCotaContestacao(cotas) : null;
  const semCota = !!cotas?.valendo && !!avisoCota?.esgotada;
  // Com o incidente liberado (soLista), as do próprio piloto ficam em "Meus relatos" (seção 26.8b); aqui, só o host.
  const visiveis = souHost ? contestacoes : soLista ? [] : minhas;
  if (!podeContestar && visiveis.length === 0) return null;

  const nomeDe = (id: string) => resultado.find((r) => r.piloto_id === id)?.nome_informado ?? 'Piloto';

  return (
    <div className="contestacoes">
      {visiveis.length > 0 && (
        <ul className="contestacoes-lista">
          {visiveis.map((c) => (
            <li key={c.id} className={`contestacao ${c.estado}`}>
              <span className="pequeno">
                <b>{souHost ? `${nomeDe(c.piloto_id)} contestou` : 'Sua contestação'}</b>
                {' · '}{NOME_TIPO_CONTESTACAO[c.tipo]}{' · '}{formatarDataHora(c.criada_em)}
              </span>
              <span className="pequeno fraco">"{c.motivo}"</span>
              <span className="pequeno"><b>{NOME_ESTADO_CONTESTACAO[c.estado]}</b>{c.resposta ? `: ${c.resposta}` : ''}</span>
            </li>
          ))}
        </ul>
      )}

      {podeContestar && !abrindo && (
        <div className="minha-situacao">
          <span className="fraco pequeno">Algo errado no resultado? Você pode contestar até {formatarDataHora(new Date(prazo).toISOString())}. O resultado vale enquanto isso.</span>
          <AvisoCota cotas={cotas} aviso={avisoCota} />
          {!semCota && <button type="button" className="link-botao" onClick={() => setAbrindo(true)}>Contestar resultado</button>}
        </div>
      )}

      {podeContestar && abrindo && (
        <FormContestacao lobbyId={corrida.lobby_id} onVoltar={() => setAbrindo(false)}
          onEnviada={() => { setAbrindo(false); onMudou(); }} />
      )}
    </div>
  );
}

/**
 * Formulário da contestação (seção 20.3): o que está errado (chips) e a explicação para o comissário.
 * Sem `onVoltar` (na folha do "Relatar um problema"), quem volta é a folha.
 */
export function FormContestacao({ lobbyId, onVoltar, onEnviada }: { lobbyId: string; onVoltar?: () => void; onEnviada: () => void }) {
  const { parametros } = useSessao();
  const acao = useAcao();
  const [tipo, setTipo] = useState<TipoContestacao>('ordem');
  const [motivo, setMotivo] = useState('');

  const enviar = async () => {
    if (await acao.executar(() => rpc('contestar_resultado', { p_lobby: lobbyId, p_tipo: tipo, p_motivo: motivo }))) {
      setMotivo('');
      onEnviada();
    }
  };

  return (
    <div className="pilha contestar-form">
      <div className="campo">
        <span>O que está errado no resultado?</span>
        <div className="cl-chips" role="group" aria-label="O que está errado no resultado?">
          {(Object.keys(NOME_TIPO_CONTESTACAO) as TipoContestacao[]).map((t) => (
            <button key={t} type="button" className="cl-chip" aria-pressed={tipo === t} onClick={() => setTipo(t)}>{NOME_TIPO_CONTESTACAO[t]}</button>
          ))}
        </div>
      </div>
      <label className="campo">
        <span>Explique para o comissário</span>
        <textarea value={motivo} maxLength={parametros.contestacaoTextoMax} rows={3}
          onChange={(e) => setMotivo(e.target.value)} placeholder="Ex.: terminei em 3º, não em 5º; o print mostra." />
        <small>{motivo.trim().length}/{parametros.contestacaoTextoMax}. Um comissário confere o print e o resultado e responde.</small>
      </label>
      {acao.erro && <Erro>{acao.erro}</Erro>}
      <div className="linha-acoes">
        <button type="button" className="botao" disabled={acao.enviando || !motivo.trim()} onClick={enviar}>
          {acao.enviando ? 'Enviando…' : 'Enviar contestação'}
        </button>
        {onVoltar && <button type="button" className="botao secundario" onClick={onVoltar}>Voltar</button>}
      </div>
    </div>
  );
}
