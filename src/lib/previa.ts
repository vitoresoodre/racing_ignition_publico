import { useEffect, useState } from 'react';

/** URL temporária para mostrar uma imagem recortada antes de salvar. */
export function usePrevia(foto: Blob | null): string | null {
  const [url, setUrl] = useState<string | null>(null);
  useEffect(() => {
    if (!foto) { setUrl(null); return; }
    const u = URL.createObjectURL(foto);
    setUrl(u);
    return () => URL.revokeObjectURL(u);
  }, [foto]);
  return url;
}
