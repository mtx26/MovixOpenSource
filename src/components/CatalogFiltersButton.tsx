import { SlidersHorizontal } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { DetailsLinkButton } from './details/DetailsButton';
import { filtersSearchHref, type GenreSearchMediaType } from '@/utils/genreSearchLink';

/** « Filtres » des pages Films, Séries et Animés : ouvre la recherche, filtres dépliés sur ce type. */
export default function CatalogFiltersButton({ mediaType }: { mediaType: GenreSearchMediaType }) {
  const { t } = useTranslation();
  return (
    <div className="mb-3 flex justify-end">
      <DetailsLinkButton to={filtersSearchHref(mediaType)} size="compact" icon={<SlidersHorizontal aria-hidden="true" />}>
        {t('search.filters')}
      </DetailsLinkButton>
    </div>
  );
}
