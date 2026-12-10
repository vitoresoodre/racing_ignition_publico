import type { ReactNode } from 'react';
import { estiloFundoBanner } from '../lib/paddock';
import { urlBannerPiloto } from '../lib/avatar';
import type { Piloto } from '../lib/tipos';
import { Avatar } from './Avatar';

type VisualPiloto = Pick<Piloto, 'psn_id' | 'nome_gt7' | 'avatar_caminho' | 'banner_caminho' | 'banner_fundo' | 'banner_escurecer'>;

/**
 * Cabeçalho do perfil (seção 19): banner 10:3 com escurecimento na base, foto redonda
 * sobreposta, ID da PSN e "GT7: nome" ao lado e, embaixo, o que vier em `children`.
 * `previa` mostra imagens ainda não salvas (Editar perfil).
 */
export function CapaPiloto({ piloto, acao, previa, compacta, desde, carta, children }: {
  piloto: VisualPiloto;
  /** Carta do Piloto (seção 48): fica no lugar da foto e do nome, logo abaixo do banner inteiro (19/10). */
  carta?: ReactNode;
  /** "set/2026": mês em que o piloto chegou, ao lado do nome no GT7 (seção 40.5). */
  desde?: string;
  acao?: ReactNode;
  previa?: { foto?: string | null; banner?: string | null; semFoto?: boolean; semBanner?: boolean };
  /** Versão menor, dentro de um quadro (prévia do Editar perfil). */
  compacta?: boolean;
  children?: ReactNode;
}) {
  const banner = previa?.banner ?? (previa?.semBanner ? null : urlBannerPiloto(piloto.banner_caminho));
  const linhaGt7 = [piloto.nome_gt7 && `GT7: ${piloto.nome_gt7}`, desde && `desde ${desde}`].filter(Boolean).join(' · ');
  if (carta) {
    return (
      <header className="capa-piloto com-carta">
        <div className="banner-paddock" style={estiloFundoBanner(piloto.banner_fundo, piloto.banner_escurecer, banner)} aria-hidden />
        <div className="capa-carta">{carta}</div>
        {/* Seção 49: logo embaixo da carta vêm só os botões; o nome no GT7 e o resto ficam na página. */}
        {children}
      </header>
    );
  }
  return (
    <header className={compacta ? 'capa-piloto compacta' : 'capa-piloto'}>
      <div className="banner-paddock" style={estiloFundoBanner(piloto.banner_fundo, piloto.banner_escurecer, banner)} aria-hidden />
      <div className="capa-corpo">
        <Avatar caminho={previa?.semFoto ? null : piloto.avatar_caminho} previa={previa?.foto} nome={piloto.psn_id}
          tamanho={compacta ? 56 : 88} />
        <div className="capa-nomes">
          <h1>{piloto.psn_id}</h1>
          {linhaGt7 && <span className="gt7">{linhaGt7}</span>}
        </div>
        {acao ?? <span />}
      </div>
      {children && <div className="capa-info">{children}</div>}
    </header>
  );
}
