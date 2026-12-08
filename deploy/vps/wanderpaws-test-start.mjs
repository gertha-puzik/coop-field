import { realpathSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";

export function validateTestEnvironment(env, stateDirectory = "/var/lib/wanderpaws-test") {
  if (env.COOP_INSTANCE_CLASS !== "test" || env.AUTH_CSRF_STRICT !== "1") {
    throw new Error("TEST requires COOP_INSTANCE_CLASS=test and AUTH_CSRF_STRICT=1");
  }
  if (!/^[1-9][0-9]*$/.test(env.WANDERPAWS_TEST_PROTOCOL ?? "")) {
    throw new Error("TEST requires an explicit WANDERPAWS_TEST_PROTOCOL version");
  }
  if (env.HOST !== "127.0.0.1" || env.PORT !== "8788") {
    throw new Error("TEST must listen on 127.0.0.1:8788");
  }
  if (env.DATA_DIR !== stateDirectory || env.STATE_DIRECTORY !== stateDirectory) {
    throw new Error(`TEST requires its systemd state directory: ${stateDirectory}`);
  }
  const state = statSync(stateDirectory);
  if (realpathSync(stateDirectory) !== stateDirectory ||
      !state.isDirectory() || state.uid !== process.getuid() || (state.mode & 0o077) !== 0) {
    throw new Error("TEST state must be a private directory owned by its service account, with no symlinks in its path");
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  try {
    validateTestEnvironment(process.env);
    await import("../../server.js");
  } catch (error) {
    console.error(`Wanderpaws TEST: ${error.message}`);
    process.exitCode = 1;
  }
}
