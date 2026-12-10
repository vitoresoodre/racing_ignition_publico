import { useEffect, useRef, useState, type TouchEvent } from 'react';
import { baixarImagem, compartilharImagem } from '../lib/imagemLider';
import { gerarImagemCarta, type DadosImagemCarta } from '../lib/imagemCarta';
import { FORMATOS_CARTA, nomeArquivoCarta, TEXTO_COMPARTILHAR_CARTA, type FormatoCarta } from '../lib/imagemCartaLayout';
import { usePrevia } from '../lib/previa';
import { Erro } from './comuns';

const CHAVE_FORMATO = 'carta-formato';

function formatoGuardado(): FormatoCarta {
  try { return localStorage.getItem(CHAVE_FORMATO) === 'feed' ? 'feed' : 'stories'; } catch { return 'stories'; }
}

const Seta = () => (
  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
    <path d="M12 15V3M7 8l5-5 5 5M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6" />
  </svg>
);

/**
 * Folha "Compartilhar carta" (seção 49): escolhe o formato, mostra a prévia e compartilha
 * (ou baixa) a imagem gerada no aparelho. A imagem é feita ao abrir e ao trocar o formato,
 * para o toque em Compartilhar abrir o compartilhar do aparelho na hora (o iPhone exige).
 */
export function CompartilharCarta({ dados, onFechar }: { dados: DadosImagemCarta; onFechar: () => void }) {
  const [formato, setFormato] = useState<FormatoCarta>(formatoGuardado);
  const [imagem, setImagem] = useState<{ formato: FormatoCarta; blob: Blob; avisos: string[] } | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const [enviando, setEnviando] = useState(false);
  const folha = useRef<HTMLElement>(null);
  const arrasto = useRef<number | null>(null);
  const previa = usePrevia(imagem?.formato === formato ? imagem.blob : null);
  const pronta = imagem?.formato === formato ? imagem : null;

  useEffect(() => {
    let vivo = true;
    setErro(null);
    gerarImagemCarta(dados, formato)
      .then((r) => { if (vivo) setImagem({ formato, ...r }); })
      .catch((e) => { if (vivo) setErro(e instanceof Error ? e.message : 'Não deu para gerar a imagem.'); });
    return () => { vivo = false; };
  }, [dados, formato]);

  // Esc fecha; o foco vai para a folha ao abrir.
  useEffect(() => {
    const tecla = (e: KeyboardEvent) => { if (e.key === 'Escape') onFechar(); };
    window.addEventListener('keydown', tecla);
    folha.current?.focus();
    return () => window.removeEventListener('keydown', tecla);
  }, [onFechar]);

  const escolher = (f: FormatoCarta) => {
    setFormato(f);
    try { localStorage.setItem(CHAVE_FORMATO, f); } catch { /* sem armazenamento: vale só agora */ }
  };

  // Arrastar a alça para baixo fecha a folha (celular), como na prévia do lobby.
  const inicio = (e: TouchEvent) => { arrasto.current = e.touches[0].clientY; };
  const move = (e: TouchEvent) => {
    if (arrasto.current === null || !folha.current) return;
    folha.current.style.transform = `translateY(${Math.max(0, e.touches[0].clientY - arrasto.current)}px)`;
  };
  const fim = (e: TouchEvent) => {
    if (arrasto.current === null || !folha.current) return;
    const dy = e.changedTouches[0].clientY - arrasto.current;
    arrasto.current = null;
    folha.current.style.transform = '';
    if (dy > 90) onFechar();
  };

  const arquivo = nomeArquivoCarta(dados.psnId, formato);
  const compartilhar = async () => {
    if (!pronta) return;
    setEnviando(true);
    try { await compartilharImagem(pronta.blob, arquivo, TEXTO_COMPARTILHAR_CARTA); } finally { setEnviando(false); }
  };

  return (
    <>
      <div className="previa-fundo fc-fundo" onClick={onFechar} aria-hidden />
      <aside className="previa folha-carta" ref={folha} tabIndex={-1} role="dialog" aria-label="Compartilhar carta">
        <div className="alca" onTouchStart={inicio} onTouchMove={move} onTouchEnd={fim} aria-hidden><i /></div>
        <button type="button" className="fechar" onClick={onFechar} aria-label="Fechar">✕</button>
        <h2>Compartilhar carta</h2>

        <div className="fc-formatos" role="group" aria-label="Formato da imagem">
          {(Object.keys(FORMATOS_CARTA) as FormatoCarta[]).map((f) => (
            <button key={f} type="button" aria-pressed={formato === f} onClick={() => escolher(f)}>
              {FORMATOS_CARTA[f].nome}<small>{FORMATOS_CARTA[f].legenda}</small>
            </button>
          ))}
        </div>

        <div className={`fc-previa ${formato}`}>
          {previa ? <img src={previa} alt={`Prévia da imagem da carta (${FORMATOS_CARTA[formato].nome})`} />
            : erro ? null : <span className="fc-gerando" role="status">Gerando a imagem…</span>}
        </div>
        {erro && <Erro>{erro}</Erro>}
        {pronta?.avisos.map((a) => <p key={a} className="pequeno muito-fraco fc-aviso">{a}</p>)}

        <div className="fc-acoes">
          <button type="button" className="botao fc-principal" disabled={!pronta || enviando} onClick={compartilhar}>
            <Seta />Compartilhar
          </button>
          <button type="button" className="botao secundario" disabled={!pronta} onClick={() => pronta && baixarImagem(pronta.blob, arquivo)}>
            Baixar
          </button>
        </div>
        <p className="pequeno muito-fraco fc-dica">No celular abre a tela de compartilhar do aparelho. No computador, baixa a imagem.</p>
      </aside>
    </>
  );
}

export { Seta as SetaCompartilhar };
