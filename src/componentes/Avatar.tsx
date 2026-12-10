import { useState } from 'react';
import { urlAvatar } from '../lib/avatar';

/** Foto do piloto em círculo; sem foto (ou se falhar), as iniciais do ID da PSN. `previa` mostra uma foto ainda não salva. */
export function Avatar({ caminho, nome, tamanho = 40, previa }: {
  caminho: string | null | undefined; nome: string; tamanho?: number; previa?: string | null;
}) {
  const [falhou, setFalhou] = useState(false);
  const url = previa ?? urlAvatar(caminho);
  const estilo = { width: tamanho, height: tamanho, fontSize: tamanho * 0.38 };
  if (url && !falhou) {
    return <img className="avatar" src={url} alt="" width={tamanho} height={tamanho} style={estilo} onError={() => setFalhou(true)} />;
  }
  const iniciais = nome.replace(/[^A-Za-z0-9]/g, '').slice(0, 2).toUpperCase() || '?';
  return <span className="avatar sem-foto" style={estilo} aria-hidden>{iniciais}</span>;
}
