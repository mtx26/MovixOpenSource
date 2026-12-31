// Explorer : profil commun + trois entrées qui mènent aux écrans, Top 10 des membres tiré des tendances, panne à la demande.
module.exports=(app,{lire,ecrire})=>{const addedAt='2026-12-29T19:00:00.000Z',airDate='2027-01-10';
 const pret=(async()=>{for(const id of ['p1','p2','p3']){const d=await lire(id),ajoute=(k,...v)=>{const [i,type,title,poster_path]=v;d[k]=JSON.stringify([{id:i,type,title,poster_path,addedAt},...JSON.parse(d[k]||'[]')])};
  ajoute('watchlist_movie',105,'movie','Retour vers le futur','/iCgFtDUZxN8iUzNBCisjUrBmg2q.jpg');ajoute('watchlist_tv',224377,'tv','Harry Potter','/jsLSC0Wmy2pcZdyAdE2qglVneK9.jpg');
  d.episodeReleaseAlerts=JSON.stringify({'224377_s1_e4':{id:'224377_s1_e4',showId:'224377',showName:'Harry Potter',season:1,episode:4,airDate,notifyBeforeDays:Math.max(0,Math.ceil((new Date(airDate)-Date.now())/864e5)),createdAt:'2026-12-25T00:00:00Z',dismissed:false}});await ecrire(id,d)}})();
 let coupe=false;app.put('/coupe/:x',(q,s)=>{coupe=q.params.x==='1';s.json({})});
 app.use(async(q,s,n)=>{await pret;coupe&&(/^\/3\//.test(q.path)||/top10/.test(q.path))?s.status(500).json({}):n()});
 app.get('/api/top10/:k',async(q,s)=>{const r=await fetch(`http://127.0.0.1:8098/3/trending/${q.params.k==='movies'?'movie':'tv'}/${q.query.period==='day'?'day':'week'}?language=fr-FR`).then(r=>r.json());
  s.json({top10:r.results.slice(0,10).map(f=>({contentId:String(f.id),title:f.title||f.name,overview:f.overview,posterPath:f.poster_path,backdropPath:f.backdrop_path,voteAverage:f.vote_average,releaseDate:f.release_date||f.first_air_date}))})})};
