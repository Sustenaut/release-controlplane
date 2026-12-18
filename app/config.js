// What the app is told, all from its environment; see the README. One deployment is
// for one owner: another owner runs its own, with its own settings, sign-in and storage.

export function configFrom(env) {
  const need = (name) => {
    if (!env[name]) throw new Error(`${name} is not set`);
    return env[name];
  };
  const name = need("RELEASE_OWNER");
  const installation = (key, value) => {
    if (!/^\d+$/.test(value)) throw new Error(`${key} must be a number`);
    return value;
  };
  const emails = (env.ALLOWED_EMAILS ?? "").split(",").map((email) => email.trim().toLowerCase()).filter(Boolean);
  const writerInstallation = env.RELEASE_STATE_WRITER_INSTALLATION_ID;
  return {
    owner: {
      name,
      installation: installation("RELEASE_READER_APP_INSTALLATION_ID", need("RELEASE_READER_APP_INSTALLATION_ID")),
      writerInstallation: writerInstallation ? installation("RELEASE_STATE_WRITER_INSTALLATION_ID", writerInstallation) : undefined,
      tenant: `release-${name.toLowerCase()}`,
    },
    realmUrl: env.AUTH_REALM_URL ?? "https://auth.sustenaut.eu/realms/team",
    // With a list of who may use it, the sign-in client's access list isn't asked.
    allowedEmails: emails,
    clientId: emails.length ? undefined : need("OIDC_CLIENT_ID"),
    clientSecret: emails.length ? undefined : need("OIDC_CLIENT_SECRET"),
    // Without these the app only reads.
    writerId: env.RELEASE_STATE_WRITER_APP_ID,
    writerKey: env.RELEASE_STATE_WRITER_APP_KEY,
    appId: need("RELEASE_READER_APP_ID"),
    appKey: need("RELEASE_READER_APP_KEY"),
    // owner/repository/file of the workflow that makes the board. Optional.
    boardWorkflow: env.RELEASE_BOARD_WORKFLOW,
    // The page where the fleet-wide runs (the nightly, its security pass) are scheduled and
    // started by hand: the convergence engine's /fleet-runs. Optional.
    fleetRuns: env.RELEASE_FLEET_RUNS_URL,
    storageUrl: (env.STORAGE_URL ?? "https://storage.sustenaut.eu").replace(/\/$/, ""),
    storageTokenFile: need("STORAGE_TOKEN_FILE"),
    port: Number(env.PORT ?? 8080),
  };
}
