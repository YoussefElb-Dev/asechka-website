// Isolated transfer rehearsal. No live source, repository access or device keys.
import assert from 'node:assert/strict';
import {createHash, randomBytes, randomUUID} from 'node:crypto';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {inflateSync} from 'node:zlib';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {GitHubTogetherStore, checkedTogether, changeTogether} from '../../server/together-store.js';
import {cameraKey, sealFilm, openFilm, changeCamera, checkedCamera} from '../../server/camera-store.js';
import {changeVault, vaultSummary, vaultKey, CHUNK_SIZE} from '../../server/vault-store.js';
import {checkedPromptChange, applyPromptAnswer} from '../../server/daily-prompt.js';
import {RedisLocationStore} from '../../server/location-store.js';
import {VaultPresence} from '../../server/vault-presence.js';
import {EphemeralRedis} from '../../tests/helpers/ephemeral-redis.mjs';

const digest = bytes => createHash('sha256').update(bytes).digest('hex');
function fixtureStore(data, secret) {
  return new GitHubTogetherStore({
    secret: () => secret, token: () => '', redisUrl: () => null,
    fetcher: async () => { throw new Error('No external connections allowed'); },
    fallback: async () => { throw new Error('No personal fixtures allowed'); },
    redisClient: {
      get: async key => data.get(key) ?? null,
      async set(key, value, options) {
        if (options?.NX && data.has(key)) return null;
        data.set(key,value);
        return 'OK';
      },
    },
  });
}

export async function runSyntheticRestoreRehearsal(options = {}) {
  if (!options || Object.keys(options).some(key => !['fault','destination'].includes(key))) throw new Error('Only synthetic input is supported.');
  const {fault = null, destination = 'temp'} = options;
  if (destination !== 'temp') throw new Error('Only the isolated synthetic temporary destination is supported.');
  if (fault !== null && !['state', 'answer', 'voice', 'photo', 'frame', 'vault', 'chunk', 'corrupt', 'corrupt-file'].includes(fault)) throw new Error('Unsupported synthetic fault.');
  const checks = [];
  const secret = randomBytes(32).toString('hex');
  const clock = new Date('2026-01-01T12:00:00Z');
  const now = clock.getTime(), actor = 'asnat', voiceID = randomUUID();
  const today = '2026-01-01';
  const initial = {version:1,bucketList:[],hearts:{me:null,asechka:null},heartDays:{},messages:[],dailyPrompts:{}};
  const plans = changeTogether(initial,{action:'saveItem',id:randomUUID(),operationId:randomUUID(),
    title:'Fixture plan',place:'Test garden',note:'Bring tea',expectedRevision:null,completed:false},clock).data;
  const answerA = checkedPromptChange({action:'answerPrompt',operationId:randomUUID(),actor:'asnat',day:today,text:'Synthetic first answer'});
  const answerB = checkedPromptChange({action:'answerPrompt',operationId:randomUUID(),actor:'youssef',day:today,text:'Synthetic second answer'});
  applyPromptAnswer(plans,answerA,clock); applyPromptAnswer(plans,answerB,clock);
  const pixels = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=', 'base64');
  const audio = Buffer.alloc(8044);
  audio.write('RIFF'); audio.writeUInt32LE(audio.length-8,4); audio.write('WAVEfmt ',8);
  audio.writeUInt32LE(16,16); audio.writeUInt16LE(1,20); audio.writeUInt16LE(1,22);
  audio.writeUInt32LE(8000,24); audio.writeUInt32LE(8000,28); audio.writeUInt16LE(1,32); audio.writeUInt16LE(8,34);
  audio.write('data',36); audio.writeUInt32LE(8000,40); audio.fill(128,44);
  const data = new Map();
  await fixtureStore(data,secret).saveVoiceAudio(voiceID,'audio/wav',audio.toString('base64'));
  const rollId=randomUUID(), vaultId=randomUUID(), frame=randomUUID();
  const roll=changeCamera({version:1,rolls:[]},{action:'create',operationId:rollId,title:'Test roll',actor},clock).data;
  const camera=changeCamera(roll,{action:'capture',operationId:frame,rollId,actor,hash:digest(pixels),caption:'Fixture'},clock).data;
  const sealedFrame=sealFilm(pixels,cameraKey(secret));
  const opensAt=new Date(now+120000).toISOString();
  const capsule=changeVault({version:1,vaults:[]},{action:'create',actor,title:'Rehearsal',opensAt,note:'Test',operationId:vaultId},now).data;
  const original=Buffer.concat([Buffer.alloc(CHUNK_SIZE,21),randomBytes(211)]);
  const blobs = {}, chunks = [];
  for(let offset=0;offset<original.length;offset+=CHUNK_SIZE){
    const piece=original.subarray(offset,offset+CHUNK_SIZE);
    const id=randomBytes(20).toString('hex');
    blobs[id]=sealFilm(piece,vaultKey(secret)).toString('base64');
    chunks.push({sha:id,size:piece.length});
  }
  const vault=changeVault(capsule,{action:'file',actor,vaultId,operationId:randomUUID(),
    file:{name:'synthetic.mp4',type:'video/mp4',size:original.length,chunks}},now).data;
  if (fault === 'state') plans.bucketList = null;
  if (fault === 'answer') delete plans.dailyPrompts[today].answers.youssef;
  if (fault === 'voice') data.clear();
  if (fault === 'frame') sealedFrame[sealedFrame.length - 1] ^= 1;
  if (fault === 'vault') vault.vaults[0].files = null;
  if (fault === 'chunk') delete blobs[chunks[1].sha];
  const archive={plans,voices:[...data],camera,photos:[{bytes:pixels.toString('base64'),hash:digest(pixels)}],
    frames:{[frame]:sealedFrame.toString('base64')},vault,blobs};
  const photo = archive.photos[0];
  if (fault === 'photo') photo.bytes = Buffer.from('broken').toString('base64');
  if (fault === 'corrupt') archive.plans = 'not-a-state-object';
  const temp=await mkdtemp(join(tmpdir(),'asechka-rehearsal-'));
  try {
    const file=join(temp,'fixture.json');
    await writeFile(file,JSON.stringify(archive),{flag:'wx',mode:0o600});
    if (fault === 'corrupt-file') await writeFile(file, '{invalid', {flag:'w',mode:0o600});
    const restored=JSON.parse(await readFile(file,'utf8'));
    assert.ok(restored?.plans?.bucketList?.length === 1, 'missing shared state');
    assert.ok(restored.plans.dailyPrompts?.[today]?.answers?.youssef?.text, 'missing paired answer');
    assert.ok(restored.vault?.vaults?.[0]?.files?.length, 'missing vault media');
    const shared=checkedTogether(restored.plans);
    assert.deepEqual(shared.bucketList,plans.bucketList);
    const paired=shared.dailyPrompts[today];
    assert.equal(paired.answers.asnat.text,'Synthetic first answer');
    assert.equal(paired.answers.youssef.text,'Synthetic second answer');
    checks.push('paired answers restored');
    const restoredPhoto=restored.photos[0];
    const png=Buffer.from(restoredPhoto.bytes,'base64');
    assert.equal(digest(png),restoredPhoto.hash,'photo hash mismatch');
    // This fixture is an 8-bit grayscale+alpha PNG with one scan line.
    const width=png.readUInt32BE(16),height=png.readUInt32BE(20);
    const compressed=[];
    for (let offset=8;offset+12<=png.length;) {
      const length=png.readUInt32BE(offset);
      if(png.toString('ascii',offset+4,offset+8)==='IDAT') compressed.push(png.subarray(offset+8,offset+8+length));
      offset+=length+12;
    }
    const decoded=inflateSync(Buffer.concat(compressed));
    assert.equal(decoded.length,height*(1+2*width));
    assert.deepEqual([...decoded.subarray(1)],[0,255]);
    assert.equal(digest(Buffer.from(restoredPhoto.bytes,'base64')),restoredPhoto.hash);
    assert.equal(restoredPhoto.hash,digest(pixels)); checks.push('photo bytes hash verified');
    const voice=await fixtureStore(new Map(restored.voices),secret).readVoiceAudio(voiceID);
    assert.ok(voice, 'missing voice bytes');
    assert.equal(voice.mime,'audio/wav'); assert.deepEqual(voice.bytes,audio);
    assert.equal(voice.bytes.readUInt32LE(40),8000); checks.push('voice playback bytes verified');
    const shot=checkedCamera(restored.camera).rolls[0].shots[0];
    assert.equal(digest(openFilm(Buffer.from(restored.frames[shot.id],'base64'),cameraKey(secret))),shot.hash);
    checks.push('sealed film frame opened');
    const summary=vaultSummary(restored.vault,now).vaults[0];
    assert.equal(summary.ready,false);
    assert.equal(vaultSummary(restored.vault,Date.parse(opensAt)).vaults[0].ready,true);
    checks.push('vault due-date state verified');
    const entry=restored.vault.vaults[0].files[0];
    const joinChunks=()=>Buffer.concat(entry.chunks.map(({sha,size})=>{
      if (!restored.blobs[sha]) throw new Error('missing media chunk');
      const piece=openFilm(Buffer.from(restored.blobs[sha],'base64'),vaultKey(secret));
      assert.equal(piece.length,size); return piece;
    }));
    const recovered=joinChunks();
    assert.deepEqual(recovered,original); checks.push('vault file chunks verified');
    assert.equal(recovered.subarray(0,4).toString(),'\x15\x15\x15\x15');
    delete restored.blobs[entry.chunks[1].sha];
    assert.throws(joinChunks,/missing media/); checks.push('missing media detected');

    let nowMs=now;
    const ephemeral=new EphemeralRedis(()=>nowMs);
    const location=new RedisLocationStore({client:ephemeral,url:null,prefix:'continuity:synthetic',secret:()=>secret,now:()=>nowMs});
    const presence=new VaultPresence({storage:location,now:()=>nowMs});
    const vaultIdForPresence=restored.vault.vaults[0].id;
    const host={actor:'asnat',deviceId:'host-device-fixture-000001'};
    const guest={actor:'youssef',deviceId:'guest-device-fixture-000002'};
    const point=()=>({latitude:40.7128,longitude:-74.006,accuracy:8,capturedAt:nowMs});
    const access = {};
    const checkOpen=async (session,challenge) => {
      if (!vaultSummary(restored.vault,nowMs).vaults[0].ready) return 403;
      try {
        await presence.authorize(challenge,session,vaultIdForPresence);
        return 200;
      } catch(error) {
        if (error.status !== 403) throw error;
        return error.status;
      }
    };
    // The due-date and two distinct sessions are independent requirements.
    access.early=await checkOpen('host-fixture',null);
    nowMs=Date.parse(opensAt);
    const ticket=await presence.create({...host,vaultId:vaultIdForPresence,position:point()},'host-fixture');
    access.alone=await checkOpen('host-fixture',ticket.challenge);
    nowMs+=5000;
    const joined=await presence.change({action:'join',...guest,challenge:ticket.challenge,secret:ticket.secret,position:point()},'guest-fixture');
    assert.equal(joined.open,true);
    access.joined=await checkOpen('guest-fixture',ticket.challenge);
    assert.equal(await checkOpen('host-fixture',ticket.challenge),200);
    nowMs+=46000;
    access.expired=await checkOpen('host-fixture',ticket.challenge);
    assert.deepEqual(access,{early:403,alone:403,joined:200,expired:403});
    checks.push('two-device presence authorization verified');
    const samples=voice.bytes.subarray(44);
    assert.equal(samples.length,voice.bytes.readUInt32LE(40));
    assert.ok(samples.every(sample=>sample===128));
    return {passed:true,liveServicesUsed:false,userDataRead:false,checks,
      pairedDays:Object.values(shared.dailyPrompts).filter(p=>p.answers?.asnat?.text&&p.answers?.youssef?.text).length,
      access,decodedSamples:samples.length/voice.bytes.readUInt16LE(32),decodedPixels:width*height,counts:{
      sharedPlans:shared.bucketList.length,photos:restored.photos.length,voiceNotes:restored.voices.length,
      filmFrames:Object.keys(restored.frames).length,vaults:restored.vault.vaults.length,vaultFiles:restored.vault.vaults[0].files.length,
    }};
  } catch (error) {
    throw new Error('Invalid or incomplete synthetic restore: '+error.message, {cause:error});
  } finally {await rm(temp,{recursive:true,force:true});}
}
if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  console.log(JSON.stringify(await runSyntheticRestoreRehearsal()));
}