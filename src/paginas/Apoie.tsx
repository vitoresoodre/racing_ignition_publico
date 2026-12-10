import { useState } from 'react';

/** Pix copia e cola (BR Code) da chave aleatória do criador; o QR em public/apoie/pix.svg é gerado a partir dele. */
const PIX_COPIA_E_COLA = '00020126580014br.gov.bcb.pix0136fc5c519f-6c2c-4de0-b1f2-d8e0ff3457155204000053039865802BR5915RACING IGNITION6006BRASIL62070503***63042C32';

/** Página pública do rodapé "Apoie o criador": QR code do Pix e botão de copiar o código. */
export function Apoie() {
  const [copiado, setCopiado] = useState(false);

  const copiar = async () => {
    try {
      await navigator.clipboard.writeText(PIX_COPIA_E_COLA);
    } catch {
      window.prompt('Copie o código Pix:', PIX_COPIA_E_COLA);
      return;
    }
    setCopiado(true);
    setTimeout(() => setCopiado(false), 2500);
  };

  return (
    <div className="apoie pilha">
      <h1>Apoie o criador</h1>
      <p className="fraco">
        O Racing Ignition é gratuito e sem anúncios. Se ele ajuda nas suas corridas, um Pix de qualquer valor
        ajuda a manter o projeto no ar e a trazer novidades.
      </p>

      <figure className="qr-pix">
        <img src="/apoie/pix.svg" alt="QR code do Pix para apoiar o criador" width={240} height={240} />
        <figcaption className="pequeno muito-fraco">Aponte a câmera do app do seu banco</figcaption>
      </figure>

      <div className="pilha" style={{ gap: '.5rem' }}>
        <button type="button" className="botao largo" onClick={copiar}>
          {copiado ? 'Código copiado ✓' : 'Copiar código Pix (copia e cola)'}
        </button>
        <p className="pequeno muito-fraco">
          No celular, copie o código e cole em "Pix copia e cola" no app do banco. Você escolhe o valor, e o app mostra
          o nome de quem recebe antes de confirmar.
        </p>
      </div>

      <p className="agradecimento">Valeu por acelerar junto! 🏁</p>
    </div>
  );
}
