// Pasta dos dados baixados (backups e registros), fora do OneDrive: têm e-mails,
// pagamentos e fotos de todos e não devem ir para nuvem nenhuma. RI_DADOS troca o lugar.
import { homedir } from 'node:os';
import { join } from 'node:path';

export const DADOS = process.env.RI_DADOS || join(homedir(), 'RacingIgnition-dados');
