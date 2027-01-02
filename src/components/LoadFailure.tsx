import { useTranslation } from 'react-i18next';
import { connectionAdvice } from '@/utils/connectionAdvice';
import { WifiOff } from 'lucide-react';
import { EmptyState } from '@/components/profile/ui';

/** Page injoignable : ce qui manque, quoi faire, et « Réessayer ». Mêmes mots que les applis télé. */
export function LoadFailure({ title, description, onRetry }: { title: string; /** Détail de la panne, sinon le conseil habituel. */ description?: string | null; onRetry: () => void }) {
  const { t } = useTranslation();
  return (
    <div role="alert" className="py-10">
      <EmptyState
        icon={<WifiOff />}
        title={title}
        description={description || t(connectionAdvice())}
        action={{ label: t('common.retry'), onClick: onRetry }}
      />
    </div>
  );
}
