const { test } = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = require('node:fs').readFileSync(__dirname + '/index.js', 'utf8');

async function exercise({codes=[200], deadlines=[30], type='driver_offer', rpcError=false}={}) {
  const requests=[], finishes=[], removed=[];
  const job={id:'job',notification_type:type,device_tokens:codes.map((_,i)=>String(i)),
    data:{assignment_id:'a',booking_id:'b'},attempt_count:1};
  const db={
    async rpc(method,args) {
      if(method==='claim_slide_push_jobs') return {data:[job]};
      if(method==='slide_offer_deadline'){
        assert.equal(args.p_job_id,'job');
        const seconds=deadlines.shift();
        return {data:seconds==null?null:new Date(Date.now()+seconds*1000).toISOString(),error:rpcError};
      }
      assert.equal(method,'finish_slide_push_job');
      finishes.push(args.p_status);
      return {data:{status:args.p_status==='failed'?'pending':args.p_status}};
    },
    from(){return {delete:()=>({eq:async(_,token)=>{removed.push(token);return {error:null}}})}}
  };
  const proc={env:{SUPABASE_URL:'test',SUPABASE_SERVICE_ROLE_KEY:'test',SLIDE_PUSH_WORKER_MODE:'once'}};
  await vm.runInNewContext(source,{process:proc,AbortSignal,console:{log(){},error:console.error},
    require(id){
      if(id==='@supabase/supabase-js')return {createClient:()=>db};
      if(id==='google-auth-library')return {GoogleAuth:class{async getClient(){return {getAccessToken:()=>({token:'test'})}}}};
      if(['node:crypto','node:http'].includes(id))return {};
      throw Error(id);
    },
    async fetch(url,options){
      requests.push(JSON.parse(options.body).message);
      const status=codes.shift();
      return {ok:status===200,status,text:async()=>JSON.stringify({error:{status:status===404?'UNREGISTERED':'UNAVAILABLE'}})};
    }});
  assert.equal(proc.exitCode,0);
  assert.equal(finishes.length,1);
  return {requests,status:finishes[0],removed};
}
test('active offer includes sound, tag and bounded lifetime',async()=>{
  const {requests:[m],status}=await exercise();
  assert.equal(status,'sent');
  assert.equal(m.android.notification.sound,'default');
  assert.equal(m.android.notification.tag,'a');
  assert.ok(parseInt(m.android.ttl)>0 && parseInt(m.android.ttl)<=30);
  assert.ok(m.apns.headers['apns-expiration']);
});
for (const t of [null,-1,0]) test('no send for closed or expired '+t,async()=>{
  const r=await exercise({deadlines:[t]});assert.equal(r.requests.length,0);assert.equal(r.status,'skipped');
});
test('checks again between devices',async()=>{
  const r=await exercise({codes:[200,200],deadlines:[30,null]});assert.equal(r.requests.length,1);assert.equal(r.status,'sent');
});
test('fails closed if verification fails',async()=>{
  const r=await exercise({rpcError:true});assert.equal(r.requests.length,0);assert.equal(r.status,'failed');
});
test('unregistered device is removed and never counted as sent',async()=>{
  const r=await exercise({codes:[404]});assert.equal(r.status,'skipped');assert.deepEqual(r.removed,['0']);
});
test('empty tokens skip',async()=>assert.equal((await exercise({codes:[]})).status,'skipped'));
test('transient FCM failure retries',async()=>assert.equal((await exercise({codes:[503]})).status,'failed'));
test('ordinary notifications keep their channel',async()=>{
  const r=await exercise({type:'booking_created',deadlines:[]});
  assert.equal(r.requests[0].android.notification.channel_id,'slide_ride_updates');
});
