import { useEffect, useState, type ChangeEvent } from 'react';
import { comprimirPrint, enviarPrint, linksDosPrints, removerPrint } from '../lib/prints';
import { mensagemDeErro } from '../lib/supabase';
import { formatarDia } from '../lib/formato';
import type { PrintResultado, TipoPrint } from '../lib/tipos';
import { Erro } from './comuns';

/** Links assinados dos prints ativos (caminho → endereço), refeitos quando a lista muda. */
export function useLinksPrints(ativos: PrintResultado[]): Record<string, string> {
  const [links, setLinks] = useState<Record<string, string>>({});
  const chave = ativos.map((p) => p.id).join(',');
  useEffect(() => {
    let vivo = true;
    linksDosPrints(ativos).then((l) => { if (vivo) setLinks(l); }).catch(() => undefined);
    return () => { vivo = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [chave]);
  return links;
}

/** Enviar (até o limite, comprimindo no aparelho) e remover prints, com o erro da última ação. */
export function useEnvioPrints(lobbyId: string, quantos: number, max: number, onMudou?: () => void, tipo: TipoPrint = 'resultado') {
  const [enviando, setEnviando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);

  const escolher = async (e: ChangeEvent<HTMLInputElement>) => {
    const arquivos = Array.from(e.target.files ?? []).slice(0, Math.max(0, max - quantos));
    e.target.value = '';
    if (arquivos.length === 0) return;
    setEnviando(true);
    setErro(null);
    try {
      for (const a of arquivos) await enviarPrint(lobbyId, await comprimirPrint(a), tipo);
    } catch (err) {
      setErro(mensagemDeErro(err));
    }
    setEnviando(false);
    onMudou?.();
  };

  const remover = async (id: string) => {
    setErro(null);
    try {
      await removerPrint(id);
    } catch (err) {
      setErro(mensagemDeErro(err));
    }
    onMudou?.();
  };

  return { enviando, erro, escolher, remover };
}

/**
 * Prints da tela de resultado do GT7 (seção 20): miniaturas que abrem em tamanho
 * real, e, para quem pode, enviar (até o limite) e remover.
 */
export function PrintsResultado({ lobbyId, prints, max = 0, podeEnviar = false, podeRemover = false, onMudou }: {
  lobbyId: string;
  prints: PrintResultado[];
  max?: number;
  podeEnviar?: boolean;
  podeRemover?: boolean;
  onMudou?: () => void;
}) {
  const ativos = prints.filter((p) => !p.apagado_em);
  const apagado = prints.find((p) => p.apagado_em);
  const links = useLinksPrints(ativos);
  const { enviando, erro, escolher, remover } = useEnvioPrints(lobbyId, ativos.length, max, onMudou);

  return (
    <div className="prints">
      {ativos.length > 0 && (
        <ul className="prints-lista">
          {ativos.map((p, i) => (
            <li key={p.id}>
              <a href={links[p.caminho]} target="_blank" rel="noreferrer" aria-label={`Abrir o print ${i + 1}`}>
                {links[p.caminho] ? <img src={links[p.caminho]} alt={`Print ${i + 1} do resultado`} loading="lazy" /> : <span className="prints-carregando" />}
              </a>
              {podeRemover && (
                <button type="button" className="prints-remover" aria-label={`Remover o print ${i + 1}`} onClick={() => remover(p.id)}>×</button>
              )}
            </li>
          ))}
        </ul>
      )}
      {ativos.length === 0 && apagado && (
        <p className="pequeno fraco">Print apagado em {formatarDia(apagado.apagado_em!)} (guardado por 30 dias após a publicação). O resultado continua valendo.</p>
      )}
      {podeEnviar && ativos.length < max && (
        <label className={`botao secundario pequeno${enviando ? ' desabilitado' : ''}`}>
          {enviando ? 'Enviando…' : ativos.length ? '+ Outro print' : '+ Enviar print'}
          <input type="file" accept="image/*" multiple hidden disabled={enviando} onChange={escolher} />
        </label>
      )}
      {erro && <Erro>{erro}</Erro>}
    </div>
  );
}
