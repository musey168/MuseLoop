// Where this install keeps its things: rules.json, config.json, secrets.env, hub.db and the worker's runs.
import { homedir } from "node:os";
import path from "node:path";

export const HOME = path.resolve(process.env.MUSELOOP_HOME ?? path.join(homedir(), ".museloop"));
export const RULES_FILE = path.resolve(process.env.MUSELOOP_RULES ?? path.join(HOME, "rules.json"));
