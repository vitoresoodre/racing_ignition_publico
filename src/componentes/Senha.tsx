import { useState } from 'react';

export interface Requisito { texto: string; ok: boolean }

/** Regras mínimas de senha (cadastro e nova senha). */
export function requisitosSenha(senha: string): Requisito[] {
  return [
    { texto: 'Pelo menos 8 caracteres', ok: senha.length >= 8 },
    { texto: 'Pelo menos uma letra', ok: /[A-Za-z]/.test(senha) },
    { texto: 'Pelo menos um número', ok: /\d/.test(senha) },
  ];
}

export const cumpre = (lista: Requisito[]) => lista.every((r) => r.ok);

/** Lista de requisitos que vai ficando verde conforme o piloto digita. */
export function Requisitos({ lista, id }: { lista: Requisito[]; id: string }) {
  return (
    <ul className="requisitos" id={id}>
      {lista.map((r) => (
        <li key={r.texto} className={r.ok ? 'ok' : ''}>
          <span aria-hidden>{r.ok ? '✓' : '•'}</span>
          {r.texto}
          <span className="sr-only">{r.ok ? ' (cumprido)' : ' (pendente)'}</span>
        </li>
      ))}
    </ul>
  );
}

/** Campo de senha com botão para mostrar o que foi digitado. */
export function CampoSenha({ valor, onChange, novo, descricao, id }: {
  valor: string; onChange: (v: string) => void; novo: boolean; descricao?: string; id?: string;
}) {
  const [visivel, setVisivel] = useState(false);
  return (
    <div className="senha">
      <input id={id} type={visivel ? 'text' : 'password'} value={valor} onChange={(e) => onChange(e.target.value)} required
        autoComplete={novo ? 'new-password' : 'current-password'} aria-describedby={descricao} />
      <button type="button" className="botao secundario pequeno" onClick={() => setVisivel(!visivel)}
        aria-label={visivel ? 'Esconder senha' : 'Mostrar senha'}>
        {visivel ? 'Esconder' : 'Mostrar'}
      </button>
    </div>
  );
}
