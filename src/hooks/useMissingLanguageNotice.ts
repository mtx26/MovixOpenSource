import { useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { toast } from 'sonner';
import type { MissingLanguage } from '../utils/sourceAutoSelect';

/** Dit une fois, quand le lecteur apparaît, que la langue voulue n'existe pas pour ce titre. */
export function useMissingLanguageNotice(missing: MissingLanguage | null, playerVisible: boolean): void {
  const { t } = useTranslation();
  useEffect(() => {
    if (!missing || !playerVisible) return;
    toast(t('watch.languageMissing', { ...missing }), { position: 'top-left', duration: 4000 });
    // Le même objet ne se redit pas : une nouvelle recherche en crée un autre.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [missing, playerVisible]);
}
