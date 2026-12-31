import React, { useState, useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { motion } from 'framer-motion';
import { Plus, Check, FolderPlus } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Checkbox } from '@/components/ui/checkbox';
import ReusableModal from '@/components/ui/reusable-modal';

interface AddToListMenuProps {
  mediaId: number;
  mediaType: 'movie' | 'tv' | 'collection';
  title: string;
  posterPath: string;
  onClose: () => void;
  movieCount?: number; // Nombre de films dans la collection
}

const AddToListMenu: React.FC<AddToListMenuProps> = ({
  mediaId,
  mediaType,
  title,
  posterPath,
  onClose,
  movieCount
}) => {
  console.log('AddToListMenu rendered with:', { mediaId, mediaType, title, posterPath });
  
  const { t } = useTranslation();
  const [lists, setLists] = useState<any[]>([]);
  const [showCreateForm, setShowCreateForm] = useState(false);
  const [newListName, setNewListName] = useState('');
  const [addedToList, setAddedToList] = useState<string | null>(null);
  const [isClosing, setIsClosing] = useState(false);

  useEffect(() => {
    const savedLists = JSON.parse(localStorage.getItem('custom_lists') || '[]');
    setLists(savedLists);
  }, []);

  const handleClose = () => {
    setIsClosing(true);
    setTimeout(() => {
      onClose();
      setIsClosing(false);
    }, 300);
  };

  // Les ids de liste peuvent être des nombres (créées depuis le profil) ou
  // des chaînes (créées ici) : on compare toujours en chaîne.
  const handleAddToList = (rawListId: string | number) => {
    const listId = String(rawListId);
    console.log('Adding to list:', listId, { mediaId, mediaType, title, posterPath });

    const updatedLists = lists.map(list => {
      if (String(list.id) === listId) {
        const itemExists = (list.items ?? []).some((item: any) => 
          item.id === mediaId && item.type === mediaType
        );

        if (!itemExists) {
          return {
            ...list,
            items: [
              {
                id: mediaId,
                type: mediaType,
                title,
                poster_path: posterPath,
                addedAt: new Date().toISOString()
              },
              ...list.items
            ]
          };
        }
      }
      return list;
    });

    localStorage.setItem('custom_lists', JSON.stringify(updatedLists));
    setLists(updatedLists);
    
    // Afficher le feedback visuel
    setAddedToList(listId);
    
    // Fermer le menu après l'ajout
    setTimeout(() => {
      handleClose();
    }, 1000);
  };

  const toggle = (rawListId: string | number) => {
    const updated = lists.map((list) => {
      if (String(list.id) !== String(rawListId)) return list;
      const items = list.items ?? [], here = (item: any) => item.id === mediaId && item.type === mediaType;
      return { ...list, items: items.some(here) ? items.filter((item: any) => !here(item))
        : [{ id: mediaId, type: mediaType, title, poster_path: posterPath, addedAt: new Date().toISOString() }, ...items] };
    });
    localStorage.setItem('custom_lists', JSON.stringify(updated));
    setLists(updated);
  };

  const handleCreateList = () => {
    if (newListName.trim()) {
      const newList = {
        id: Date.now().toString(),
        name: newListName.trim(),
        items: [{
          id: mediaId,
          type: mediaType,
          title,
          poster_path: posterPath,
          addedAt: new Date().toISOString()
        }],
        createdAt: new Date().toISOString()
      };

      const updatedLists = [...lists, newList];
      localStorage.setItem('custom_lists', JSON.stringify(updatedLists));
      setLists(updatedLists);
      setNewListName('');
      setShowCreateForm(false);
    }
  };

  const handleCreateCollectionList = () => {
    if (mediaType === 'collection') {
      // Créer une nouvelle liste dans custom_lists avec le nom de la collection
      const newList = {
        id: Date.now().toString(),
        name: title,
        items: [{
          id: mediaId,
          type: mediaType,
          title,
          poster_path: posterPath,
          addedAt: new Date().toISOString()
        }],
        createdAt: new Date().toISOString()
      };

      const updatedLists = [...lists, newList];
      localStorage.setItem('custom_lists', JSON.stringify(updatedLists));
      setLists(updatedLists);
      
      // Afficher le feedback visuel
      setAddedToList(newList.id);
      
      // Fermer le menu après l'ajout
      setTimeout(() => {
        handleClose();
      }, 1000);
    }
  };

  return (
    <>
    <ReusableModal isOpen={!isClosing} onClose={handleClose} title={t('lists.addToList')} className="max-w-md">
      
      {/* Bouton spécial pour créer une liste avec le nom de la collection */}
      {mediaType === 'collection' && !lists.some(list => list.name === title) && (
        <motion.button
          whileHover={{ scale: 1.02 }}
          whileTap={{ scale: 0.98 }}
          onClick={handleCreateCollectionList}
          disabled={addedToList !== null}
          className={`w-full flex items-center justify-center gap-2 p-3 rounded-[14px] transition-colors mb-4 ${
            addedToList !== null
              ? 'bg-green-600 text-white cursor-not-allowed'
              : 'bg-red-600 hover:bg-red-700 text-white'
          }`}
        >
          <FolderPlus className="w-4 h-4" />
          {t('lists.createListNamed', { name: title })}
          {!!movieCount && <span className="text-sm opacity-75">({movieCount} {t('lists.movies')})</span>}
        </motion.button>
      )}
      
      {addedToList && (
        <motion.div
          initial={{ opacity: 0, y: -10 }}
          animate={{ opacity: 1, y: 0 }}
          className="mb-4 p-3 bg-green-600/20 border border-green-500/30 rounded-lg text-green-400 text-sm"
        >
          ✓ {t('lists.addedSuccess')}
        </motion.div>
      )}
      
      {lists.length === 0 ? (
        <div className="text-center py-8">
          <FolderPlus className="w-16 h-16 text-gray-400 mx-auto mb-4" />
          <p className="text-gray-400 mb-4">{t('lists.noLists')}</p>
          <button
            onClick={() => setShowCreateForm(true)}
            className="bg-red-600 hover:bg-red-700 text-white px-4 py-2 rounded-[14px] transition-colors"
          >
            {t('lists.createFirstList')}
          </button>
        </div>
      ) : (
        <>
          <div className="space-y-2 max-h-96 overflow-y-auto">
            {lists.map(list => {
              const checked = (list.items ?? []).some((item: any) => item.id === mediaId && item.type === mediaType);
              return (
                <label key={list.id} className="flex min-h-12 cursor-pointer items-center justify-between gap-3 rounded-xl px-3 py-3 transition-colors hover:bg-white/10">
                  <span className="min-w-0 truncate">{list.name}</span>
                  <Checkbox checked={checked} onCheckedChange={() => toggle(list.id)} aria-label={list.name} />
                </label>
              );
            })}
          </div>
          
          <div className="mt-4 pt-4 border-t border-gray-700">
            <button
              onClick={() => setShowCreateForm(true)}
              className="w-full flex items-center justify-center gap-2 bg-white/10 hover:bg-white/20 text-white px-4 py-2 rounded-lg transition-colors"
            >
              <FolderPlus className="w-4 h-4" />
              {t('lists.createNewList')}
            </button>
          </div>
          <Button className="mt-3 w-full" onClick={handleClose}>{t('common.done')}</Button>
        </>
      )}
    </ReusableModal>

    <ReusableModal isOpen={showCreateForm} onClose={() => setShowCreateForm(false)} title={t('lists.createNewList')} className="max-w-sm">
      <input
        type="text"
        value={newListName}
        onChange={(e) => setNewListName(e.target.value)}
        placeholder={t('lists.listName')}
        className="w-full p-3 bg-white/10 rounded-xl mb-4 text-white placeholder-gray-400 focus:outline-none focus:ring-2 focus:ring-white border border-gray-600"
        autoFocus
      />
      <div className="flex gap-3">
        <button
          onClick={() => setShowCreateForm(false)}
          className="flex-1 bg-gray-600 hover:bg-gray-500 text-white px-4 py-2 rounded-xl transition-colors"
        >
          {t('common.cancel')}
        </button>
        <button
          onClick={handleCreateList}
          disabled={!newListName.trim()}
          className="flex-1 bg-red-600 hover:bg-red-700 disabled:bg-gray-600 text-white px-4 py-2 rounded-[14px] transition-colors"
        >
          {t('lists.create')}
        </button>
      </div>
    </ReusableModal>
    </>
  );
};

export default AddToListMenu;
