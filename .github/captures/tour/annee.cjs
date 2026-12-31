// Bilan et demandes fictifs, sur de vrais titres : l'affiche vient de TMDB, comme sur le serveur.
const M='http://127.0.0.1:8098';
const affiche=(t,id)=>fetch(`${M}/3/${t}/${id}?language=fr-FR`).then(r=>r.json()).then(d=>d.poster_path||null,()=>null);
const jours=n=>new Date(Date.now()-n*864e5).toISOString();
const D=(id,tmdb_id,media_type,status,vote_count,plus={})=>({id,tmdb_id,media_type,season_number:0,status,vote_count,has_voted:false,notes:[],statusHistory:[],...plus});
const tout=[
 D(1,224377,'tv','searching',412,{season_number:1,has_voted:true,notes:[{note:'Sera ajoutée dès la sortie du premier épisode.'}],statusHistory:[{status:'pending',changed_at:jours(40)},{status:'searching',reason:'Une source est en cours de vérification',changed_at:jours(6)}]}),
 D(2,693134,'movie','added',388),D(3,95396,'tv','added',301,{season_number:2}),D(4,872585,'movie','pending',274,{has_voted:true}),D(5,209867,'tv','pending',233,{season_number:2}),
 D(6,157336,'movie','added',198),D(7,94997,'tv','not_found_recent',176,{season_number:3}),D(8,27205,'movie','rejected',120),D(9,1396,'tv','added',117),D(10,603,'movie','not_found',96),
 D(11,66732,'tv','pending',88,{season_number:5}),D(12,155,'movie','added',75),D(13,76331,'tv','pending',61),D(14,680,'movie','searching',54)];
module.exports=app=>{
 app.get('/api/wrapped/generate/:y',async(q,s)=>{
  if(+q.params.y<2025)return s.json({success:true,wrapped:null,progress:{completionPercent:35}});
  const t=[[95396,'Severance','tv',1310],[94997,'House of the Dragon','tv',1260],[209867,'Frieren','anime',820],[693134,'Dune : Deuxième partie','movie',498],[872585,'Oppenheimer','movie',181]];
  const mois=[310,120,640,90,0,220,410,530,180,260,720,890];
  s.json({success:true,wrapped:{year:+q.params.y,stats:{totalMinutes:mois.reduce((a,b)=>a+b),uniqueTitles:64,totalActiveDays:121,longestStreak:9,percentile:82},persona:{title:'Le Voyageur',emoji:'🚀',subtitle:"Tu vis mieux dans d'autres mondes"},
   topContent:await Promise.all(t.map(async([tmdbId,title,type,minutes])=>({tmdbId,title,type,minutes,poster_path:await affiche(type==='movie'?'movie':'tv',tmdbId)}))),
   topGenres:[{name:'Science-Fiction',percent:41},{name:'Drame',percent:27},{name:'Animation',percent:12},{name:'Thriller',percent:9},{name:'Aventure',percent:6}],monthlyGraph:mois.map((minutes,i)=>({month:i+1,minutes}))}})});
 app.get('/api/wishboard',(q,s)=>s.json({requests:tout.filter(r=>!q.query.status||r.status===q.query.status),has_more:false}));
 app.get('/api/wishboard/user/requests',(_q,s)=>s.json({requests:[tout[0],tout[3]]}));
 app.get('/api/wishboard/user/votes',(_q,s)=>s.json({requests:[tout[0],tout[3]]}));
};
