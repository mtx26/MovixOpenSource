import { useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { toast } from 'sonner';
import { takeSessionEnded } from '../utils/accountAuth';

/** Dit pourquoi on se retrouve déconnecté sur l'accueil. */
const SessionEndedNotice: React.FC = () => {
  const { t } = useTranslation();
  useEffect(() => {
    if (takeSessionEnded()) toast.error(t('auth.sessionEnded'), { duration: 10_000 });
  }, [t]);
  return null;
};

export default SessionEndedNotice;
