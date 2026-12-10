/** Raposa alegre fazendo joinha (pesquisa do equipamento, seção 58): a cabeça do símbolo do app, de olhos fechados e sorrindo. */
export function RaposaJoinha({ tamanho = 150 }: { tamanho?: number }) {
  return (
    <svg viewBox="0 0 260 240" width={tamanho} height={(tamanho * 240) / 260} aria-hidden className="raposa-joinha">
      <g transform="translate(-14,-14)">
        <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill="#EE8A2C" />
        <polygon points="66,60 94,92 56,112" fill="#17110C" />
        <polygon points="190,60 162,92 200,112" fill="#17110C" />
        <polygon points="42,130 100,138 128,178 156,138 214,130 170,168 128,220 86,168" fill="#F6EEE3" />
        <path d="M78,126 Q93,110 108,126 M148,126 Q163,110 178,126" fill="none" stroke="#17110C" strokeWidth="7" strokeLinecap="round" />
        <ellipse cx="74" cy="146" rx="9" ry="5" fill="#E0452B" opacity=".55" />
        <ellipse cx="182" cy="146" rx="9" ry="5" fill="#E0452B" opacity=".55" />
        <path d="M112,180 Q128,196 144,180" fill="none" stroke="#17110C" strokeWidth="5" strokeLinecap="round" />
        <polygon points="114,202 142,202 128,220" fill="#17110C" />
      </g>
      <g transform="translate(186,120) rotate(-8)">
        <g className="raposa-joinha-mao">
          <rect x="0" y="34" width="50" height="46" rx="12" fill="#EE8A2C" stroke="#17110C" strokeWidth="4" />
          <path d="M6,48 H40 M6,60 H40" stroke="#17110C" strokeWidth="3.5" strokeLinecap="round" />
          <rect x="4" y="-6" width="20" height="48" rx="10" fill="#F6EEE3" stroke="#17110C" strokeWidth="4" />
          <rect x="-4" y="80" width="58" height="14" rx="5" fill="#F6EEE3" stroke="#17110C" strokeWidth="4" />
        </g>
      </g>
      <path d="M236,40 l4,10 10,4 -10,4 -4,10 -4,-10 -10,-4 10,-4z M20,30 l3,7 7,3 -7,3 -3,7 -3,-7 -7,-3 7,-3z" fill="#F2C230" />
    </svg>
  );
}
