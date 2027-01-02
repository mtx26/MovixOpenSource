// Huit écrans acceptés le 2 janvier. Troisième titre d'« À voir » : une série que TVmaze découpe autrement.
const un=(id,type,title,poster_path,jour)=>({id,type,title,poster_path,addedAt:`2027-01-0${jour}T10:00:00.000Z`});
const jour=(n)=>new Date(Date.now()+n*864e5).toISOString().slice(0,10);
const V={watchlist_movie:JSON.stringify([un(157336,'movie','Interstellar','/1pnigkWWy8W032o9TKDneBa3eVK.jpg',2)]),watchlist_tv:JSON.stringify([un(94605,'tv','Arcane','/ypS7R36Vjcn51zZsXsta5onnaCo.jpg',1),un(71446,'tv','La Casa de Papel','/reEMJA1uzscCbkpeRJeTT2bjqUp.jpg',1)]),watched_movie:'[]',watched_tv:'[]',
 live_tv_favorite_channels:JSON.stringify(['France 2','Arte','TF1'].map((name,i)=>({key:'vavoo:c'+i,source:'vavoo',id:'c'+i,name,poster:null,kind:'channel',addedAt:'2027-01-01T10:00:00.000Z'}))),
 shared_list_favorites:JSON.stringify([{shareCode:'hiver2027'},{shareCode:'retiree1'}]),
 movixCalendarEntries:JSON.stringify([{id:'a',title:'Soirée Dune',date:jour(1),time:'20:30',category:'movie',recurrence:'none',link:{mediaType:'movie',tmdbId:693134,posterPath:'/8b8R8l88Qje9dn9OE8PY05Nxl1X.jpg'}},{id:'b',title:'Ciné-club',date:jour(1),category:'other',customCategory:'Entre amis',recurrence:'weekly'}])};
const L={shareCode:'hiver2027',listName:'Films d’hiver',username:'Nina',avatar:null,likesCount:12,sharedAt:1798700000000,items:[un(129,'movie','Le Voyage de Chihiro','/12TAqK0AUgdcYE9ZYZ9r7ASbH5Q.jpg',1),un(27205,'movie','Inception','/qmDpIHrmpJINaRKAfWQfftjCdyi.jpg',1),un(693134,'movie','Dune : Deuxième partie','/8b8R8l88Qje9dn9OE8PY05Nxl1X.jpg',1),un(95396,'tv','Severance','/xmjW474DJ27bqTYNvS4MvraJgiQ.jpg',1)]};
const S=(id,code,title,poster,n,s,e)=>({id,code,title,poster,mediaType:s?'tv':'movie',participantCount:n,maxParticipants:10,seasonNumber:s??null,episodeNumber:e??null});
const M=process.cwd()+'/tools/mock/media/hls/360p/',fs=require('fs');
const D=(id,tmdb_id,media_type,status,vote_count)=>({id,tmdb_id,media_type,status,vote_count,has_voted:false,notes:[],statusHistory:[]});
module.exports=(app,o)=>{app.get('/api/wishboard',(_q,s)=>s.json({requests:[D(1,693134,'movie','pending',42),D(2,94605,'tv','searching',31),D(3,157336,'movie','added',18)],has_more:false,stats:{total:'1284',pending:'312',added_this_month:'47',movies:'846',tv:'438'}}));
 for(const p of ['p1','p2'])o.lire(p).then(v=>o.ecrire(p,{...v,...V}));
 app.get('/api/watchparty/public',(_q,s)=>s.json({rooms:[S('1','ABCDE1','Dune : Deuxième partie','https://image.tmdb.org/t/p/w1280/8b8R8l88Qje9dn9OE8PY05Nxl1X.jpg',3),S('2','ABCDE2','Arcane','/ypS7R36Vjcn51zZsXsta5onnaCo.jpg',5,1,4),S('3','ABCDE3','Une vidéo sans affiche',null,10)]}));
 app.get('/api/shared-lists/list/:code',(q,s)=>q.params.code==='hiver2027'?s.json(L):s.status(404).json({}));
 app.get('/api/history/title',(q,s)=>s.json({title:q.query.id==='157336'?{status:'in_progress',retired:false,animeMode:false,estimated:true,position:4060,duration:10140,season:null,episode:null,lastWatchedAt:'2027-01-01T20:00:00.000Z',episodes:[]}:null}));
 // Une vidéo de deux heures : vingt minutes d'images, répétées.
 app.use('/seg',(q,s)=>s.sendFile(M+q.path.slice(1)));
 app.get('/long.m3u8',(_q,s)=>{const l=fs.readFileSync(M+'index.m3u8','utf8').split('\n'),i=l.findIndex(x=>x.startsWith('#EXTINF')),b=l.slice(i).filter(x=>x&&!x.includes('ENDLIST')).map(x=>x[0]==='#'?x:'/seg/'+x);s.type('application/vnd.apple.mpegurl').send(l.slice(0,i).concat(...Array.from({length:60},(_,n)=>(n?['#EXT-X-DISCONTINUITY']:[]).concat(b)),'#EXT-X-ENDLIST').join('\n'))});
 app.get('/api/purstream/:t/:id/stream',(q,s)=>s.json({sources:[{name:'Flux VF',url:`http://${q.headers.host}/long.m3u8`,format:'m3u8'}]}));};
module.exports.V=V;
