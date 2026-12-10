import { Fragment, useState } from 'react';
import { Link } from 'react-router-dom';
import { BannerFechavel, bannersFechados } from './CarrosselInicio';
import { useDados } from '../lib/usarDados';
import { exposicoesAbertas, urlPintura } from '../lib/pinturas';
import { formatarDataHora } from '../lib/formato';

/**
 * Exposição das pinturas aberta (seção 79): cartão no Início e na página do campeonato, com o círculo de
 * story (a foto da pintura mais recente). O toque já abre os stories. Some sozinho quando a votação fecha
 * ou o módulo está desligado (a lista volta vazia). `campeonato` filtra um só.
 */
export function CartaoExposicaoPinturas({ campeonato, fechavel }: { campeonato?: string; fechavel?: boolean }) {
  const { dados } = useDados(exposicoesAbertas, []);
  // No Início (`fechavel`), cada exposição tem o ✕ e a fechada não volta (seção 39.2).
  const [fechados, setFechados] = useState(() => (fechavel ? bannersFechados() : []));
  const lista = (dados ?? []).filter((e) => (!campeonato || e.campeonato_id === campeonato) && !fechados.includes(`pinturas:${e.campeonato_id}`));
  if (!lista.length) return null;
  return (
    <>
      {lista.map((e) => {
        const cartao = (
          <Link to={`/pinturas/${e.campeonato_id}${e.pinturas ? '?ver=1' : ''}`} className="expo-chamada">
            <span className={`expo-chamada-anel${e.votei ? ' visto' : ''}`}>
              {e.capa ? <img src={urlPintura(e.capa)} alt="" /> : <i aria-hidden>🎨</i>}
            </span>
            <span>
              <b>Pinturas · {e.campeonato}</b>
              <small>{e.pinturas} {e.pinturas === 1 ? 'pintura' : 'pinturas'} · votação até {formatarDataHora(e.votacao_ate).toLowerCase()}</small>
            </span>
            <span className="expo-chamada-acao">{e.votei ? '✓ Votou' : e.votacao_aberta && e.pinturas ? 'Votar' : 'Ver'}</span>
          </Link>
        );
        const id = `pinturas:${e.campeonato_id}`;
        return fechavel
          ? <BannerFechavel key={id} id={id} aoFechar={() => setFechados((f) => [...f, id])}>{cartao}</BannerFechavel>
          : <Fragment key={id}>{cartao}</Fragment>;
      })}
    </>
  );
}
