const {test} = require('node:test');
const assert = require('node:assert/strict');
const deploy = require('./deploy_pages.cjs');
function setup(patch = {}, statuses = ['succeed'], artifactReads = []) {
  const requests = [], outputs = {}, secrets = [];
  const context = {repo:{owner:'Example',repo:'pocket-manager'},runId:123,sha:'test-sha',ref:'refs/heads/main'};
  const artifact = {name:'github-pages-1',expired:false,size_in_bytes:100,workflow_run:{id:123,head_sha:'test-sha',head_branch:'main'},...patch};
  const github = {rest:{actions:{getArtifact:async()=>{
    const result = artifactReads.shift();
    if (result instanceof Error) throw result;
    return {data:result || artifact};
  }}}, request:async(route, args)=>{
    requests.push({route,args});
    if(route.endsWith('/pages')) return {data:{build_type:'workflow',html_url:'https://example.github.io/pocket-manager/'}};
    if(route.endsWith('/cancel')) return {data:{}};
    if(route.startsWith('POST')) return {data:{id:'deployment-1'}};
    return {data:{status:statuses.shift() || 'queued'}};
  }};
  const core = {getIDToken:async()=>'test-oidc',setSecret:s=>secrets.push(s),setOutput:(k,v)=>outputs[k]=v,info:()=>{}};
  return {args:{github,context,core,artifactId:'42',artifactName:'github-pages-1',delay:async()=>{},maxPolls:3},requests,outputs,secrets};
}
test('deploys exactly the tested artifact with masked OIDC and reports success only after readback', async()=>{
  const s=setup({},['queued','succeed']);
  assert.equal(await deploy(s.args),'https://example.github.io/pocket-manager/');
  assert.deepEqual(s.secrets,['test-oidc']);
  const posts=s.requests.filter(r=>r.route.startsWith('POST'));
  assert.equal(posts.length,1);
  assert.equal(posts[0].args.artifact_id,42);
  assert.equal(posts[0].args.pages_build_version,'test-sha');
  assert.equal(posts[0].args.oidc_token,'test-oidc');
  assert.equal(s.outputs.page_url,'https://example.github.io/pocket-manager/');
});
test('waits for the exact uploaded artifact to become visible after a transient 404', async()=>{
  const pending = Object.assign(new Error('Not Found'), {status:404});
  const s=setup({},['succeed'],[pending,pending]);
  assert.equal(await deploy(s.args),'https://example.github.io/pocket-manager/');
  assert.equal(s.outputs.deployment_id,'deployment-1');
});
test('does not deploy when the artifact read fails for another reason', async()=>{
  const denied = Object.assign(new Error('Forbidden'), {status:403});
  const s=setup({},['succeed'],[denied]);
  await assert.rejects(deploy(s.args),/Forbidden/);
  assert.equal(s.requests.length,0);
});
for(const patch of [{name:'other'}, {expired:true}, {size_in_bytes:0}, {workflow_run:{id:999,head_sha:'test-sha',head_branch:'main'}}, {workflow_run:{id:123,head_sha:'other',head_branch:'main'}}]) {
  test(`rejects unverified artifact ${JSON.stringify(patch)}`,async()=>{
    const s=setup(patch); await assert.rejects(deploy(s.args));
    assert.equal(s.requests.length,0); assert.equal(s.secrets.length,0);
  });
}
test('wrong branch never starts deployment',async()=>{
  const s=setup();s.args.context.ref='refs/heads/other';await assert.rejects(deploy(s.args));assert.equal(s.requests.length,0);
});
test('terminal failure never reports a successful URL',async()=>{
  const s=setup({},['deployment_content_failed']); await assert.rejects(deploy(s.args),/Pages stopped/);assert.equal(s.outputs.page_url,undefined);
});
test('a bounded timeout cancels the pending deployment and does not report success',async()=>{
  const s=setup({},['queued','queued','queued']);await assert.rejects(deploy(s.args),/timed out/);
  assert.ok(s.requests.at(-1).route.endsWith('/cancel'));assert.equal(s.outputs.page_url,undefined);
});
