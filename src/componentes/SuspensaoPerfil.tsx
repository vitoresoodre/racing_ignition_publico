import { useState } from 'react';
import { rpc } from '../lib/supabase';
import { ehAdministrador, ehSupervisor, useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { formatarDataHora } from '../lib/formato';
import type { SuspensaoEmVigor } from '../lib/conduta';
import { BotaoConfirmar, Erro } from './comuns';

/**
 * Suspensão de competitivas no perfil (seções 26.4 e 26.11), dentro da ficha de conduta: o aviso
 * para o dono e os comissários; "Suspender de competitivas" para o comissário vendo outro piloto;
 * "Cancelar suspensão" para o administrador (recurso). No Painel do comissário (seção 50), aba Conduta,
 * o formulário já abre aberto (`abrirJa`) e o "Voltar" chama `onVoltar`.
 */
export function SuspensaoPerfil({ pilotoId, psnId, suspensao, souEu, papelDoPiloto, onMudou, abrirJa = false, onVoltar }: {
  pilotoId: string;
  psnId: string;
  suspensao: SuspensaoEmVigor | null;
  souEu: boolean;
  papelDoPiloto: string;
  onMudou: () => void;
  abrirJa?: boolean;
  onVoltar?: () => void;
}) {
  const { piloto: eu, parametros } = useSessao();
  const acao = useAcao();
  const [abrindo, setAbrindo] = useState(abrirJa);
  const [dias, setDias] = useState('2');
  const [motivo, setMotivo] = useState('');
  const podeSuspender = ehSupervisor(eu) && !souEu && papelDoPiloto !== 'administrador';

  const suspender = async () => {
    if (await acao.executar(() => rpc('suspender_piloto', { p_piloto: pilotoId, p_dias: Number(dias), p_motivo: motivo }))) {
      setAbrindo(false);
      setMotivo('');
      onMudou();
    }
  };

  return (
    <>
      {suspensao && (
        <p className="aviso atencao pequeno" style={{ flexBasis: '100%', margin: 0 }}>
          <b>{souEu ? 'Você está suspenso' : `${psnId} está suspenso`} de competitivas até {formatarDataHora(suspensao.fim)}.</b>{' '}
          Motivo: {suspensao.motivo}{suspensao.automatica ? ' (acúmulo de incidentes)' : ''}. Amistosas e paddock continuam liberados.
          {souEu && ' Discorda? Peça recurso pelo e-mail ignitionracing769@gmail.com.'}
          {ehAdministrador(eu) && (
            <span style={{ display: 'block', marginTop: '.4rem' }}>
              <BotaoConfirmar classe="link-botao perigo" confirmar="Cancelar mesmo" desabilitado={acao.enviando}
                onConfirmar={async () => { if (await acao.executar(() => rpc('cancelar_suspensao', { p_suspensao: suspensao.id }))) onMudou(); }}>
                Cancelar suspensão
              </BotaoConfirmar>
            </span>
          )}
        </p>
      )}
      {podeSuspender && !suspensao && !abrindo && (
        <button type="button" className="link-botao" onClick={() => setAbrindo(true)}>Suspender de competitivas</button>
      )}
      {podeSuspender && !suspensao && abrindo && (
        <div className="pilha contestar-form" style={{ flexBasis: '100%' }}>
          <label className="campo" style={{ maxWidth: '10rem' }}>
            <span>Dias</span>
            <input value={dias} onChange={(e) => setDias(e.target.value)} inputMode="numeric" />
          </label>
          <label className="campo">
            <span>Motivo (o piloto recebe)</span>
            <textarea value={motivo} maxLength={parametros.incidenteTextoMax} rows={2} onChange={(e) => setMotivo(e.target.value)}
              placeholder="Ex.: ofensas no chat do lobby." />
            <small>Ele sai das competitivas que ainda não largaram (sem penalidade); nas que é host, o lobby continua, mas ele não pontua.</small>
          </label>
          <div className="linha-acoes">
            <button type="button" className="botao" disabled={acao.enviando || !motivo.trim() || !(Number(dias) >= 1)} onClick={suspender}>
              {acao.enviando ? 'Enviando…' : 'Suspender'}
            </button>
            <button type="button" className="botao secundario" onClick={() => (onVoltar ? onVoltar() : setAbrindo(false))}>Voltar</button>
          </div>
        </div>
      )}
      {acao.erro && <Erro>{acao.erro}</Erro>}
    </>
  );
}
