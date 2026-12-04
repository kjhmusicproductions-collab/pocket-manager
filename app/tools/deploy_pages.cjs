// Uses the same Pages deployment/OIDC endpoints as actions/deploy-pages.
// Accept the upload's exact ID instead of its failing runtime artifact listing.
module.exports = async function deployPages({github, context, core, artifactId, artifactName,
  delay = ms => new Promise(resolve => setTimeout(resolve, ms)), maxPolls = 120}) {
  const id = Number(artifactId);
  if (!Number.isSafeInteger(id) || id <= 0 || context.ref !== 'refs/heads/main') {
    throw new Error('Expected a verified artifact ID from main');
  }
  const repo = context.repo;
  // The upload action returns an ID before the artifact is consistently visible
  // through the REST read endpoint. A 404 in those first seconds is transient;
  // never fall back to another artifact or deploy without verifying this ID.
  let artifact;
  for (let attempt = 0; attempt < 10; attempt++) {
    try {
      ({data: artifact} = await github.rest.actions.getArtifact({...repo, artifact_id: id}));
      break;
    } catch (error) {
      if (error?.status !== 404 || attempt === 9) throw error;
      await delay(2000);
    }
  }
  if (artifact.name !== artifactName || artifact.expired || artifact.size_in_bytes <= 0 ||
      artifact.size_in_bytes > 1073741824 || artifact.workflow_run?.id !== context.runId ||
      artifact.workflow_run?.head_sha !== context.sha || artifact.workflow_run?.head_branch !== 'main') {
    throw new Error('Artifact source, run, name or size did not match this tested build');
  }
  const {data: site} = await github.request('GET /repos/{owner}/{repo}/pages', repo);
  const expectedUrl = `https://${repo.owner.toLowerCase()}.github.io/${repo.repo}/`;
  if (site.build_type !== 'workflow' || site.html_url !== expectedUrl) {
    throw new Error('Pages host or deployment mode changed; review before publishing');
  }
  const oidc = await core.getIDToken();
  core.setSecret(oidc);
  const {data: created} = await github.request('POST /repos/{owner}/{repo}/pages/deployments', {
    ...repo, artifact_id: id, pages_build_version: context.sha, oidc_token: oidc,
  });
  const deploymentId = created.id || created.status_url?.split('/').pop();
  if (!deploymentId) throw new Error('Pages did not return a deployment ID');
  core.setOutput('deployment_id', String(deploymentId));
  core.info(`Checking Pages deployment ${deploymentId} for ${context.sha}`);
  const terminal = new Set(['deployment_failed', 'deployment_content_failed', 'deployment_cancelled', 'deployment_lost']);
  let readErrors = 0;
  for (let n = 0; n < maxPolls; n++) {
    await delay(5000);
    let status;
    try {
      ({data: status} = await github.request('GET /repos/{owner}/{repo}/pages/deployments/{deployment_id}', {
        ...repo, deployment_id: deploymentId,
      }));
      readErrors = 0;
    } catch (_) {
      if (++readErrors < 5) continue;
      break;
    }
    if (status.status === 'succeed') {
      core.setOutput('page_url', expectedUrl);
      core.info('Pages deployment succeeded');
      return expectedUrl;
    }
    if (terminal.has(status.status)) throw new Error(`Pages stopped: ${status.status}`);
  }
  await github.request('POST /repos/{owner}/{repo}/pages/deployments/{deployment_id}/cancel', {
    ...repo, deployment_id: deploymentId,
  });
  throw new Error('Pages deployment timed out or status could not be verified');
};
