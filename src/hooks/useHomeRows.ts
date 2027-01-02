import { useEffect, useState } from 'react';
import { HOME_ROWS_EVENT, readHomeRows, type HomeRows } from '@/utils/homeRows';

const EVENTS = [HOME_ROWS_EVENT, 'sync_storage_updated', 'storage'];

/** Rangées de l'accueil, suivies quand elles changent ici, dans un autre onglet ou par la synchronisation. */
export function useHomeRows(): HomeRows {
  const [rows, setRows] = useState(() => readHomeRows());
  useEffect(() => {
    const refresh = () => setRows((previous) => {
      const next = readHomeRows();
      return JSON.stringify(next) === JSON.stringify(previous) ? previous : next;
    });
    EVENTS.forEach((name) => window.addEventListener(name, refresh));
    return () => EVENTS.forEach((name) => window.removeEventListener(name, refresh));
  }, []);
  return rows;
}
