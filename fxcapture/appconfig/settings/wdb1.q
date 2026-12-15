/ end-of-day hook: functions cannot go in TOML. Runs after the day is moved into the hdb, before the reloads
postreplay:{[hdbdir;pt] .fx.dailysummary[hdbdir;pt]}
