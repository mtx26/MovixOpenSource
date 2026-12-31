// Explorer : profil commun + trois entrées qui mènent aux écrans, Top 10 des membres tiré des tendances, panne à la demande.
module.exports=(app,{express,lire,ecrire})=>{const addedAt='2026-12-29T19:00:00.000Z',airDate='2027-01-10';
 const pret=(async()=>{for(const id of ['p1','p2','p3']){const d=await lire(id),ajoute=(k,...v)=>{const [i,type,title,poster_path]=v;d[k]=JSON.stringify([{id:i,type,title,poster_path,addedAt},...JSON.parse(d[k]||'[]')])};
  ajoute('watchlist_movie',105,'movie','Retour vers le futur','/iCgFtDUZxN8iUzNBCisjUrBmg2q.jpg');ajoute('watchlist_tv',224377,'tv','Harry Potter','/jsLSC0Wmy2pcZdyAdE2qglVneK9.jpg');
  d.episodeReleaseAlerts=JSON.stringify({'224377_s1_e4':{id:'224377_s1_e4',showId:'224377',showName:'Harry Potter',season:1,episode:4,airDate,notifyBeforeDays:Math.max(0,Math.ceil((new Date(airDate)-Date.now())/864e5)),createdAt:'2026-12-25T00:00:00Z',dismissed:false}});await ecrire(id,d)}})();
 // Profil remis comme au départ : les essais ne se gênent plus.
 let debut;const gele=pret.then(async()=>{debut=Object.fromEntries(await Promise.all(['p1','p2','p3'].map(async i=>[i,JSON.stringify(await lire(i))])))});
 app.get('/neuf',async(_q,s)=>{await gele;for(const i in debut)await ecrire(i,JSON.parse(debut[i]));s.json({})});
 // Profil reçu à la liaison, choisi par une simple lecture d'adresse.
 app.get('/profil/:id',async(q,s)=>{await fetch(`http://${q.headers.host}/lien/${q.params.id}`,{method:'PUT'});s.json({})});
 let coupe=false;app.get('/coupe/:x',(q,s)=>{coupe=q.params.x==='1';s.json({})});
 app.use(async(q,s,n)=>{await pret;coupe&&(/^\/3\//.test(q.path)||/top10|wishboard|wrapped|livetv|shared-lists|purstream/.test(q.path))?s.status(500).json({}):n()});
 require('./annee.cjs')(app);
 app.get('/api/top10/:k',async(q,s)=>{const r=await fetch(`http://127.0.0.1:8098/3/trending/${q.params.k==='movies'?'movie':'tv'}/${q.query.period==='day'?'day':'week'}?language=fr-FR`).then(r=>r.json());
  s.json({top10:r.results.slice(0,10).map(f=>({contentId:String(f.id),title:f.title||f.name,overview:f.overview,posterPath:f.poster_path,backdropPath:f.backdrop_path,voteAverage:f.vote_average,releaseDate:f.release_date||f.first_air_date}))})});
 // Recommandations du profil : deux films regardés, un genre, et les goûts proches, tirés du même catalogue.
 app.get('/api/recommendations/personalized',async(q,s)=>{const l=async p=>(await fetch('http://127.0.0.1:8098/3/'+p+(p.includes('?')?'&':'?')+'language='+(q.query.language||'fr-FR')).then(r=>r.json())).results||[];
  const f=x=>x.filter(i=>i.poster_path).slice(0,12).map(i=>({id:i.id,title:i.title||i.name,mediaType:i.media_type||(i.title?'movie':'tv'),posterPath:i.poster_path,backdropPath:i.backdrop_path,overview:i.overview,voteAverage:i.vote_average,releaseDate:i.release_date||i.first_air_date}));
  const [a,b,g,m]=await Promise.all([l('movie/693134/recommendations'),l('movie/105/recommendations'),l('discover/movie?with_genres=878&sort_by=popularity.desc'),l('tv/95396/recommendations')]);
  s.json({success:true,becauseYouWatched:[{title:'Dune : Deuxième partie',sourceId:693134,sourceType:'movie',items:f(a)},{title:'Retour vers le futur',sourceId:105,sourceType:'movie',items:f(b)}],topGenres:[{genreId:878,genreName:'Science-fiction',items:f(g)}],trendingForYou:[],usersAlsoWatched:f(m),profileSummary:null})});
 // Direct : quatre chaînes inventées, aucun serveur ne répond.
 const chaines=['Canal Fictif','Sport Direct 1','Ciné Soir','Info Continue'];
 app.get('/api/livetv/manifest',(_q,s)=>s.json({catalogs:[{id:'vavoo_france',name:'France'}]}));
 app.get('/api/livetv/catalog/tv/:id',(_q,s)=>s.json({metas:chaines.map((name,i)=>({id:`vavoo_${i+1}`,name}))}));
 app.get('/api/livetv/stream/tv/:id',(_q,s)=>s.json({streams:[]}));
 // Recherche : le deuxième titre n'a pas d'affiche, celle du troisième est illisible.
 app.get('/3/search/multi',async(q,s)=>{const r=await fetch('http://127.0.0.1:8098'+q.originalUrl).then(r=>r.json());
  const f=(r.results||[]).filter(x=>x.media_type!=='person');if(f[1])f[1].poster_path=null;if(f[2])f[2].poster_path='/absente.jpg';s.json(r)});
 app.listen(8097,'127.0.0.1');
 // Le compte répond tard : 12 s, l'appli abandonne à 15 s.
 app.get('/api/profiles/:id/data',(q,s,n)=>{const j=s.json.bind(s);
  if(/:8097$/.test(q.headers.host))s.json=b=>j({...b,data:{...b.data,anti_spoiler:JSON.stringify({enabled:true,episodeNames:true,episodeImages:true,episodeOverviews:true,nextEpisodeInfo:true})}});
  setTimeout(n,12000)});
 // Générique de 100 à 119 s dans la vidéo de 2 min, pour une seule série : l'autre garde une fin sans générique connu.
 app.get('/api/segments/tv/66732',(_q,s)=>s.json({found:true,segments:[{type:'outro',start:100,end:119,source:'skipdb',confidence:1,candidates:[{source:'skipdb',start:100,end:119,confidence:1}]}]}));
 // Film 438631 : une VOSTFR avec le son français (celui du lecteur par défaut) et le son anglais, tous deux muets.
 const piste=(l,n,d)=>`#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",LANGUAGE="${l}",NAME="${n}",DEFAULT=${d},AUTOSELECT=YES,URI="/son/${l}/index.m3u8"`;
 app.get('/deux-sons.m3u8',(_q,s)=>s.type('application/vnd.apple.mpegurl').send(['#EXTM3U','#EXT-X-VERSION:6','#EXT-X-INDEPENDENT-SEGMENTS',piste('fr','Français','YES'),piste('en','English','NO'),
  '#EXT-X-STREAM-INF:BANDWIDTH=240000,RESOLUTION=640x360,FRAME-RATE=30.000,CODECS="avc1.4d401e,mp4a.40.2",AUDIO="a"','/hls/360p/index.m3u8',''].join('\n')));
 app.use('/son/:l',express.static(__dirname+'/son'));
 app.get('/api/purstream/:t/438631/stream',(q,s)=>s.json({sources:[{name:'Flux VOSTFR',url:`http://${q.headers.host}/deux-sons.m3u8`,format:'m3u8'}]}));
};
