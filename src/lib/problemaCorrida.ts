/**
 * "Relatar um problema" na tela do lobby (seção 26.8, 15/10): a primeira escolha é onde foi o
 * problema. **No lançamento do resultado** vira contestação (seção 20.3); **com um piloto na pista**
 * vira incidente (seção 26). Cada opção diz se vale agora e, se não, por quê. Parte pura, testada em
 * `tests/problemaCorrida.test.ts`; o banco confere tudo de novo.
 */

export type OpcaoProblema = { pode: boolean; motivo: string | null };

/** Contestação do resultado: só competitiva, publicada, de quem está no resultado (menos o host), até o prazo. */
export function opcaoResultado(c: {
  competitiva: boolean;
  publicado: boolean;
  souHost: boolean;
  noResultado: boolean;
  temAberta: boolean;
  agora: number;
  prazo: number | null;
}): OpcaoProblema {
  const nao = (motivo: string) => ({ pode: false, motivo });
  if (!c.competitiva) return nao('Só o resultado de competitiva ou de Liga pode ser contestado.');
  if (!c.publicado || c.prazo === null) return nao('O resultado ainda não foi publicado.');
  if (c.souHost) return nao('Como host, corrija o resultado direto.');
  if (!c.noResultado) return nao('Você não está no resultado desta corrida.');
  if (c.agora > c.prazo) return nao('O prazo para contestar o resultado acabou.');
  if (c.temAberta) return nao('Você já tem uma contestação aberta nesta corrida.');
  return { pode: true, motivo: null };
}

/** Incidente com um piloto na pista: quem estava no grid, do início do lobby até o prazo, até o máximo por corrida. */
export function opcaoPista(c: {
  noGrid: boolean;
  agora: number;
  largada: number;
  prazo: number;
  meus: number;
  max: number;
}): OpcaoProblema {
  const nao = (motivo: string) => ({ pode: false, motivo });
  if (!c.noGrid) return nao('Só quem estava no grid aponta um lance.');
  if (c.agora < c.largada) return nao('Disponível depois do início do lobby.');
  if (c.agora > c.prazo) return nao('O prazo para apontar um lance acabou.');
  if (c.meus >= c.max) return nao(`Você já abriu ${c.max === 1 ? 'o incidente' : `os ${c.max} incidentes`} desta corrida.`);
  return { pode: true, motivo: null };
}
