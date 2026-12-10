-- Racing Ignition — Carta do Piloto liberada para todos (14/10, decisão do Vitor; seções 48 e 49)
-- Todos veem a carta no perfil e o dono pode compartilhá-la. O material continua o do Piloto
-- para todos enquanto modulo_planos = 0 (o administrador vê o de verdade).
update parametros set valor = 1 where chave = 'modulo_carta';
