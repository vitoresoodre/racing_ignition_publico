import type { ReactNode } from 'react';
import { Link } from 'react-router-dom';

/**
 * Markdown mínimo para os textos legais (docs/legal): títulos, parágrafos, listas, tabelas,
 * **negrito**, [links](...) e e-mails. Citações (">") e "---" são ignorados, e tudo a partir de
 * "## Notas para o Vitor" fica de fora. Links para os .md de docs/legal viram as rotas do site.
 */
const ROTAS_MD: Record<string, string> = {
  'termos-de-uso.md': '/termos',
  'politica-de-privacidade.md': '/privacidade',
};

const INLINE = /\*\*(.+?)\*\*|\[A DEFINIR:[^\]]*\]|\[([^\]]+)\]\(([^)]+)\)|([\w.+-]+@[\w-]+(?:\.[\w-]+)+)/g;

function inline(texto: string): ReactNode[] {
  const partes: ReactNode[] = [];
  let ultimo = 0;
  for (const m of texto.matchAll(INLINE)) {
    const i = m.index ?? 0;
    if (i > ultimo) partes.push(texto.slice(ultimo, i));
    const k = partes.length;
    if (m[1] !== undefined) partes.push(<strong key={k}>{inline(m[1])}</strong>);
    else if (m[0].startsWith('[A DEFINIR')) partes.push(<mark key={k}>{m[0]}</mark>);
    else if (m[2] !== undefined) {
      const rota = ROTAS_MD[m[3]];
      partes.push(rota
        ? <Link key={k} to={rota}>{m[2]}</Link>
        : <a key={k} href={m[3]} target="_blank" rel="noreferrer">{m[2]}</a>);
    } else partes.push(<a key={k} href={`mailto:${m[4]}`}>{m[4]}</a>);
    ultimo = i + m[0].length;
  }
  if (ultimo < texto.length) partes.push(texto.slice(ultimo));
  return partes;
}

const celulas = (linha: string) => linha.trim().replace(/^\||\|$/g, '').split('|').map((c) => c.trim());

export function Markdown({ texto }: { texto: string }) {
  const corte = texto.indexOf('## Notas para o Vitor');
  const linhas = (corte >= 0 ? texto.slice(0, corte) : texto).replace(/\r/g, '').split('\n');
  const blocos: ReactNode[] = [];
  let i = 0;
  while (i < linhas.length) {
    const linha = linhas[i];
    const k = blocos.length;
    if (!linha.trim() || linha.startsWith('>') || linha.trim() === '---') { i++; continue; }
    const titulo = /^(#{1,3}) (.*)$/.exec(linha);
    if (titulo) {
      const Tag = (['h1', 'h2', 'h3'] as const)[titulo[1].length - 1];
      blocos.push(<Tag key={k}>{inline(titulo[2])}</Tag>);
      i++;
    } else if (linha.startsWith('|')) {
      const tabela: string[] = [];
      while (i < linhas.length && linhas[i].startsWith('|')) tabela.push(linhas[i++]);
      const [cab, , ...corpo] = tabela;
      blocos.push(
        <div key={k} className="legal-tabela">
          <table className="tabela">
            <thead><tr>{celulas(cab).map((c, j) => <th key={j}>{inline(c)}</th>)}</tr></thead>
            <tbody>{corpo.map((l, r) => <tr key={r}>{celulas(l).map((c, j) => <td key={j}>{inline(c)}</td>)}</tr>)}</tbody>
          </table>
        </div>,
      );
    } else if (/^(- |\d+\. )/.test(linha)) {
      const numerada = /^\d/.test(linha);
      const itens: string[] = [];
      while (i < linhas.length && /^(- |\d+\. )/.test(linhas[i])) itens.push(linhas[i++].replace(/^(- |\d+\. )/, ''));
      const Lista = numerada ? 'ol' : 'ul';
      blocos.push(<Lista key={k}>{itens.map((t, j) => <li key={j}>{inline(t)}</li>)}</Lista>);
    } else {
      const paragrafo: string[] = [];
      while (i < linhas.length && linhas[i].trim() && !/^(#|\||- |\d+\. |>|---)/.test(linhas[i])) paragrafo.push(linhas[i++]);
      blocos.push(<p key={k}>{inline(paragrafo.join(' '))}</p>);
    }
  }
  return <>{blocos}</>;
}
