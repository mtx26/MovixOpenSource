// Étiquette de qualité d'une image, la même règle que sur Android TV. Module sans import : testé par node --test.

const QUALITY_CLASSES = [4320, 2160, 1440, 1080, 720, 576, 480, 360, 240, 144];

/** « 1080p » : la classe la plus proche, d'après la largeur autant que la hauteur (un film de 1920×872 est du 1080p). */
export function videoQualityLabel(width: number, height: number): string | null {
  if (height <= 0 && width <= 0) return null;
  const equivalent = Math.max(height, Math.floor((width * 9) / 16));
  const nearest = QUALITY_CLASSES.reduce((best, value) => (Math.abs(value - equivalent) < Math.abs(best - equivalent) ? value : best));
  return `${nearest}p`;
}
