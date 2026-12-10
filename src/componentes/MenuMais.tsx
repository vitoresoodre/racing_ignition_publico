import { useEffect, useRef, type ReactNode, type TouchEvent } from 'react';
import { Link } from 'react-router-dom';
import { DISCORD_COMUNIDADE, IconeDiscord } from './DiscordComunidade';
import { Icone } from './comuns';

export const INSTAGRAM = 'https://www.instagram.com/racingignition/';
export const YOUTUBE = 'https://www.youtube.com/channel/UCljHXsafHMPxlf3Xtr49U4w';
export const TIKTOK = 'https://www.tiktok.com/@racing.ignition';
export const WHATSAPP = 'https://chat.whatsapp.com/JpeXgOmKWhpAXnGp8TPEoU';

function IconeYouTube({ tamanho = 22 }: { tamanho?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={tamanho} height={tamanho} aria-hidden="true">
      <rect x="2" y="5" width="20" height="14" rx="4" fill="currentColor" />
      <path d="M10 9l5 3-5 3z" fill="#e62117" />
    </svg>
  );
}

function IconeTikTok({ tamanho = 22 }: { tamanho?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={tamanho} height={tamanho} fill="none" stroke="currentColor" strokeWidth="2.2"
      strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M14 3v11.5a3.5 3.5 0 1 1-3.5-3.5" />
      <path d="M14 3c.4 2.6 2.2 4.4 5 4.6" />
    </svg>
  );
}

function IconeWhatsApp({ tamanho = 22 }: { tamanho?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={tamanho} height={tamanho} fill="none" stroke="currentColor" strokeWidth="2"
      strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M4 20l1.3-3.9A8 8 0 1 1 8 18.8z" />
      <path d="M9.2 8.6c0 3 2.2 5.6 5.4 6.3l1-1.2-1.6-.9-.8.8c-1.1-.5-2-1.4-2.5-2.5l.8-.8-.9-1.6z" fill="currentColor" stroke="none" />
    </svg>
  );
}

export function IconeInstagram({ tamanho = 22 }: { tamanho?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={tamanho} height={tamanho} fill="none" stroke="currentColor" strokeWidth="2"
      strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <rect x="3" y="3" width="18" height="18" rx="5" />
      <circle cx="12" cy="12" r="4" />
      <circle cx="17.5" cy="6.5" r=".6" fill="currentColor" />
    </svg>
  );
}

export function IconeMais() {
  return (
    <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
      <path d="M4 7h16M4 12h16M4 17h16" />
    </svg>
  );
}

/**
 * Menu "Mais" da barra de baixo (seção 6.4): folha com as redes (Instagram, Discord, YouTube, TikTok e WhatsApp) e os links da plataforma.
 */
export function MenuMais({ onFechar }: { onFechar: () => void }) {
  const folha = useRef<HTMLElement>(null);
  const arrasto = useRef<number | null>(null);

  useEffect(() => {
    folha.current?.focus();
    const tecla = (e: KeyboardEvent) => { if (e.key === 'Escape') onFechar(); };
    document.addEventListener('keydown', tecla);
    return () => document.removeEventListener('keydown', tecla);
  }, [onFechar]);

  // Arrastar a alça para baixo fecha a folha, como nas outras folhas.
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

  return (
    <>
      <div className="previa-fundo" onClick={onFechar} aria-hidden />
      <aside className="previa menu-mais" ref={folha} tabIndex={-1} role="dialog" aria-label="Mais">
        <div className="alca" onTouchStart={inicio} onTouchMove={move} onTouchEnd={fim} aria-hidden><i /></div>
        <button type="button" className="fechar" onClick={onFechar} aria-label="Fechar">✕</button>
        <h2>Mais</h2>

        <div className="mm-redes">
          <a className="mm-rede instagram" href={INSTAGRAM} target="_blank" rel="noopener noreferrer" onClick={onFechar}>
            <span className="mm-rede-icone"><IconeInstagram tamanho={26} /></span>
            <span><b>Instagram</b><small>@racingignition</small></span>
          </a>
          <a className="mm-rede discord" href={DISCORD_COMUNIDADE} target="_blank" rel="noopener noreferrer" onClick={onFechar}>
            <span className="mm-rede-icone"><IconeDiscord tamanho={26} /></span>
            <span><b>Discord</b><small>Comunidade</small></span>
          </a>
          <a className="mm-rede curta youtube" href={YOUTUBE} target="_blank" rel="noopener noreferrer" onClick={onFechar}>
            <span className="mm-rede-icone"><IconeYouTube tamanho={24} /></span>
            <b>YouTube</b>
          </a>
          <a className="mm-rede curta tiktok" href={TIKTOK} target="_blank" rel="noopener noreferrer" onClick={onFechar}>
            <span className="mm-rede-icone"><IconeTikTok tamanho={24} /></span>
            <b>TikTok</b>
          </a>
          <a className="mm-rede curta whatsapp" href={WHATSAPP} target="_blank" rel="noopener noreferrer" onClick={onFechar}>
            <span className="mm-rede-icone"><IconeWhatsApp tamanho={24} /></span>
            <b>WhatsApp</b>
          </a>
        </div>

        <ul className="mm-lista">
          <Item para="/ajuda" icone={<Icone.Ajuda />} onFechar={onFechar}>Ajuda</Item>
          <Item href="/regras/" icone={<Icone.Documento />} onFechar={onFechar}>Regras da pista</Item>
          <Item para="/avisos" icone={<Icone.Sino />} onFechar={onFechar}>Avisos</Item>
          <Item para="/perfil/configuracoes" icone={<Icone.Engrenagem />} onFechar={onFechar}>Configurações</Item>
          <Item para="/termos" icone={<Icone.Documento />} onFechar={onFechar}>Termos de uso</Item>
          <Item para="/privacidade" icone={<Icone.Documento />} onFechar={onFechar}>Privacidade</Item>
        </ul>
        <p className="mm-versao">Racing Ignition v{__VERSAO__}</p>
      </aside>
    </>
  );
}

function Item({ para, href, icone, children, onFechar }: { para?: string; href?: string; icone: ReactNode; children: ReactNode; onFechar: () => void }) {
  const corpo = <><span className="mm-icone">{icone}</span><b>{children}</b><span className="in-seta" aria-hidden>›</span></>;
  return (
    <li>
      {para ? <Link to={para} onClick={onFechar}>{corpo}</Link> : <a href={href} onClick={onFechar}>{corpo}</a>}
    </li>
  );
}
