/** Conseil sous une panne : hors ligne, on le dit, comme sur les télés. */
export const connectionAdvice = (): 'common.checkConnection' | 'common.offline' =>
  navigator.onLine === false ? 'common.offline' : 'common.checkConnection';
