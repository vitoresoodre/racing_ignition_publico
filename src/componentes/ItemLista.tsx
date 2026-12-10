import type { ReactNode } from 'react';

/**
 * Linha das telas de ajuste (Personalizar paddock, Editar perfil): título e resumo à
 * direita; toca e abre embaixo (a tela deixa uma aberta por vez).
 */
export function ItemLista({ id, titulo, resumo, alerta, aberta, onAlternar, children }: {
  id: string; titulo: ReactNode; resumo: string; alerta?: boolean; aberta: boolean; onAlternar: () => void; children: ReactNode;
}) {
  return (
    <div className={aberta ? 'item-personalizar aberto' : 'item-personalizar'}>
      <button type="button" className="linha-personalizar" aria-expanded={aberta} aria-controls={`secao-${id}`} onClick={onAlternar}>
        <span>
          <b>{titulo}</b>
          <small className={alerta ? 'alerta' : undefined}>{resumo}</small>
        </span>
        <span className="seta" aria-hidden>{aberta ? '⌄' : '›'}</span>
      </button>
      {aberta && <div className="corpo-personalizar pilha" id={`secao-${id}`}>{children}</div>}
    </div>
  );
}
