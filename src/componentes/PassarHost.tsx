import { useState, type FormEvent } from 'react';
import { rpc } from '../lib/supabase';
import { useAcao } from '../lib/usarDados';
import type { Inscricao } from '../lib/tipos';
import { BotaoConfirmar, Erro } from './comuns';

/** Convite pendente para ser o host do lobby (seção 44). */
export interface ConviteHost { id: string; para_id: string }

/**
 * Em "Gerenciar lobby": o host escolhe um piloto do grid e o convida para assumir o
 * lobby. Com um convite aguardando resposta, mostra quem foi convidado e deixa cancelar.
 */
export function PassarHostForm({ lobbyId, hostId, grid, convite, esgotado, onMudou }: {
  lobbyId: string; hostId: string; grid: Inscricao[]; convite: ConviteHost | null;
  /** O host deste lobby já foi passado (uma vez só por lobby). */
  esgotado: boolean; onMudou: () => void;
}) {
  const acao = useAcao();
  const candidatos = grid.filter((i) => i.piloto_id !== hostId);
  const [escolhido, setEscolhido] = useState('');
  const convidado = convite ? grid.find((i) => i.piloto_id === convite.para_id)?.piloto?.psn_id ?? 'o piloto convidado' : null;

  const executar = async (fn: () => Promise<unknown>) => {
    if (await acao.executar(fn)) onMudou();
  };

  return (
    <div className="pilha" style={{ gap: '.4rem' }}>
      <span className="rotulo-campo">Passar o host</span>
      <small className="fraco">
        Convide um piloto do grid para assumir o lobby. Ele precisa aceitar; aceitando, passa a cuidar da sala, das mudanças e do
        resultado, e você continua no grid como piloto. O código da sala atual deixa de valer: o novo host informa o dele.
        {' '}Só dá para passar o host uma vez por lobby.
      </small>
      {esgotado ? (
        <small className="muito-fraco">O host deste lobby já foi passado uma vez: não dá para passar de novo.</small>
      ) : convite ? (
        <div className="linha-acoes">
          <span>Aguardando <b>{convidado}</b> aceitar.</span>
          <button type="button" className="botao secundario pequeno" disabled={acao.enviando}
            onClick={() => executar(() => rpc('cancelar_passar_host', { p_lobby: lobbyId }))}>
            Cancelar convite
          </button>
        </div>
      ) : candidatos.length === 0 ? (
        <small className="muito-fraco">Ainda não há outro piloto no grid para receber o host.</small>
      ) : (
        <div className="linha-acoes">
          <select value={escolhido} onChange={(e) => setEscolhido(e.target.value)} aria-label="Piloto que vai receber o host">
            <option value="">Escolha o piloto</option>
            {candidatos.map((i) => <option key={i.piloto_id} value={i.piloto_id}>{i.piloto?.psn_id ?? 'Piloto'}</option>)}
          </select>
          <BotaoConfirmar classe="botao secundario" desabilitado={!escolhido || acao.enviando} confirmar="Convidar mesmo"
            onConfirmar={() => executar(() => rpc('passar_host', { p_lobby: lobbyId, p_para: escolhido }))}>
            Convidar para ser o host
          </BotaoConfirmar>
        </div>
      )}
      {acao.erro && <Erro>{acao.erro}</Erro>}
    </div>
  );
}

/**
 * Para o piloto convidado: aceitar ou recusar ser o host. Se o lobby já tem código de
 * sala, ou a confirmação de presença já abriu, o código da sala dele é obrigatório.
 */
export function ConviteParaSerHost({ lobbyId, hostPsn, exigeCodigo, f1 = false, onMudou }: {
  lobbyId: string; hostPsn: string; exigeCodigo: boolean;
  /** Lobby de F1 (seção 62): sem código da sala; o novo host convida o grid pelo EA ID. */
  f1?: boolean;
  onMudou: () => void;
}) {
  const acao = useAcao();
  const [codigo, setCodigo] = useState('');

  const responder = async (aceita: boolean) => {
    if (await acao.executar(() => rpc('responder_passar_host', { p_lobby: lobbyId, p_aceita: aceita, p_codigo: aceita ? codigo.trim() || null : null }))) onMudou();
  };
  const aceitar = (e: FormEvent) => { e.preventDefault(); void responder(true); };

  return (
    <form className="convite-host" onSubmit={aceitar}>
      <strong>{hostPsn} quer passar o host deste lobby para você</strong>
      <p className="pequeno fraco">
        {f1
          ? 'Como host, você abre a sala na F1, convida o grid pelo EA ID, cuida de adiar ou cancelar e publica o resultado.'
          : 'Como host, você abre a sala no GT7, informa o código, cuida de adiar ou cancelar e publica o resultado.'} {hostPsn} continua no grid como piloto.
      </p>
      {!f1 && <label className="campo">
        <span>Código da sua sala{exigeCodigo ? '' : ' (pode informar depois)'}</span>
        <input value={codigo} onChange={(e) => setCodigo(e.target.value)} maxLength={6}
          placeholder="Código da sala no GT7" required={exigeCodigo} autoComplete="off" />
        {exigeCodigo && <small>A sala muda de dono: os pilotos recebem o código novo.</small>}
      </label>}
      <div className="linha-acoes">
        <button type="submit" className="botao" disabled={acao.enviando}>Aceitar e virar o host</button>
        <button type="button" className="botao secundario" disabled={acao.enviando} onClick={() => void responder(false)}>Recusar</button>
      </div>
      {acao.erro && <Erro>{acao.erro}</Erro>}
    </form>
  );
}
