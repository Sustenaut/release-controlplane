// Every call this app makes itself, to storage or to GitHub, goes through one Caller
// (integrations' caller.js): the operation's class sets its timeout and retries, and each
// call leaves a record. pubpr's requests come here too, through caller.fetch.
//
// The records go to the call log: an Avro file every two minutes, even an idle one, in
// the storage buffer calls-release-controlplane, which both owners' deployments write
// with the pod's storage token and integrations' ingest loads into BigQuery
// (calls_release_controlplane). Writing a record never fails or waits on storage.

import { Caller, StorageSink, senderOf } from "@sustenaut/integrations/caller.js";

export const REPO = "release-controlplane";
export const DATASET = "calls_release_controlplane";

// The instance the call log and the heartbeat name: the pod, whose sender is its
// Deployment's name, the pod's name without its generated suffix. Both owners'
// Deployments are app, so CALL_LOG_SENDER names schryer's sender otherwise, keeping the
// pod's suffix: each instance stays its own, and the sender is the one the SLA names.
export function instanceOf(env = process.env) {
  const pod = env.HOSTNAME || REPO;
  return env.CALL_LOG_SENDER ? env.CALL_LOG_SENDER + pod.slice(senderOf(pod).length) : pod;
}

// The process's sink, sending on its own timer.
export function callLog({ storageUrl, storageTokenFile }, { sender = instanceOf(), ...options } = {}) {
  return new StorageSink({ [REPO]: DATASET }, { sender, url: storageUrl, tokenFile: storageTokenFile, start: true, flushOnWrite: false, ...options });
}

// Without a sink, as in the tests, the records are kept nowhere.
export function caller(options = {}) {
  return new Caller(REPO, "web", options);
}
