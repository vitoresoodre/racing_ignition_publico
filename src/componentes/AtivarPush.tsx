import { useEffect, useState } from 'react';
import { mensagemDeErro } from '../lib/supabase';
import { ativarPush, desativarPush, estadoPush, type EstadoPush } from '../lib/push';

/** Liga ou desliga as notificações push neste aparelho. */
export function AtivarPush() {
  const [estado, setEstado] = useState<EstadoPush | null>(null);
  const [enviando, setEnviando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);

  useEffect(() => {
    estadoPush().then(setEstado).catch((e) => {
      setEstado('desativado');
      setErro(mensagemDeErro(e));
    });
  }, []);

  if (!estado || estado === 'sem-suporte') return null;

  const agir = async (acao: () => Promise<EstadoPush>) => {
    setEnviando(true);
    setErro(null);
    try {
      setEstado(await acao());
    } catch (e) {
      setErro(mensagemDeErro(e));
    } finally {
      setEnviando(false);
    }
  };

  if (estado === 'ativado') {
    return (
      <div className="aviso ok linha-acoes" style={{ marginBottom: '1.25rem', justifyContent: 'space-between' }}>
        <span>Notificações ligadas neste aparelho.</span>
        <button type="button" className="botao secundario pequeno" disabled={enviando}
          onClick={() => agir(async () => { await desativarPush(); return 'desativado'; })}>
          Desligar
        </button>
      </div>
    );
  }

  return (
    <aside className="aviso atencao pilha" style={{ marginBottom: '1.25rem' }}>
      <strong>Receba os avisos no celular</strong>
      {estado === 'instalar-iphone' ? (
        <span>No iPhone, as notificações só funcionam com o Racing Ignition instalado: toque em Compartilhar e
          escolha Adicionar à Tela de Início. Depois abra o app pelo ícone e ligue aqui.</span>
      ) : estado === 'bloqueado' ? (
        <span>As notificações estão bloqueadas para este site. Libere nas configurações do navegador e volte aqui.</span>
      ) : (
        <>
          <span>Confirmação de presença, código da sala, vaga liberada e resultado publicado.</span>
          <div>
            <button type="button" className="botao pequeno" disabled={enviando} onClick={() => agir(ativarPush)}>
              {enviando ? 'Ligando…' : 'Ligar notificações'}
            </button>
          </div>
        </>
      )}
      {erro && <span style={{ color: 'var(--vermelho)' }}>{erro}</span>}
    </aside>
  );
}
