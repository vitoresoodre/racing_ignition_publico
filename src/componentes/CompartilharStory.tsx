import { useEffect, useRef, useState, type TouchEvent } from 'react';
import { baixarImagem, compartilharImagem } from '../lib/imagemLider';
import { gerarImagemStory, nomeArquivoStory, TEXTO_COMPARTILHAR_RETROSPECTIVA } from '../lib/imagemStory';
import { usePrevia } from '../lib/previa';
import { SetaCompartilhar } from './CompartilharCarta';
import { Erro } from './comuns';

/**
 * Folha "Compartilhar cartão" da retrospectiva (seção 69.5): a imagem do cartão da tela é feita
 * ao abrir, para o toque em Compartilhar abrir o compartilhar do aparelho na hora (o iPhone
 * exige), com a prévia, Compartilhar e Baixar. Mesmo visual da folha da carta.
 */
export function CompartilharStory({ palco, psn, turno, cartao, onFechar }: {
  palco: HTMLElement; psn: string; turno: number; cartao: string; onFechar: () => void;
}) {
  const [blob, setBlob] = useState<Blob | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const [enviando, setEnviando] = useState(false);
  const folha = useRef<HTMLElement>(null);
  const arrasto = useRef<number | null>(null);
  const previa = usePrevia(blob);

  useEffect(() => {
    let vivo = true;
    // Um quadro depois de abrir, para a folha aparecer antes do trabalho da imagem.
    const t = setTimeout(() => {
      gerarImagemStory(palco)
        .then((b) => { if (vivo) setBlob(b); })
        .catch((e) => { if (vivo) setErro(e instanceof Error ? e.message : 'Não deu para gerar a imagem.'); });
    }, 60);
    return () => { vivo = false; clearTimeout(t); };
  }, [palco]);

  useEffect(() => {
    const tecla = (e: KeyboardEvent) => { if (e.key === 'Escape') onFechar(); };
    window.addEventListener('keydown', tecla);
    folha.current?.focus();
    return () => window.removeEventListener('keydown', tecla);
  }, [onFechar]);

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

  const arquivo = nomeArquivoStory(psn, turno, cartao);
  const compartilhar = async () => {
    if (!blob) return;
    setEnviando(true);
    try { await compartilharImagem(blob, arquivo, TEXTO_COMPARTILHAR_RETROSPECTIVA(turno)); } finally { setEnviando(false); }
  };

  return (
    <>
      <div className="previa-fundo fc-fundo" onClick={onFechar} aria-hidden />
      <aside className="previa folha-carta" ref={folha} tabIndex={-1} role="dialog" aria-label="Compartilhar cartão">
        <div className="alca" onTouchStart={inicio} onTouchMove={move} onTouchEnd={fim} aria-hidden><i /></div>
        <button type="button" className="fechar" onClick={onFechar} aria-label="Fechar">✕</button>
        <h2>Compartilhar cartão</h2>
        <div className="fc-previa stories">
          {previa ? <img src={previa} alt="Prévia da imagem do cartão" />
            : erro ? null : <span className="fc-gerando" role="status">Gerando a imagem…</span>}
        </div>
        {erro && <Erro>{erro}</Erro>}
        <div className="fc-acoes">
          <button type="button" className="botao fc-principal" disabled={!blob || enviando} onClick={compartilhar}>
            <SetaCompartilhar />Compartilhar
          </button>
          <button type="button" className="botao secundario" disabled={!blob} onClick={() => blob && baixarImagem(blob, arquivo)}>
            Baixar
          </button>
        </div>
        <p className="pequeno muito-fraco fc-dica">No celular abre a tela de compartilhar do aparelho. No computador, baixa a imagem.</p>
      </aside>
    </>
  );
}
