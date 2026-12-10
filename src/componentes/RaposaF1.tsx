/**
 * Raposa pilotando um carro de Fórmula (novidade do lobby de F1, seção 62): a cabeça do símbolo
 * do app, sorrindo, no cockpit, com as linhas de velocidade atrás.
 */
export function RaposaF1({ tamanho = 260 }: { tamanho?: number }) {
  return (
    <svg viewBox="0 0 320 170" width={tamanho} height={(tamanho * 170) / 320} aria-hidden className="raposa-f1">
      {/* Linhas de velocidade */}
      <g className="raposa-f1-vento" stroke="#F6EEE3" strokeWidth="5" strokeLinecap="round" opacity=".55">
        <path d="M4,78 H34 M14,98 H40 M2,118 H26" />
      </g>
      <g className="raposa-f1-carro">
        {/* Asa traseira */}
        <rect x="38" y="44" width="10" height="62" rx="2" fill="#5b5550" />
        <rect x="30" y="40" width="44" height="12" rx="3" fill="#E0452B" stroke="#17110C" strokeWidth="3" />
        {/* Cabeça da raposa no cockpit (atrás do carro) */}
        <g transform="translate(139,14) scale(0.31)">
          <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill="#EE8A2C" stroke="#17110C" strokeWidth="8" strokeLinejoin="round" />
          <polygon points="66,60 94,92 56,112" fill="#17110C" />
          <polygon points="190,60 162,92 200,112" fill="#17110C" />
          <polygon points="42,130 100,138 128,178 156,138 214,130 170,168 128,220 86,168" fill="#F6EEE3" />
          <path d="M78,126 Q93,110 108,126 M148,126 Q163,110 178,126" fill="none" stroke="#17110C" strokeWidth="9" strokeLinecap="round" />
          <ellipse cx="74" cy="146" rx="10" ry="6" fill="#E0452B" opacity=".6" />
          <ellipse cx="182" cy="146" rx="10" ry="6" fill="#E0452B" opacity=".6" />
          <path d="M112,180 Q128,196 144,180" fill="none" stroke="#17110C" strokeWidth="7" strokeLinecap="round" />
        </g>
        {/* Carroceria: traseira, tampa do motor, cockpit e o bico comprido */}
        <path d="M44,118 L46,92 Q60,80 96,76 L132,72 Q150,84 168,86 L204,86 Q214,78 222,92 L300,108 Q306,112 300,118 Z"
          fill="#EE8A2C" stroke="#17110C" strokeWidth="4" strokeLinejoin="round" />
        {/* Faixa e número */}
        <path d="M70,104 H270" stroke="#17110C" strokeWidth="5" strokeLinecap="round" />
        <circle cx="112" cy="94" r="11" fill="#F6EEE3" stroke="#17110C" strokeWidth="3" />
        <text x="112" y="99" textAnchor="middle" fontSize="13" fontWeight="900" fontFamily="system-ui, sans-serif" fill="#17110C">1</text>
        {/* Asa dianteira */}
        <rect x="262" y="116" width="48" height="8" rx="3" fill="#E0452B" stroke="#17110C" strokeWidth="3" />
        {/* Rodas */}
        <g className="raposa-f1-roda">
          <circle cx="86" cy="122" r="27" fill="#17110C" stroke="#5b5550" strokeWidth="3" />
          <circle cx="86" cy="122" r="11" fill="#5b5550" />
          <path d="M86,100 V108 M86,136 V144" stroke="#F2C230" strokeWidth="4" strokeLinecap="round" />
        </g>
        <g className="raposa-f1-roda">
          <circle cx="246" cy="124" r="23" fill="#17110C" stroke="#5b5550" strokeWidth="3" />
          <circle cx="246" cy="124" r="9" fill="#5b5550" />
          <path d="M246,106 V112 M246,136 V142" stroke="#F2C230" strokeWidth="4" strokeLinecap="round" />
        </g>
      </g>
      {/* Brilhos */}
      <path d="M292,30 l4,10 10,4 -10,4 -4,10 -4,-10 -10,-4 10,-4z M250,14 l3,7 7,3 -7,3 -3,7 -3,-7 -7,-3 7,-3z" fill="#F2C230" />
    </svg>
  );
}
