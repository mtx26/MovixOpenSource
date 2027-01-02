// Six points : dates personnelles, chaînes et listes favorites, salons publics avec affiche, progression estimée d'un lecteur web.
const un=(id,type,title,poster_path,jour)=>({id,type,title,poster_path,addedAt:`2027-01-0${jour}T10:00:00.000Z`});
const jour=(n)=>new Date(Date.now()+n*864e5).toISOString().slice(0,10);
const SIX={ live_tv_favorite_channels:JSON.stringify(['France 2','Arte','TF1'].map((name,i)=>({key:'vavoo:c'+i,source:'vavoo',id:'c'+i,name,poster:null,kind:'channel',addedAt:'2027-01-01T10:00:00.000Z'}))),
 shared_list_favorites:JSON.stringify([{shareCode:'hiver2027'},{shareCode:'retiree1'}]),
 movixCalendarEntries:JSON.stringify([{id:'a',title:'Soirée Dune',date:jour(1),time:'20:30',category:'movie',recurrence:'none',link:{mediaType:'movie',tmdbId:693134,posterPath:'/8b8R8l88Qje9dn9OE8PY05Nxl1X.jpg'}},{id:'b',title:'Ciné-club',date:jour(1),category:'other',customCategory:'Entre amis',recurrence:'weekly'}])};
const L={shareCode:'hiver2027',listName:'Films d’hiver',username:'Nina',avatar:null,likesCount:12,sharedAt:1798700000000,items:[un(129,'movie','Le Voyage de Chihiro','/12TAqK0AUgdcYE9ZYZ9r7ASbH5Q.jpg',1),un(27205,'movie','Inception','/qmDpIHrmpJINaRKAfWQfftjCdyi.jpg',1),un(693134,'movie','Dune : Deuxième partie','/8b8R8l88Qje9dn9OE8PY05Nxl1X.jpg',1),un(95396,'tv','Severance','/xmjW474DJ27bqTYNvS4MvraJgiQ.jpg',1)]};
const S=(id,code,title,poster,n,s,e)=>({id,code,title,poster,mediaType:s?'tv':'movie',participantCount:n,maxParticipants:10,seasonNumber:s??null,episodeNumber:e??null});
// « À voir » : Dune, deuxième partie, commencé (il reste 1 h 40).
const V={watchlist_movie:JSON.stringify([{id:693134,type:'movie',title:'Dune : Deuxième partie',poster_path:'/8b8R8l88Qje9dn9OE8PY05Nxl1X.jpg',addedAt:'2027-01-01T10:00:00.000Z'}]),watchlist_tv:'[]',watched_movie:'[]',
 progress_693134:JSON.stringify({position:3960,duration:9960,timestamp:'2027-01-01T20:00:00.000Z'})};
// Cinq sources : deux VF en 1080p et 720p, une muette, et deux VOSTFR dont une lente, mesurées pendant la lecture.
const M=process.cwd()+'/tools/mock/media/hls/360p/',fs=require('fs');
const maitre=(h)=>`#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=${Math.round(h*16/9)}x${h},CODECS="avc1.4d401e"\n/long.m3u8\n`;
module.exports=(app,o)=>{for(const p of ['p1','p2'])o.lire(p).then(v=>o.ecrire(p,{...v,...V,...SIX}));
 app.get('/api/shared-lists/list/:code',(q,s)=>q.params.code==='hiver2027'?s.json(L):s.status(404).json({}));
 app.get('/api/history/title',(q,s)=>s.json({title:q.query.id==='157336'?{status:'in_progress',retired:false,animeMode:false,estimated:true,position:4060,duration:10140,season:null,episode:null,lastWatchedAt:'2027-01-01T20:00:00.000Z',episodes:[]}:null}));
 app.use('/seg',(q,s)=>s.sendFile(M+q.path.slice(1)));
 app.get('/long.m3u8',(_q,s)=>{const l=fs.readFileSync(M+'index.m3u8','utf8').split('\n'),i=l.findIndex(x=>x.startsWith('#EXTINF')),b=l.slice(i).filter(x=>x&&!x.includes('ENDLIST')).map(x=>x[0]==='#'?x:'/seg/'+x);s.type('application/vnd.apple.mpegurl').send(l.slice(0,i).concat(...Array.from({length:84},(_,n)=>(n?['#EXT-X-DISCONTINUITY']:[]).concat(b)),'#EXT-X-ENDLIST').join('\n'))});
 app.get('/q/:h/:ms/maitre.m3u8',(q,s)=>setTimeout(()=>+q.params.h?s.type('application/vnd.apple.mpegurl').send(maitre(+q.params.h)):s.sendStatus(404),+q.params.ms));
 const noms=[['Bravo VF - pulse',720,50],['Bravo VF - onyx',1080,50],['Bravo VF - vega',0,50],['Bravo VOSTFR - pulse',1080,3000],['Bravo VOSTFR - onyx',480,11000]];
 app.get('/api/purstream/:t/:id/stream',(q,s)=>s.json({sources:noms.map(([name,h,ms])=>({name,url:`http://${q.headers.host}/q/${h}/${ms}/maitre.m3u8`,format:'m3u8'}))}));};
module.exports.V=V;
