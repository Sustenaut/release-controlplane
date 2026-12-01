// What the deploy applies, built with kustomize where it is installed, as it is in CI:
// a mistake here would stop the deploy of both sites. Without kustomize these skip.
import { Before } from "@cucumber/cucumber";
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { delimiter, join } from "node:path";

// kustomize by its full path, found once on PATH: what runs is named, not looked up again.
const kustomize = (process.env.PATH ?? "").split(delimiter).map((dir) => join(dir, "kustomize")).find((p) => existsSync(p));
const installed = kustomize !== undefined && spawnSync(kustomize, ["version"]).status === 0;

Before("@manifests", function () {
  return installed ? undefined : "skipped";
});
