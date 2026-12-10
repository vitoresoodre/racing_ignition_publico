import { useState, type CSSProperties } from 'react';
import { urlAvatar } from '../lib/avatar';
import { divisaoDaCarta, materialDeLider, metalDaFaixa, numerosDaCarta, pilaresDaCarta, textoFaixa, textoNota, type CartaDoPiloto, type SemFotoCarta } from '../lib/carta';
import { INFO_SELO, nomeDoNivel, type Indicador } from '../lib/selos';
import { Escudo } from './Escudo';
import { SeloRaposa } from './SeloRaposa';
import { CartaEscudo } from './CartaEscudo';
import { ehEscudo } from '../lib/cartaEscudo';

/** Raposa do logo (a mesma do esboço da carta), nas cores do material. Também na micro carta. */
export function Raposa() {
  return (
    <svg className="carta-sem-foto" viewBox="36 34 184 192" role="img" aria-label="Sem foto: raposa">
      <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill="var(--carta-figura)" />
      <polygon points="42,130 100,138 128,178 156,138 214,130 170,168 128,220 86,168" fill="var(--carta-figura-2)" />
      <polygon points="66,60 94,92 56,112" fill="var(--carta-fundo-solido)" />
      <polygon points="190,60 162,92 200,112" fill="var(--carta-fundo-solido)" />
      <polygon points="80,118 110,126 92,132" fill="var(--carta-fundo-solido)" />
      <polygon points="176,118 146,126 164,132" fill="var(--carta-fundo-solido)" />
      <polygon points="114,202 142,202 128,220" fill="var(--carta-fundo-solido)" />
    </svg>
  );
}

/** Capacete de corrida visto de lado, nas cores do material. Também na micro carta. */
export function Capacete() {
  return (
    <svg className="carta-sem-foto" viewBox="20 30 220 190" role="img" aria-label="Sem foto: capacete">
      <path d="M40 150C40 82 88 40 146 40c54 0 86 42 86 96v40c0 16-10 26-26 26H74c-20 0-34-14-34-34z" fill="var(--carta-figura)" />
      <path d="M118 98h112l2 44-104 6c-14 1-24-10-22-24z" fill="var(--carta-fundo-solido)" />
      <path d="M126 106h98v10h-96z" fill="var(--carta-figura-2)" opacity=".5" />
      <path d="M44 168h188v8c0 14-10 26-26 26H74c-16 0-28-10-30-24z" fill="var(--carta-figura-2)" />
      <path d="M70 70c18-18 44-26 70-24" stroke="var(--carta-figura-2)" strokeWidth="10" strokeLinecap="round" fill="none" />
    </svg>
  );
}

/** As três caudas da raposa no fundo (Plus). */
function Caudas() {
  return (
    <svg className="carta-caudas" viewBox="140 50 116 160" aria-hidden>
      <path d="M150,150 C205,142 232,104 230,54 C218,90 192,114 156,124 Z" fill="#EE8A2C" />
      <path d="M156,170 C212,172 246,138 252,94 C236,128 206,146 162,148 Z" fill="#F6EEE3" />
      <path d="M150,192 C198,204 234,184 248,150 C230,168 200,178 158,170 Z" fill="#EE8A2C" />
    </svg>
  );
}

/** Animação da Loja da carta (seção 73): só enfeite, por cima de tudo, sem pegar o toque. */
export function AnimacaoCarta({ id }: { id: string }) {
  return (
    <div className={`carta-anim ${id}`} aria-hidden>
      {id === 'faiscas' && Array.from({ length: 12 }, (_, i) => <i key={i} style={{ '--i': i } as CSSProperties} />)}
    </div>
  );
}

/** Selo do material no canto (só aparece fora do plano grátis). */
const CHIP: Partial<Record<CartaDoPiloto['material'], string>> = { plus: 'Plus', elite: 'Elite', lider: 'Líder', lider_plus: 'Líder Plus' };

/**
 * Carta do Piloto (seção 48): foto em pé (ou raposa/capacete), divisão, escudo do paddock,
 * insígnias em destaque, nome e os seis números (ou, com `modulo_nota_carta`, a nota e os 4 pilares, seção 51.2). O material vem de `carta.material`.
 * `previa` mostra uma foto ainda não salva (Editar perfil).
 */
export function CartaPiloto({ psnId, avatarCaminho, carta, insignias = [], previa, semFoto, semFundo, comoTitulo, emAvaliacao = false }: {
  psnId: string;
  avatarCaminho: string | null | undefined;
  /** A foto é a recortada, sem fundo (seção 48.1a): fica sobre o material, sem esfumar as bordas. */
  semFundo?: boolean;
  carta: CartaDoPiloto;
  insignias?: Indicador[];
  previa?: string | null;
  /** Escolha ainda não salva (Editar perfil); senão, a do banco. */
  semFoto?: SemFotoCarta;
  /** O nome é o título da página (perfil). */
  comoTitulo?: boolean;
  /** Fase de avaliação (seção 68.4): "Em avaliação" no lugar da divisão. */
  emAvaliacao?: boolean;
}) {
  const [falhou, setFalhou] = useState(false);
  // Fora do Editar perfil (que manda `semFundo`), a recortada vem do banco quando vale (opção ligada e plano).
  const recortadaDoBanco = semFundo === undefined && !previa ? urlAvatar(carta.foto_sem_fundo) : null;
  const url = previa ?? recortadaDoBanco ?? urlAvatar(avatarCaminho);
  const recortada = semFundo ?? !!recortadaDoBanco;
  const comFoto = !!url && !falhou;
  const divisao = divisaoDaCarta(carta.divisao, emAvaliacao);
  const Nome = comoTitulo ? 'h1' : 'strong';
  const figura = (semFoto ?? carta.sem_foto) === 'capacete' ? <Capacete /> : <Raposa />;
  const m = carta.material;
  // Loja da carta (seção 73): o layout troca o visual do material; a animação vai por cima.
  const layout = carta.layout ?? null;

  // Layout de escudo (seção 73.8): a carta em 3D de verdade, outro formato.
  if (ehEscudo(layout)) {
    return (
      <CartaEscudo layout={layout} psnId={psnId} avatarCaminho={avatarCaminho} carta={carta} previa={previa}
        semFundo={semFundo} emAvaliacao={emAvaliacao} />
    );
  }

  return (
    <div className={`carta mat-${carta.material}${layout ? ` lay lay-${layout}` : ''}`}>
      <div className="carta-miolo">
        {m === 'plus' && !layout && <Caudas />}
        <div className={!comFoto ? 'carta-foto vazia' : recortada ? 'carta-foto recortada' : 'carta-foto'}>
          {comFoto ? <img src={url!} alt="" onError={() => setFalhou(true)} /> : figura}
        </div>
        <div className="carta-esmaecer" aria-hidden />
        {CHIP[m] && <span className="carta-chip">{CHIP[m]}</span>}

        <div className="carta-lado">
          <div className={`carta-divisao ${divisao.classe}`}>
            <span className="carta-rotulo">Divisão</span>
            <b>{divisao.nome}</b>
            <i aria-hidden />
          </div>
          {carta.paddock && (
            <span className="carta-escudo" title={carta.paddock.nome}>
              <Escudo caminho={carta.paddock.escudo_caminho} sigla={carta.paddock.sigla} tamanho={materialDeLider(m) ? 48 : 30} />
            </span>
          )}
          {insignias.length > 0 && (
            <ul className="carta-insignias" aria-label="Insígnias em destaque">
              {insignias.map((i) => (
                <li key={i.selo} title={`${INFO_SELO[i.selo].nome} · ${nomeDoNivel(i.nivel)}`}>
                  <SeloRaposa simbolo={i.selo} nivel={i.nivel} tamanho={materialDeLider(m) ? 26 : 28} />
                </li>
              ))}
            </ul>
          )}
        </div>

        {carta.faixa && (
          <div className={`carta-faixa ${metalDaFaixa(carta.faixa)}`} title={textoFaixa(carta.faixa)}>
            <svg viewBox="86 26 84 68" aria-hidden><polygon points="98,90 90,44 112,64 128,30 144,64 166,44 158,90" /></svg>
            <span>{textoFaixa(carta.faixa)}</span>
          </div>
        )}

        <div className={psnId.length > 12 ? 'carta-nome longo' : 'carta-nome'}>
          <Nome>{psnId}</Nome>
          <i aria-hidden />
        </div>

        {carta.ve_nota ? (
          <div className="carta-nota">
            <div className="carta-nota-total" title="Nota da carta (40 a 99)">
              <b>{textoNota(carta.nota)}</b>
              <span>Nota</span>
            </div>
            <dl className="carta-pilares">
              {pilaresDaCarta(carta.nota).map((p) => (
                <div key={p.sigla} title={p.nome}><dt aria-label={p.nome}>{p.sigla}</dt><dd>{p.valor}</dd></div>
              ))}
            </dl>
          </div>
        ) : (
          <dl className="carta-numeros">
            {numerosDaCarta(carta.numeros).map((n) => (
              <div key={n.rotulo}><dt>{n.rotulo}</dt><dd>{n.valor}</dd></div>
            ))}
          </dl>
        )}
        {m === 'elite' && !layout && <div className="carta-brilho" aria-hidden />}
        {carta.animacao && <AnimacaoCarta id={carta.animacao} />}
      </div>
    </div>
  );
}
