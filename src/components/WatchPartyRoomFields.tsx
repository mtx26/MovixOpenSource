import React, { useId, useRef } from 'react';
import { Globe } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { SmoothRange } from '@/components/ui/SmoothRange';
import { Switch } from '@/components/ui/switch';

/** Visibilité du salon : même choix à la création et dans les paramètres. */
export const RoomVisibilityChoice: React.FC<{ isPublic: boolean; onChange: (isPublic: boolean) => void }> = ({ isPublic, onChange }) => {
  const { t } = useTranslation();
  const labelId = useId();
  return (
    <div className="flex items-center gap-3">
      <Globe className="h-5 w-5 shrink-0 text-white/60" aria-hidden="true" />
      <span id={labelId} className="flex-1 text-sm font-medium text-white">{t('watchParty.visibleInPublicRooms')}</span>
      <Switch checked={isPublic} onCheckedChange={onChange} aria-labelledby={labelId} />
    </div>
  );
};

/** Nombre de places : même curseur à la création et dans les paramètres. */
export const RoomSeatsRange: React.FC<{ value: number; onCommit: (max: number) => void }> = ({ value, onCommit }) => {
  const { t } = useTranslation();
  const outputRef = useRef<HTMLSpanElement>(null);
  return (
    <div className="flex items-center gap-3">
      <SmoothRange
        label={t('watchParty.maxParticipants')}
        min={2}
        max={50}
        step={1}
        value={value}
        outputRef={outputRef}
        onPreview={() => {}}
        onCommit={onCommit}
        className="flex-1"
      />
      <span ref={outputRef} className="min-w-[3rem] px-2 py-1 bg-white/5 border border-white/10 rounded-lg text-center text-sm tabular-nums text-white">
        {value}
      </span>
    </div>
  );
};
