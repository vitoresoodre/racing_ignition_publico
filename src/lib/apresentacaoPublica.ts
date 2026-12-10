import { useEffect, useState } from 'react';
import { supabase } from './supabase';

/**
 * O que a página de apresentação (seção 64) precisa saber sem login, pela função pública
 * `apresentacao_publica()`: se ela está ligada (`modulo_apresentacao`) e quantos dias de
 * Piloto Plus a conta nova ganha (0 com o teste grátis desligado, seção 29.7).
 */
export interface ApresentacaoPublica { ligada: boolean; testePlusDias: number }

const DESLIGADA: ApresentacaoPublica = { ligada: false, testePlusDias: 0 };
let pedido: Promise<ApresentacaoPublica> | null = null;

/** Uma chamada só, dividida entre o Layout e a página. Erro (ou função ainda não criada) = desligada. */
function lerApresentacao(): Promise<ApresentacaoPublica> {
  // Só no `npm run dev`: ?apresentacao=1 mostra a página sem ligar o parâmetro (para testar sem login).
  const forcada = import.meta.env.DEV && new URLSearchParams(window.location.search).get('apresentacao') === '1';
  pedido ??= (async () => {
    const { data, error } = await supabase.rpc('apresentacao_publica');
    if (error || !data) return { ...DESLIGADA, ligada: forcada };
    const d = data as { ligada?: boolean; teste_plus_dias?: number };
    return { ligada: d.ligada === true || forcada, testePlusDias: Number(d.teste_plus_dias) || 0 };
  })().catch(() => ({ ...DESLIGADA, ligada: forcada }));
  return pedido;
}

/** `null` enquanto carrega. */
export function useApresentacaoPublica(ativo = true): ApresentacaoPublica | null {
  const [valor, setValor] = useState<ApresentacaoPublica | null>(null);
  useEffect(() => {
    if (!ativo) return;
    let vivo = true;
    lerApresentacao().then((v) => { if (vivo) setValor(v); });
    return () => { vivo = false; };
  }, [ativo]);
  return valor;
}
