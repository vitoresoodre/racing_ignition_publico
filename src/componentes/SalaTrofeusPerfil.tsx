import { Link } from 'react-router-dom';
import { dados, supabase } from '../lib/supabase';
import { useDados } from '../lib/usarDados';
import { contarMetais, METAL_DA_POSICAO, ordenarVitrine, type Trofeu } from '../lib/trofeus';
import { corDoTrofeu, ImagemTrofeu, placaCurta, VagaTrofeu } from './Trofeus';

/**
 * Bloco "Sala de Troféus" no perfil (seção 67.3), antes das insígnias: grande e chamativo, com os
 * três melhores troféus do piloto ou os espaços vazios (de propósito: motiva a conquistar).
 * Tocar abre a Sala de Troféus na vitrine do piloto.
 */
export function SalaTrofeusPerfil({ pilotoId, souEu }: { pilotoId: string; souEu: boolean }) {
  const { dados: trofeus } = useDados(
    async () => dados(await supabase.from('trofeu').select('*').eq('piloto_id', pilotoId)) as unknown as Trofeu[],
    [pilotoId],
  );
  const lista = ordenarVitrine(trofeus ?? []);
  const metais = contarMetais(lista);
  const vitrine = lista.slice(0, 3);

  return (
    <Link to={`/trofeus?piloto=${pilotoId}`} className="tf-perfil" aria-label="Abrir a Sala de Troféus">
      <div className="tf-perfil-cab">
        <h2>Sala de Troféus</h2>
        {lista.length > 0
          ? <span className="tf-perfil-metais"><i className="o">{metais.ouro}</i><i className="p">{metais.prata}</i><i className="b">{metais.bronze}</i></span>
          : <span className="tf-perfil-seta">›</span>}
      </div>
      <div className="tf-itens">
        {vitrine.map((t) => (
          <span key={t.id} className="tf-item" style={corDoTrofeu(t)}>
            <ImagemTrofeu metal={METAL_DA_POSICAO[t.posicao]} />
            <span className="tf-placa">{placaCurta(t)}</span>
            <small>Turno {t.turno_numero}</small>
          </span>
        ))}
        {Array.from({ length: Math.max(0, 3 - vitrine.length) }, (_, i) => <VagaTrofeu key={i} />)}
      </div>
      <div className="tf-tabua" />
      <p className="tf-perfil-rodape">
        {lista.length > 3 ? `Ver os ${lista.length} troféus` : lista.length > 0 ? 'Ver na Sala de Troféus'
          : souEu ? 'Termine o turno no Top 3 da sua divisão e estreie a sua vitrine.' : 'Vitrine ainda vazia.'}
      </p>
    </Link>
  );
}
