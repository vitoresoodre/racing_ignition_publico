import { useMemo, type KeyboardEvent as ReactKeyboardEvent, type MouseEvent as ReactMouseEvent, type ReactNode, type TouchEvent as ReactTouchEvent } from 'react';
import {
  closestCenter, DndContext, KeyboardSensor, MouseSensor, TouchSensor, useSensor, useSensors,
  type Announcements, type DragEndEvent, type KeyboardSensorOptions,
} from '@dnd-kit/core';
import { arrayMove, SortableContext, sortableKeyboardCoordinates, useSortable, verticalListSortingStrategy } from '@dnd-kit/sortable';
import { restrictToParentElement, restrictToVerticalAxis } from '@dnd-kit/modifiers';
import { CSS } from '@dnd-kit/utilities';

/**
 * Lista ordenável por arrastar (seção 22). No celular, segurar ~150 ms e arrastar,
 * para não brigar com a rolagem; no computador, arrasta direto. Pelo teclado, foco
 * na alça ⠿, espaço para pegar, setas para mover, espaço para soltar.
 * Botões, caixas de escolha e links dentro da linha não começam o arrasto.
 */

const ehControle = (alvo: EventTarget | null) =>
  alvo instanceof Element && !!alvo.closest('select, input, textarea, a, button:not([data-alca])');

class SensorMouse extends MouseSensor {
  static activators = [{
    eventName: 'onMouseDown' as const,
    handler: ({ nativeEvent: e }: ReactMouseEvent) => e.button === 0 && !ehControle(e.target),
  }];
}

class SensorToque extends TouchSensor {
  static activators = [{
    eventName: 'onTouchStart' as const,
    handler: ({ nativeEvent: e }: ReactTouchEvent) => e.touches.length <= 1 && !ehControle(e.target),
  }];
}

class SensorTeclado extends KeyboardSensor {
  static activators = [{
    eventName: 'onKeyDown' as const,
    handler: (e: ReactKeyboardEvent, opcoes: KeyboardSensorOptions, contexto: { active: { node: { current: HTMLElement | null } } }) =>
      (e.target as HTMLElement).dataset.alca !== undefined
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      && (KeyboardSensor.activators[0].handler as any)(e, opcoes, contexto),
  }];
}

const semMovimento = () => typeof window !== 'undefined' && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

export interface PropsLinhaArrastavel {
  /** Vai na alça ⠿ (botão com foco). */
  alca: { ref: (el: HTMLElement | null) => void; props: Record<string, unknown> };
  arrastando: boolean;
}

function Linha({ chave, nome, children }: { chave: string; nome: string; children: (p: PropsLinhaArrastavel) => ReactNode }) {
  const { attributes, listeners, setNodeRef, setActivatorNodeRef, transform, transition, isDragging } = useSortable({
    id: chave,
    transition: semMovimento() ? null : undefined,
  });
  return (
    <li ref={setNodeRef} {...listeners} className={isDragging ? 'arrastando' : undefined}
      style={{ transform: CSS.Translate.toString(transform), transition }}>
      {children({
        alca: { ref: setActivatorNodeRef, props: { ...attributes, 'data-alca': '', 'aria-label': `Mover ${nome}`, 'aria-roledescription': 'item arrastável' } },
        arrastando: isDragging,
      })}
    </li>
  );
}

export function OrdemArrastavel<T>({ itens, chave, nome, onReordenar, rotulo, className, children }: {
  itens: T[];
  chave: (item: T) => string;
  /** Nome falado pelo leitor de tela. */
  nome: (item: T) => string;
  onReordenar: (chaves: string[]) => void;
  rotulo: string;
  className?: string;
  children: (item: T, indice: number, p: PropsLinhaArrastavel) => ReactNode;
}) {
  const chaves = itens.map(chave);
  const sensores = useSensors(
    useSensor(SensorMouse, { activationConstraint: { distance: 4 } }),
    useSensor(SensorToque, { activationConstraint: { delay: 150, tolerance: 6 } }),
    useSensor(SensorTeclado, { coordinateGetter: sortableKeyboardCoordinates }),
  );
  const nomePorChave = useMemo(() => new Map(itens.map((i) => [chave(i), nome(i)])), [itens, chave, nome]);
  const posicao = (id: unknown) => chaves.indexOf(String(id)) + 1;
  const quem = (id: unknown) => nomePorChave.get(String(id)) ?? 'piloto';

  const anuncios: Announcements = {
    onDragStart: ({ active }) => `Pegou ${quem(active.id)}, na linha ${posicao(active.id)}.`,
    onDragOver: ({ active, over }) => (over ? `${quem(active.id)} vai para a linha ${posicao(over.id)}.` : `${quem(active.id)} fora da lista.`),
    onDragEnd: ({ active, over }) => (over ? `${quem(active.id)} solto na linha ${posicao(over.id)}.` : `${quem(active.id)} solto.`),
    onDragCancel: ({ active }) => `Cancelado. ${quem(active.id)} voltou para a linha ${posicao(active.id)}.`,
  };

  const soltar = ({ active, over }: DragEndEvent) => {
    if (!over || active.id === over.id) return;
    onReordenar(arrayMove(chaves, chaves.indexOf(String(active.id)), chaves.indexOf(String(over.id))));
  };

  return (
    <DndContext sensors={sensores} collisionDetection={closestCenter} onDragEnd={soltar}
      modifiers={[restrictToVerticalAxis, restrictToParentElement]}
      accessibility={{
        announcements: anuncios,
        screenReaderInstructions: { draggable: 'Para mudar a ordem: espaço para pegar, setas para cima e para baixo para mover, espaço para soltar, Esc para cancelar.' },
      }}>
      <SortableContext items={chaves} strategy={verticalListSortingStrategy}>
        <ol className={className} aria-label={rotulo}>
          {itens.map((item, i) => (
            <Linha key={chave(item)} chave={chave(item)} nome={nome(item)}>
              {(p) => children(item, i, p)}
            </Linha>
          ))}
        </ol>
      </SortableContext>
    </DndContext>
  );
}
