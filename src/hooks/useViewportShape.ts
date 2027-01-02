import { useEffect, useState } from 'react';
import { readViewportShape } from '../utils/playerPromptOffset';
import type { ViewportShape } from '../utils/playerPromptOffset';

/**
 * Forme du lecteur, relue sur événement seulement.
 *
 * La lire à chaque rendu forcerait un recalcul de style plusieurs fois par
 * seconde pendant la lecture.
 */
export function useViewportShape(): ViewportShape {
  const [shape, setShape] = useState<ViewportShape>(readViewportShape);

  useEffect(() => {
    const update = () => setShape(readViewportShape());
    window.addEventListener('resize', update);
    window.addEventListener('orientationchange', update);
    document.addEventListener('fullscreenchange', update);
    return () => {
      window.removeEventListener('resize', update);
      window.removeEventListener('orientationchange', update);
      document.removeEventListener('fullscreenchange', update);
    };
  }, []);

  return shape;
}
