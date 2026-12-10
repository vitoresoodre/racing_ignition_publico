import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './estilo.css';

// iPhone: quando a tela muda de tamanho por fora do site (teclado, janela de compartilhar,
// escolher foto, voltar de outro app, girar), o Safari (e o app instalado) às vezes não
// devolve a altura da tela e a navegação de baixo e a barra de ação ficam soltas no meio.
// Força o recálculo, em duas passadas (o iPhone às vezes termina de ajustar depois).
function recalcularTela() {
  const ativo = document.activeElement;
  if (ativo && ativo.matches('input, textarea, select, [contenteditable="true"]')) return;
  window.scrollTo(window.scrollX, window.scrollY);
  const raizDoc = document.documentElement;
  raizDoc.style.minHeight = '100.1%';
  requestAnimationFrame(() => { raizDoc.style.minHeight = ''; });
}
function agendarRecalculo() {
  setTimeout(recalcularTela, 120);
  setTimeout(recalcularTela, 450);
}
document.addEventListener('focusout', agendarRecalculo);
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') agendarRecalculo(); });
window.addEventListener('pageshow', agendarRecalculo);
window.addEventListener('focus', agendarRecalculo);
window.addEventListener('orientationchange', agendarRecalculo);
window.visualViewport?.addEventListener('resize', agendarRecalculo);
// Ao abrir do zero (inclusive o recarregar do "Atualizar" da versão nova), o iPhone às vezes começa com a altura errada.
window.addEventListener('load', agendarRecalculo);

const raiz = createRoot(document.getElementById('root')!);
const configurado = import.meta.env.VITE_SUPABASE_URL && import.meta.env.VITE_SUPABASE_ANON_KEY;

if (!configurado) {
  // Sem as variáveis no build, avisa em vez de mostrar uma tela branca.
  raiz.render(
    <main>
      <p className="aviso erro" role="alert">
        Site sem configuração do servidor: defina VITE_SUPABASE_URL e VITE_SUPABASE_ANON_KEY
        nas variáveis de build e publique de novo.
      </p>
    </main>,
  );
} else {
  import('./App').then(({ App }) => {
    raiz.render(
      <StrictMode>
        <App />
      </StrictMode>,
    );
  });
}
