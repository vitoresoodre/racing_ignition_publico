import { useState } from 'react';
import { useDados } from '../lib/usarDados';
import { carregarRegistroLobby, eventoDoLobby, horarioRegistro, textoEvento } from '../lib/registroLobby';
import { Carregando, Erro } from './comuns';

/**
 * Registro do lobby para os comissários (seção 45.4): bloco recolhido; ao abrir, lê do banco quem
 * entrou, saiu, confirmou presença, foi removido, e o que aconteceu com o lobby, com o horário.
 */
export function RegistroLobby({ lobbyId }: { lobbyId: string }) {
  const [aberto, setAberto] = useState(false);
  return (
    <details className="registro-lobby" onToggle={(e) => setAberto((e.target as HTMLDetailsElement).open)}>
      <summary>Registro do lobby<small>quem entrou, saiu e confirmou, com o horário</small></summary>
      {aberto && <ListaRegistro lobbyId={lobbyId} />}
    </details>
  );
}

function ListaRegistro({ lobbyId }: { lobbyId: string }) {
  const registro = useDados(() => carregarRegistroLobby(lobbyId), [lobbyId]);
  if (registro.carregando && !registro.dados) return <Carregando />;
  if (registro.erro) return <Erro>{registro.erro}</Erro>;
  const linhas = registro.dados ?? [];
  if (linhas.length === 0) {
    return (
      <p className="pequeno fraco">
        Nada no banco para este lobby. O registro fica no site por 15 dias depois de baixado para o arquivo do administrador;
        os mais antigos (e os baixados antes de 31/10) estão só no arquivo.
      </p>
    );
  }
  return (
    <>
      <ol className="registro-linhas">
        {linhas.map((r) => (
          <li key={r.id} className={eventoDoLobby(r.evento) ? 'do-lobby' : undefined}>
            <time dateTime={r.em}>{horarioRegistro(r.em)}</time>
            <span>{textoEvento(r)}</span>
          </li>
        ))}
      </ol>
      <small className="muito-fraco">Horários de Brasília, com segundos. O "por" mostra quem fez, quando não foi o próprio piloto.</small>
    </>
  );
}
