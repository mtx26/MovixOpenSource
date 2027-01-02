// « À voir » : Avengers : Endgame (qui a une version « Encore ») puis Arcane, résumés des séries cachés par l'anti-spoil.
const un=(id,type,title,poster_path,jour)=>({id,type,title,poster_path,addedAt:`2027-01-0${jour}T10:00:00.000Z`});
const V={watchlist_movie:JSON.stringify([un(299534,'movie','Avengers : Endgame','/bR8ISy1O9XQxqiy0fQFw2BX72RQ.jpg',2)]),watchlist_tv:JSON.stringify([un(94605,'tv','Arcane','/ypS7R36Vjcn51zZsXsta5onnaCo.jpg',1)]),watched_movie:'[]',watched_tv:'[]',
 anti_spoiler:JSON.stringify({enabled:true,episodeOverviews:true})};
module.exports=(app,o)=>{for(const p of ['p1','p2'])o.lire(p).then(v=>o.ecrire(p,{...v,...V}));};
module.exports.V=V;
