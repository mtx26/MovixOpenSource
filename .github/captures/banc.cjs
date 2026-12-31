// Banc des captures : /3, /t/p et le reste viennent de tools/mock (MOCK) ; comptes, profils et le vrai routeur /api/sync sont ici.
// Un tour peut ajouter ses routes : routes.cjs = (app, {express, profil, lire, ecrire}) => { app.get(…) }, prises avant celles-ci.
const fs=require('fs/promises'),{existsSync}=require('fs'),os=require('os'),path=require('path'),vm=require('vm'),{createRequire}=require('module');
const root=process.cwd(),D=createRequire(process.env.DEPS+'/package.json'),MOCK='http://127.0.0.1:8098',port=8099;
const express=D('express'),policy=require(root+'/API/Mainapi/utils/syncPolicy'),profil=require('./profil.json');
const PROFILS=[{id:'p1',name:'Camille',avatar:'',ageRestriction:0},{id:'p2',name:'Léa',avatar:'',ageRestriction:12},{id:'p3',name:'Noé',avatar:'',ageRestriction:7}];
(async()=>{
 const dir=await fs.mkdtemp(path.join(os.tmpdir(),'sync-')),usersDir=path.join(dir,'data','users');
 const acc=policy.getUserDataFilePath({usersDir},'oauth','fictif'),pf=id=>policy.getProfileFilePath(usersDir,'oauth','fictif',id);
 await fs.mkdir(path.dirname(pf('p1')),{recursive:true});await fs.writeFile(acc,JSON.stringify({profiles:PROFILS}));
 const lire=id=>fs.readFile(pf(id),'utf8').then(JSON.parse,()=>({})),ecrire=(id,v)=>fs.writeFile(pf(id),JSON.stringify(v));
 const graine=Object.fromEntries(Object.entries(profil).map(([k,v])=>[k,JSON.stringify(v)]));for(const p of PROFILS)await ecrire(p.id,graine);
 const filename=root+'/API/Mainapi/routes/sync.js',local=createRequire(filename),module_={exports:{}};let serial=Promise.resolve();
 const stubs={'../middleware/auth':{getAuthIfValid:async()=>({userType:'oauth',userId:'fictif'})},'../mysqlPool':{getPool:()=>({}),withMysqlAdvisoryLock:(_p,_n,t)=>{const c=serial.then(t);serial=c.catch(()=>{});return c}},
  '../utils/accountDataCache':{readAccountData:async f=>JSON.parse(await fs.readFile(f,'utf8'))},
  '../utils/safeFile':{safeWriteFile:async(f,d)=>{await fs.writeFile(f,d);return true},safeWriteJsonFile:async(f,d)=>{await fs.writeFile(f,JSON.stringify(d));return true}},
  'write-file-atomic':async(f,d)=>fs.writeFile(f,d),'uuid':{v4:()=>'x'},'../utils/discord':{logSyncErrorToDiscord:async()=>{}},
  '../utils/redisRateLimitStore':{createRedisRateLimitStore:()=>({})},'express-rate-limit':Object.assign(()=>(_a,_b,n)=>n(),{ipKeyGenerator:v=>v}),
  '../utils/historyImport':{applyMarkOps:async()=>{},ensureImported:async()=>'already',marksOfProfile:()=>({marks:[],complete:true}),mirrorSyncOps:async()=>{},pruneProgressKeys:()=>[],touchesMarks:()=>false},
  '../utils/historyStore':{createHistoryStore:()=>({})},'../utils/mediaStore':{createDefaultMediaStore:()=>({})}};
 const req=r=>{if(r in stubs)return stubs[r];try{return local(r)}catch(e){if(r.startsWith('.')&&!/Cannot find module '[^.\/]/.test(e.message))throw e;return D(r)}};
 vm.runInNewContext(await fs.readFile(filename,'utf8'),{module:module_,exports:module_.exports,__dirname:path.join(dir,'routes'),require:req,Buffer,structuredClone,setInterval,clearInterval,setTimeout,clearTimeout,process:{on(){}},console},{filename});
 const app=express();let encours=0,rates=0;const listes={};
 app.use((q,s,n)=>{console.log(q.method,q.path);s.set({'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'*','Access-Control-Allow-Methods':'*'});q.method==='OPTIONS'?s.sendStatus(204):n()});
 // Pour les tours : lire ou remplacer les données d'un profil, choisir celui que la télé reçoit à la liaison.
 let lie='p1';app.put('/lien/:id',(q,s)=>{lie=q.params.id;s.json({})});
 app.get('/etat/:id',async(q,s)=>s.json(await lire(q.params.id)));
 app.put('/etat/:id',express.json({limit:'5mb'}),async(q,s)=>{await ecrire(q.params.id,{...await lire(q.params.id),...q.body});s.json({})});
 if(existsSync(__dirname+'/tour/routes.cjs'))require('./tour/routes.cjs')(app,{express,profil,lire,ecrire});
 app.get('/api/profiles',(_q,s)=>s.json({success:true,profiles:PROFILS}));
 app.get('/api/profiles/:id/data',async(q,s)=>s.json({success:true,data:await module_.exports.readProfileData('oauth','fictif',q.params.id)}));
 app.post('/api/tv/link/start',(_q,s)=>s.json({deviceCode:'d'.repeat(43),userCode:'ABCDE',verificationUrl:'https://exemple.invalid/tv',expiresIn:600,interval:3}));
 app.post('/api/tv/link/poll',(_q,s)=>s.json({status:'approved',token:'fictif',userType:'oauth',userId:'fictif',profileId:lie,profile:PROFILS.find(p=>p.id===lie)}));
 app.use('/hls',express.static(root+'/tools/mock/media/hls'));
 app.get('/api/purstream/:t/:id/stream',(q,s)=>s.json({sources:[{name:'Flux VF',url:`http://${q.headers.host}/hls/master.m3u8`,format:'m3u8'}]}));
 app.use('/api',module_.exports);
 // Images encore en route ou ratées, et contenu des listes TMDB servies : dit si une capture mérite d'être gardée.
 app.get('/bilan',(_q,s)=>s.json({encours,rates,listes}));
 app.use(async(q,s)=>{const image=q.path.startsWith('/t/p/');encours++;s.on('close',()=>encours--);
  try{const r=await fetch(MOCK+q.originalUrl),b=Buffer.from(await r.arrayBuffer());if(image&&!r.ok)rates++;
   if(q.path.startsWith('/3/')&&r.ok)try{const j=JSON.parse(b);if(j.page&&j.results){const u=new URL(q.originalUrl,MOCK);u.searchParams.delete('api_key');u.searchParams.sort();listes[u.pathname+u.search]=j.results.map(x=>x.id).join()}}catch{}
   s.status(r.status).type(r.headers.get('content-type')||'text/plain').send(b)}catch{if(image)rates++;s.sendStatus(502)}});
 app.listen(port,'127.0.0.1',()=>console.log('prêt'));
})();
