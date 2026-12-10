import { useEffect } from 'react';
import { Markdown } from '../lib/markdown';
import termos from '../../docs/legal/termos-de-uso.md?raw';
import privacidade from '../../docs/legal/politica-de-privacidade.md?raw';

/** Páginas públicas do rodapé. O texto vem direto de docs/legal (fonte única). */
function PaginaLegal({ texto }: { texto: string }) {
  useEffect(() => { window.scrollTo(0, 0); }, [texto]);
  return <article className="legal"><Markdown texto={texto} /></article>;
}

export const Termos = () => <PaginaLegal texto={termos} />;
export const Privacidade = () => <PaginaLegal texto={privacidade} />;
