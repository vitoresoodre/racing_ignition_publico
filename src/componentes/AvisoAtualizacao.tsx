import { useState } from 'react';
import { useRegisterSW } from 'virtual:pwa-register/react';

/** De quanto em quanto tempo o app aberto confere se há versão nova (além de toda vez que volta para a tela). */
const INTERVALO_MS = 30 * 60 * 1000;

/**
 * Faixa "Nova versão disponível": o service worker novo fica esperando e só entra
 * quando o piloto toca em Atualizar (nada se perde no meio de um formulário) ou na
 * próxima vez que o app abrir do zero. No celular o app costuma voltar do segundo
 * plano sem recarregar, por isso a conferência ao voltar para a tela.
 */
export function AvisoAtualizacao() {
  const [atualizando, setAtualizando] = useState(false);
  const { needRefresh: [novaVersao, setNovaVersao], updateServiceWorker } = useRegisterSW({
    onRegisteredSW(_url, registro) {
      if (!registro) return;
      const conferir = () => {
        if (document.visibilityState === 'visible' && navigator.onLine) registro.update().catch(() => { /* sem rede: tenta depois */ });
      };
      document.addEventListener('visibilitychange', conferir);
      setInterval(conferir, INTERVALO_MS);
    },
  });

  // Atualizar: o service worker novo assume e a página recarrega. Se ele já tiver
  // assumido (outra janela atualizou, ou o celular fechou o app no meio) não há o que
  // esperar, e o recarregar nunca vinha; por isso recarrega de qualquer jeito.
  const atualizar = async () => {
    setAtualizando(true);
    navigator.serviceWorker?.addEventListener('controllerchange', () => window.location.reload(), { once: true });
    const registro = await navigator.serviceWorker?.getRegistration().catch(() => undefined);
    if (!registro?.waiting) { window.location.reload(); return; }
    registro.waiting.postMessage({ type: 'SKIP_WAITING' });
    updateServiceWorker(true).catch(() => undefined);
    setTimeout(() => window.location.reload(), 3000);
  };

  if (!novaVersao) return null;
  return (
    <div className="aviso-atualizacao" role="status">
      <span>Nova versão disponível</span>
      <button type="button" className="botao pequeno" disabled={atualizando} onClick={atualizar}>
        {atualizando ? 'Atualizando…' : 'Atualizar'}
      </button>
      <button type="button" className="fechar" aria-label="Depois" onClick={() => setNovaVersao(false)}>✕</button>
    </div>
  );
}
