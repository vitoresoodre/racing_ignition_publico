import { useState } from 'react';
import { Link } from 'react-router-dom';
import { urlAvatar } from '../lib/avatar';
import { divisaoDaCarta, tituloMicroCarta, type CartaMini } from '../lib/carta';
import { Avatar } from './Avatar';
import { Capacete, Raposa } from './CartaPiloto';

/**
 * Micro carta (seção 52; a "mini no grid" da 48.4): retrato pequeno da Carta do Piloto, com a
 * moldura na cor da divisão, a foto da carta (a recortada quando vale) ou a raposa/capacete e,
 * embaixo, a nota. Sem `carta` (quem não enxerga a carta), o Avatar redondo de antes.
 * O toque abre o perfil; o link fica fora da ordem do Tab, porque o nome ao lado já leva ao perfil.
 */
export function MicroCarta({ pilotoId, psnId, carta, avatarCaminho }: {
  pilotoId: string | null;
  psnId: string;
  carta: CartaMini | null | undefined;
  /** Foto do Avatar, para quem não enxerga a carta. */
  avatarCaminho?: string | null;
}) {
  const [falhou, setFalhou] = useState(false);
  let conteudo;
  let classe;
  if (!carta) {
    classe = 'mcarta-avatar';
    conteudo = <Avatar caminho={avatarCaminho} nome={psnId} tamanho={34} />;
  } else {
    const url = urlAvatar(carta.foto_sem_fundo) ?? urlAvatar(carta.avatar_caminho);
    const comFoto = !!url && !falhou;
    classe = `mcarta ${divisaoDaCarta(carta.divisao).classe} mat-${carta.material}`;
    conteudo = (
      <>
        <span className={!comFoto ? 'mcarta-foto vazia' : carta.foto_sem_fundo ? 'mcarta-foto recortada' : 'mcarta-foto'}>
          {comFoto
            ? <img src={url!} alt="" loading="lazy" decoding="async" onError={() => setFalhou(true)} />
            : carta.sem_foto === 'capacete' ? <Capacete /> : <Raposa />}
        </span>
        {carta.ve_nota && <span className="mcarta-nota">{carta.nota ?? '—'}</span>}
      </>
    );
  }
  const titulo = carta ? tituloMicroCarta(psnId, carta) : psnId;
  return pilotoId
    ? <Link to={`/piloto/${pilotoId}`} className={classe} title={titulo} tabIndex={-1} aria-hidden>{conteudo}</Link>
    : <span className={classe} title={titulo} aria-hidden>{conteudo}</span>;
}
