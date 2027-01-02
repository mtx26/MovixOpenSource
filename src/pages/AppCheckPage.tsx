import { useCallback, useEffect } from 'react';
import { createPortal } from 'react-dom';
import TurnstileWidget from '@/components/TurnstileWidget';
import { TURNSTILE_SITE_KEY } from '@/utils/turnstileKeys';

type AppMessage = { type: 'ready' } | { type: 'token'; token: string };

/** L'appli iPhone affiche cette page dans une fenêtre et reçoit ses messages. */
const tellApp = (message: AppMessage) => {
  (window as unknown as { webkit?: { messageHandlers?: { movixCheck?: { postMessage: (body: AppMessage) => void } } } })
    .webkit?.messageHandlers?.movixCheck?.postMessage(message);
};

/**
 * `/app-check` : la vérification anti-robot seule, pour l'appli iPhone. Turnstile
 * ne marche que dans une page web ; l'appli envoie ensuite le jeton avec son
 * commentaire, comme le fait le site.
 */
const AppCheckPage = () => {
  const onToken = useCallback((token: string) => {
    if (token) tellApp({ type: 'token', token });
  }, []);

  useEffect(() => {
    tellApp({ type: 'ready' });
    // Turnstile désactivé : le serveur ne regarde pas le jeton.
    if (!TURNSTILE_SITE_KEY) tellApp({ type: 'token', token: 'disabled' });
  }, []);

  // Par-dessus tout : ni menu, ni intro, ni fenêtre du site.
  return createPortal(
    <main className="fixed inset-0 z-[2147483647] flex items-center justify-center bg-[#1f1f1f]">
      <TurnstileWidget onTokenChange={onToken} forceChallenge />
    </main>,
    document.body,
  );
};

export default AppCheckPage;
