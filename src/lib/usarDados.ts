import { useCallback, useEffect, useRef, useState } from 'react';
import { mensagemDeErro } from './supabase';

/**
 * Repete `fn` a cada `ms` só com a aba visível. Escondida (outra aba, app em segundo plano),
 * para de consultar o banco; ao voltar, roda na hora se já passou o intervalo. Devolve a
 * função que desliga. (Banco travou em 11/11 com as consultas repetidas a cada minuto.)
 */
export function aCadaComAbaVisivel(fn: () => void, ms: number): () => void {
  let ultima = Date.now();
  const rodar = () => { ultima = Date.now(); fn(); };
  const intervalo = setInterval(() => { if (!document.hidden) rodar(); }, ms);
  const aoMudar = () => { if (!document.hidden && Date.now() - ultima >= ms) rodar(); };
  document.addEventListener('visibilitychange', aoMudar);
  return () => {
    clearInterval(intervalo);
    document.removeEventListener('visibilitychange', aoMudar);
  };
}

/**
 * Carrega dados assíncronos com estado de carregamento e erro.
 * `atualizarACada` (ms) recarrega em segundo plano, sem piscar a tela (só com a aba visível).
 */
export function useDados<T>(carregar: () => Promise<T>, dependencias: unknown[], atualizarACada?: number) {
  const [dados, setDados] = useState<T | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const [carregando, setCarregando] = useState(true);
  const carregarRef = useRef(carregar);
  carregarRef.current = carregar;

  const recarregar = useCallback(async (silencioso = false) => {
    if (!silencioso) setCarregando(true);
    try {
      setDados(await carregarRef.current());
      setErro(null);
    } catch (e) {
      setErro(mensagemDeErro(e));
    } finally {
      setCarregando(false);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, dependencias);

  useEffect(() => { recarregar(); }, [recarregar]);
  // Separado: ligar ou desligar a recarga (página do lobby perto da largada) não recarrega a tela.
  useEffect(() => {
    if (!atualizarACada) return;
    return aCadaComAbaVisivel(() => recarregar(true), atualizarACada);
  }, [recarregar, atualizarACada]);

  return { dados, erro, carregando, recarregar };
}

/** Executa uma ação (botão) guardando o estado "enviando" e a mensagem de erro. */
export function useAcao() {
  const [enviando, setEnviando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);

  const executar = useCallback(async (acao: () => Promise<unknown>): Promise<boolean> => {
    setEnviando(true);
    setErro(null);
    try {
      await acao();
      return true;
    } catch (e) {
      setErro(mensagemDeErro(e));
      return false;
    } finally {
      setEnviando(false);
    }
  }, []);

  return { enviando, erro, setErro, executar };
}
