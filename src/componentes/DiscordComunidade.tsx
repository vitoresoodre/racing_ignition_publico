/** Discord do Racing Ignition: banner no Início e link na página de todos os lobbies. */
export const DISCORD_COMUNIDADE = 'https://discord.gg/xfrpkpt8c';

export function IconeDiscord({ tamanho = 20 }: { tamanho?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={tamanho} height={tamanho} fill="currentColor" aria-hidden>
      <path d="M19.3 5.3A16.6 16.6 0 0 0 15.2 4l-.5 1a15 15 0 0 0-5.4 0l-.5-1a16.6 16.6 0 0 0-4.1 1.3C2.1 9.2 1.4 13 1.8 16.7a16.7 16.7 0 0 0 5 2.5l1.1-1.7c-.6-.2-1.2-.5-1.7-.9l.4-.3a11.9 11.9 0 0 0 10.8 0l.4.3c-.5.4-1.1.7-1.7.9l1.1 1.7a16.6 16.6 0 0 0 5-2.5c.5-4.3-.7-8.1-2.9-11.4ZM8.7 14.5c-1 0-1.8-.9-1.8-2s.8-2 1.8-2 1.8.9 1.8 2-.8 2-1.8 2Zm6.6 0c-1 0-1.8-.9-1.8-2s.8-2 1.8-2 1.8.9 1.8 2-.8 2-1.8 2Z" />
    </svg>
  );
}

/** Banner grande do Início. */
export function BannerDiscord() {
  return (
    <a className="in-discord" href={DISCORD_COMUNIDADE} target="_blank" rel="noopener noreferrer">
      <span className="in-discord-icone"><IconeDiscord tamanho={30} /></span>
      <span className="in-discord-texto">
        <b>Entre no nosso Discord</b>
        <small>Combine corridas, ache grid e fale com a comunidade</small>
      </span>
      <span className="in-discord-botao">Entrar ↗</span>
    </a>
  );
}

/** Link na página do lobby (mesmo visual do Discord do lobby, seção 57). */
export function LinkDiscordComunidade() {
  return (
    <a className="ld-discord" href={DISCORD_COMUNIDADE} target="_blank" rel="noopener noreferrer">
      <IconeDiscord />
      <span><b>Discord do Racing Ignition</b><small>discord.gg/xfrpkpt8c</small></span>
      <span className="in-seta" aria-hidden>↗</span>
    </a>
  );
}
